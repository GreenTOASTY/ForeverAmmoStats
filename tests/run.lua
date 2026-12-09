local addon = {}
assert(loadfile("ForeverAmmoStats/Meter.lua"))("ForeverAmmoStats", addon)

local passed = 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if not ok then error(name .. ": " .. tostring(err), 0) end
    print("ok - " .. name)
    passed = passed + 1
end

local function equal(actual, expected)
    assert(actual == expected, "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local function near(actual, expected)
    assert(actual and math.abs(actual - expected) < 0.00001,
        "expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

test("continuous consumption, warm-up, hourly rate and ETA", function()
    local meter = addon.NewMeter()
    meter:Observe(0, 1000, false)
    for now = 5, 120, 5 do meter:Observe(now, 1000 - now / 5, true) end
    local rate, eta = meter:Estimate(120)
    near(rate, 720)
    near(eta, 4880)
    meter:Reset(120, 976)
    equal(meter:Estimate(179.99), nil)
    meter:Observe(180, 975, true)
    equal(meter:Estimate(180), nil)
end)

test("pauses and exact rolling expiry at whole-second boundaries", function()
    local meter = addon.NewMeter()
    meter:Observe(0, 200, false)
    meter:Observe(120, 190, true)
    meter:Observe(480, 180, true)
    near(meter:Estimate(900), 80)
    near(meter:Estimate(1019), 80)
    near(meter:Estimate(1020), 40)
    local rate, eta, state = meter:Estimate(2000)
    equal(rate, 0)
    equal(eta, nil)
    equal(state, "idle")
end)

test("bucket rollover and multiple legitimate losses in one second", function()
    local meter = addon.NewMeter()
    meter:Observe(0, 100, false)
    meter:Observe(1.1, 98, true)
    meter:Observe(1.9, 96, true)
    meter:Observe(901.5, 92, true)
    near(meter:Estimate(901.5), 16)
end)

test("refill and ignored loss preserve the prior rate", function()
    local meter = addon.NewMeter()
    meter:Observe(0, 90, false)
    meter:Observe(60, 84, true)
    meter:Observe(60, 184, false)
    meter:Observe(60, 174, false)
    equal(meter.stock, 184)
    local rate, eta = meter:Estimate(60)
    near(rate, 360)
    near(eta, 1740)
end)

local function Client(options)
    options = options or {}
    local client = {
        time = 0, combat = false, weapon = 101, ammo = 201, count = 1000, reads = 0,
        frames = {}, fonts = {}, settings = {}, events = {}, secret = {},
    }
    local stock = { [101] = { 2, 2 }, [102] = { 2, 3 }, [103] = { 2, 18 },
        [104] = { 2, 19 }, [201] = { 6, 2 }, [202] = { 6, 2 }, [301] = { 6, 3 } }
    local function Widget()
        local widget = { shown = true, scripts = {}, events = {} }
        function widget:RegisterEvent(event) self.events[event] = true end
        function widget:UnregisterEvent(event) self.events[event] = nil end
        function widget:SetScript(script, action) self.scripts[script] = action end
        function widget:SetShown(shown) self.shown = shown end
        function widget:Hide() self.shown = false end
        function widget:IsShown() return self.shown end
        function widget:CreateTexture() return Widget() end
        function widget:GetFont() return "mock-font" end
        function widget:SetText(value) self.text = value end
        function widget:SetValue(value) self.value = value end
        function widget:SetAlpha(value) self.alpha = value end
        function widget:SetFont(_, size) self.font = size end
        function widget:EnableMouse(enabled) self.mouse = enabled end
        function widget:CreateFontString()
            local font = Widget()
            client.fonts[#client.fonts + 1] = font
            return font
        end
        return setmetatable(widget, {
            __index = function(_, key)
                if key:match("^Set") or key == "RegisterForDrag" then
                    return function() end
                end
            end,
        })
    end
    local api = setmetatable({
        GetLocale = function() return options.locale or "enUS" end,
        GetBuildInfo = function() return "1.60.1", "71346", "", options.interface or 16001 end,
        GetTimePreciseSec = function() return client.time end,
        GetInventoryItemID = function(_, slot)
            client.reads = client.reads + 1
            if slot == 0 then return client.ammo end
            if slot == 18 then return client.weapon end
            error("unexpected slot " .. slot)
        end,
        GetInventoryItemCount = function(_, slot)
            equal(slot, 0)
            if client.restrictCount then return client.secret end
            return client.ammo and client.count or 1
        end,
        UnitClass = function() return "", options.class or "HUNTER" end,
        InCombatLockdown = function() return client.combat end,
        CursorHasItem = function() return client.cursor end,
        issecretvalue = function(value) return value == client.secret end,
        UIParent = Widget(),
        SlashCmdList = {},
        ForeverAmmoStatsDB = options.saved,
        Enum = { ItemWeaponSubclass = { Bows = 2, Guns = 3, Crossbow = 18 },
            ItemClass = { Weapon = 2, Projectile = 6 },
            PlayerInteractionType = { Merchant = 5, Banker = 8, MailInfo = 17 } },
        C_PaperDollInfo = { GetInventorySlotInfo = function(slot)
            return ({ AmmoSlot = 0, RangedSlot = 18 })[slot]
        end },
        C_Item = {
            GetItemInfoInstant = function(id)
                local item = stock[id]
                if item then return id, "", "", "", 0, item[1], item[2] end
            end,
            GetItemCount = function(id, bank, uses, reagentBank, accountBank)
                equal(bank or uses or reagentBank or accountBank, false)
                if client.restrictCount then return client.secret end
                if client.ammo then return client.ammo == id and client.count or 0 end
                return client.oldCount or 0
            end,
            RequestLoadItemDataByID = function(id) client.requested = id end,
        },
        C_EventUtils = { IsEventValid = function(event) return event ~= options.missingEvent end },
        C_Timer = {
            After = function(_, fn)
                assert(not client.pending, "extra outstanding inventory callback")
                client.pending = fn
            end,
            NewTicker = function(_, fn)
                client.tick = fn
                return { Cancel = function() client.tick = nil end }
            end,
        },
        CreateFrame = function()
            local widget = Widget()
            client.frames[#client.frames + 1] = widget
            return widget
        end,
        Settings = {
            RegisterVerticalLayoutCategory = function() return { GetID = function() return 16 end } end,
            RegisterAddOnCategory = function() end,
            RegisterAddOnSetting = function(_, _, key, db)
                local setting = {
                    SetValueChangedCallback = function(self, callback) self.callback = callback end,
                    SetValue = function(self, value) db[key] = value; self.callback() end,
                }
                client.settings[key] = setting
                return setting
            end,
            CreateSlider = function() end,
            CreateSliderOptions = function() end,
            CreateCheckbox = function() end,
            OpenToCategory = function(id) client.openCategory = id end,
        },
    }, { __index = _G })
    function client:event(name, arg)
        local frame = self.frames[1]
        if frame and frame.events[name] then frame.scripts.OnEvent(frame, name, arg) end
    end
    function client:flush(time)
        self.time = time or self.time
        local callback = self.pending
        self.pending = nil
        if callback then callback() end
        if self.tick then self.tick() end
    end
    function client:slash(command)
        api.SlashCmdList.FOREVERAMMOSTATS(command)
    end
    function client:values(ammo, rate, eta, status)
        equal(self.fonts[3].text, ammo)
        equal(self.fonts[5].text, rate)
        equal(self.fonts[7].text, eta)
        if status then equal(self.fonts[8].text, status) end
    end
    function client:consume(amount, time)
        self.count = self.count - amount
        self:event("BAG_UPDATE_DELAYED")
        self:event("UNIT_INVENTORY_CHANGED", "player")
        self:flush(time)
    end
    local private = {}
    for _, file in ipairs({ "Meter", "Display", "Core" }) do
        setfenv(assert(loadfile("ForeverAmmoStats/" .. file .. ".lua")), api)("ForeverAmmoStats", private)
    end
    client:event("PLAYER_LOGIN")
    client:event("PLAYER_ENTERING_WORLD")
    client:flush()
    client.display = client.frames[2]
    client.db = api.ForeverAmmoStatsDB
    return client
end

test("inventory events coalesce and idle ticks never query inventory", function()
    local c = Client()
    c:values("1,000", "—", "—", "Collecting data")
    local reads = c.reads
    c:flush(59)
    equal(c.reads, reads)
    c.combat = true
    c:consume(12, 60)
    equal(c.reads - reads, 2)
    c:values("988", "720", "1h 23m", "")
    c:flush(960)
    c:values("988", "0", "—", "No recorded use")
end)

test("merchant refill, bank withdrawal and out-of-combat loss", function()
    local c = Client()
    c.combat = true
    c:consume(12, 60)
    c:event("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 5)
    c:consume(-200, 61)
    c:event("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 5)
    c:flush(62)
    c:event("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 8)
    c:consume(100, 63)
    c:event("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 8)
    c:flush(64)
    c.combat = false
    c:event("PLAYER_REGEN_ENABLED")
    c:flush(65)
    c:consume(50, 70)
    c:values("1,038", "617", "1h 41m", "")
    near(c.frames[3].value, 1038 / 1188)
end)

test("multi-event stack move and temporary cursor deficit", function()
    local c = Client()
    c.combat = true
    c:consume(6, 60)
    c.cursor = true
    c:event("CURSOR_CHANGED")
    c:consume(200, 61)
    equal(c.fonts[3].text, "994")
    c.cursor = false
    c:event("CURSOR_CHANGED")
    c:consume(-200, 62)
    c:values("994", "348", "2h 52m", "")
end)

test("ammo item changes reset history, including same-projectile swaps", function()
    local c = Client()
    c.combat = true
    c:consume(12, 60)
    c.ammo, c.count = 202, 20
    c:event("PLAYER_EQUIPMENT_CHANGED", 0)
    c:flush(61)
    c:values("20", "—", "—", "Collecting data")
    c.weapon = 102
    c:event("PLAYER_EQUIPMENT_CHANGED", 18)
    c:flush(62)
    c:values("—", "—", "—", "No ammo selected")
    c.ammo, c.count = 301, 10
    c:event("BAG_UPDATE_DELAYED")
    c:flush(63)
    c:values("10", "—", "—", "Collecting data")
end)

test("depletion with ammo slot cleared and true unequip with ammo still carried", function()
    local c = Client()
    c.combat = true
    c:consume(997, 60)
    c.ammo, c.oldCount = nil, 0
    c:event("BAG_UPDATE_DELAYED")
    c:flush(61)
    c:values("0", "59,016", "0m", "")
    equal(c.tick, nil)
    c.oldCount = 100
    c:event("BAG_UPDATE_DELAYED")
    c:flush(62)
    c:values("—", "—", "—", "No ammo selected")
end)

test("depletion with ammo ID retained and warning threshold", function()
    local c = Client()
    c.settings.warning:SetValue(true)
    c.combat = true
    c:consume(100, 60)
    c:values("900", "6,000", "9m", "Less than 15 min of ammo")
    c:consume(900, 61)
    c:values("0", "59,016", "0m", "")
end)

test("reload and relog preserve settings but start a clean sample", function()
    local c = Client()
    c.settings.font:SetValue(17)
    c.settings.opacity:SetValue(45)
    c.settings.bar:SetValue(false)
    c.combat = true
    c:consume(12, 60)
    for _ = 1, 2 do
        c = Client({ saved = c.db })
        c:values("1,000", "—", "—", "Collecting data")
        equal(c.fonts[3].font, 17)
        equal(c.display.alpha, 0.45)
        equal(c.frames[3]:IsShown(), false)
    end
end)

test("character isolation, login visibility and slash commands", function()
    local hunter = Client({ locale = "deDE" })
    hunter:values("1.000", "—", "—", "Sammle Messdaten")
    hunter:slash("lock")
    equal(hunter.display.mouse, true)
    hunter:slash("")
    equal(hunter.openCategory, 16)
    hunter:slash("  HIDE  ")
    equal(hunter.display:IsShown(), false)
    hunter:slash("auto")
    equal(hunter.display:IsShown(), true)
    hunter.combat = true
    hunter:consume(6, 60)
    hunter:slash("reset")
    hunter:values("994", "—", "—", "Sammle Messdaten")

    local other = Client({ class = "MAGE" })
    equal(other.db.locked, true)
    equal(other.display:IsShown(), false)
    equal(other.reads, 0)
    other:slash("show")
    other:values("—", "—", "—", "Ammo tracking for hunters")
    hunter.weapon = 104
    hunter:event("PLAYER_EQUIPMENT_CHANGED", 18)
    hunter:flush()
    equal(hunter.display:IsShown(), false)
end)

test("restricted counts, delayed item data and a missing optional event", function()
    local c = Client({ missingEvent = "UNIT_INVENTORY_CHANGED" })
    c.combat = true
    c.restrictCount = true
    c:consume(12, 60)
    c:values("—", "—", "—", "Ammo count unavailable")
    c.restrictCount = false
    c:consume(12, 61)
    c:values("976", "—", "—", "Collecting data")
    c.ammo = 290
    c:event("BAG_UPDATE_DELAYED")
    c:flush(62)
    c:values("—", "—", "—", "Ammo count unavailable")
    equal(c.requested, 290)
    c.ammo = 201
    c:event("ITEM_DATA_LOAD_RESULT", 290)
    c:flush(63)
    c:values("976", "—", "—", "Collecting data")
end)

test("other clients have no active addon frame", function()
    local c = Client({ interface = 120100 })
    equal(#c.frames, 0)
end)

print(passed .. " tests passed")
