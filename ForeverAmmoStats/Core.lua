local _, addon = ...

-- Forever uses its own TOC range. Do not initialize on other client families.
local interface = select(4, GetBuildInfo())
if not interface or interface < 16000 or interface >= 16100 then return end

local Now = GetTimePreciseSec
local weaponSubclasses = Enum.ItemWeaponSubclass
local itemClasses = Enum.ItemClass
local interactionTypes = Enum.PlayerInteractionType
local inventoryEvents = CreateFrame("Frame")
local meter = addon.NewMeter()
local state, kind, ammoID = "inactive"
local db, display, category, settings, ticker
local ammoSlot, rangedSlot, hunter
local scheduled, skipLoss, requestedItem
local activeInteractions, guardedInteractions = {}, {}
local lastCombatEnd, lastInteractionClose = -math.huge, -math.huge

-- The projectile subclass IDs in Forever's item data are arrows (2) and bullets (3).
local ARROW, BULLET = 2, 3
local projectileFor = {
    [weaponSubclasses.Bows] = ARROW,
    [weaponSubclasses.Crossbow] = ARROW,
    [weaponSubclasses.Guns] = BULLET,
}

for _, key in ipairs({ "TradePartner", "Merchant", "Banker", "GuildBanker",
    "AccountBanker", "MailInfo", "Auctioneer" }) do
    local interaction = interactionTypes[key]
    if interaction then guardedInteractions[interaction] = true end
end

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function IsNumber(value)
    return Readable(value) and type(value) == "number"
        and value > -math.huge and value < math.huge
end

local function Render()
    display:Render(Now(), meter, state)
end

local function UpdateDisplay()
    local visible = db.visibility == "show" or (db.visibility ~= "hide" and hunter and kind ~= nil)
    display:SetShown(visible)
    if visible then Render() end

    local needsTicker = visible and state == "ready" and meter.count > 0
    if needsTicker and not ticker then
        ticker = C_Timer.NewTicker(1, Render)
    elseif not needsTicker and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function ChangeState(nextState)
    if state == "ready" and nextState ~= "ready" then meter = addon.NewMeter() end
    state = nextState
end

local function Classify(id)
    local _, _, _, _, _, itemClass, subclass = C_Item.GetItemInfoInstant(id)
    if IsNumber(itemClass) and IsNumber(subclass) then return itemClass, subclass end
    if requestedItem ~= id and C_Item.RequestLoadItemDataByID then
        requestedItem = id
        C_Item.RequestLoadItemDataByID(id)
    end
end

local function ReadWeapon()
    if not (rangedSlot and ammoSlot and GetInventoryItemID and C_Item and C_Item.GetItemInfoInstant) then
        return nil, "unavailable"
    end
    local weaponID = GetInventoryItemID("player", rangedSlot)
    if not Readable(weaponID) then return nil, "unavailable" end
    if not weaponID or weaponID == 0 then return nil, "inactive" end
    local itemClass, subclass = Classify(weaponID)
    if not itemClass then return nil, "unavailable" end
    local projectile = itemClass == itemClasses.Weapon and projectileFor[subclass]
    if projectile then return projectile end
    return nil, "inactive"
end

local function CarriedCount(id)
    if C_Item.GetItemCount then
        return C_Item.GetItemCount(id, false, false, false, false)
    end
end

local function ReadAmmo()
    local selected = GetInventoryItemID("player", ammoSlot)
    if not Readable(selected) then return "unavailable" end
    if selected and selected ~= 0 then
        local itemClass, subclass = Classify(selected)
        if not itemClass then return "unavailable" end
        if itemClass ~= itemClasses.Projectile or subclass ~= kind then return "unequipped" end

        -- The Forever ammo slot already reports all carried stacks of this item.
        local count = GetInventoryItemCount and GetInventoryItemCount("player", ammoSlot)
        if not IsNumber(count) or count < 0 then count = CarriedCount(selected) end
        if IsNumber(count) and count >= 0 then return "ready", selected, count end
        return "unavailable"
    end

    -- Some inventory updates clear the ammo slot after the last shot.
    -- Check the previously selected ID to distinguish depletion from unequipping it.
    if not ammoID then return "unequipped" end
    local count = CarriedCount(ammoID)
    if not IsNumber(count) then return "unavailable" end
    if count == 0 then return "ready", ammoID, 0 end
    return "unequipped"
end

local function Sample()
    scheduled = false
    if CursorHasItem and CursorHasItem() then
        skipLoss = true
        return
    end

    local nextKind, weaponState = ReadWeapon()
    if nextKind ~= kind then
        -- Keep the previous identity across a read failure. A known weapon change
        -- invalidates it, including a change from arrows to bullets.
        if weaponState ~= "unavailable" then
            kind, ammoID = nextKind, nil
            meter = addon.NewMeter()
        end
    end
    if not nextKind then
        ChangeState(weaponState)
    else
        local nextState, id, count = ReadAmmo()
        if nextState == "ready" then
            if id ~= ammoID then
                ammoID = id
                meter = addon.NewMeter()
            end
            local now = Now()
            local combat = InCombatLockdown() or now - lastCombatEnd <= 2
            local transaction = next(activeInteractions) ~= nil or now - lastInteractionClose < 0.6
            meter:Observe(now, count, combat and not transaction and not skipLoss)
        end
        ChangeState(nextState)
    end
    skipLoss = false
    UpdateDisplay()
end

local function ScheduleSample()
    if scheduled then return end
    scheduled = true
    -- Bag, cursor and equipment events often describe one inventory action.
    C_Timer.After(0.10, Sample)
end

local function Slash(input)
    local command = input:lower():match("^%s*(%S+)")
    if command == "lock" then
        settings.locked:SetValue(not db.locked)
    elseif command == "reset" then
        if state == "ready" then meter:Reset(Now(), meter.count) end
        UpdateDisplay()
    elseif command == "show" or command == "hide" or command == "auto" then
        db.visibility = command
        UpdateDisplay()
    else
        Settings.OpenToCategory(category:GetID())
    end
end

local function Setup()
    local saved = ForeverAmmoStatsDB
    db = type(saved) == "table" and saved or {}
    ForeverAmmoStatsDB = db
    for key, default in pairs(addon.defaults) do
        if type(db[key]) ~= type(default) then db[key] = default end
    end
    db.font = IsNumber(db.font) and math.max(10, math.min(20, db.font)) or addon.defaults.font
    db.opacity = IsNumber(db.opacity) and math.max(30, math.min(100, db.opacity)) or addon.defaults.opacity
    db.x = IsNumber(db.x) and db.x or 240
    db.y = IsNumber(db.y) and db.y or -100
    display = addon.CreateDisplay(db)
    category, settings = addon.RegisterSettings(db, function()
        display:ApplySettings()
        UpdateDisplay()
    end)

    SLASH_FOREVERAMMOSTATS1 = "/fas"
    SlashCmdList.FOREVERAMMOSTATS = Slash
    local _, class = UnitClass("player")
    hunter = Readable(class) and class == "HUNTER"
    if not hunter then
        state = "hunterOnly"
        UpdateDisplay()
        return
    end

    local getSlot = C_PaperDollInfo and C_PaperDollInfo.GetInventorySlotInfo
    if getSlot then
        local ammo, ranged = getSlot("AmmoSlot"), getSlot("RangedSlot")
        if IsNumber(ammo) then ammoSlot = ammo end
        if IsNumber(ranged) then rangedSlot = ranged end
    end
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED",
        "UNIT_INVENTORY_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "CURSOR_CHANGED",
        "ITEM_DATA_LOAD_RESULT", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
        if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(event) then
            inventoryEvents:RegisterEvent(event)
        end
    end
    ScheduleSample()
end

inventoryEvents:RegisterEvent("PLAYER_LOGIN")
inventoryEvents:SetScript("OnEvent", function(self, event, arg1)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent(event)
        Setup()
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        activeInteractions = {}
        skipLoss = true
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if not Readable(arg1) or arg1 ~= "player" then return end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if not Readable(arg1) or (arg1 ~= rangedSlot and arg1 ~= ammoSlot) then return end
    elseif event == "CURSOR_CHANGED" then
        if CursorHasItem and CursorHasItem() then skipLoss = true end
        if not skipLoss then return end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        if not Readable(arg1) or arg1 ~= requestedItem then return end
    elseif event == "PLAYER_REGEN_ENABLED" then
        lastCombatEnd = Now()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        if not Readable(arg1) or not guardedInteractions[arg1] then return end
        activeInteractions[arg1] = true
        skipLoss = true
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if not Readable(arg1) or not guardedInteractions[arg1] then return end
        activeInteractions[arg1] = nil
        lastInteractionClose = Now()
        skipLoss = true
    end
    ScheduleSample()
end)
