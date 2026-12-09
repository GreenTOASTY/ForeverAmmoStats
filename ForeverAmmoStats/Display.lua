local name, addon = ...
local L = GetLocale() == "deDE" and {
    ammo = "Munition",
    rate = "Verbrauch/h",
    eta = "Restlaufzeit",
    measuring = "Sammle Messdaten",
    idle = "Kein erfasster Verbrauch",
    unavailable = "Bestand nicht verfügbar",
    unequipped = "Keine Munition ausgewählt",
    inactive = "Keine passende Fernkampfwaffe",
    hunterOnly = "Verbrauchsmessung für Jäger",
    low = "Weniger als 15 Min. Munition",
    font = "Schriftgröße",
    opacity = "Deckkraft",
    bar = "Munitionsbalken",
    barTip = "Vergleicht den Bestand mit dem Stand nach dem letzten Auffüllen.",
    warning = "Munitionswarnung",
    warningTip = "Hebt die Restlaufzeit unter 15 Minuten im Fenster hervor.",
    locked = "Fenster fixieren",
    lockedTip = "Zum Verschieben entsperren und mit der linken Maustaste ziehen.",
    thousands = ".",
} or {
    ammo = "Ammo",
    rate = "Used/hour",
    eta = "Time left",
    measuring = "Collecting data",
    idle = "No recorded use",
    unavailable = "Ammo count unavailable",
    unequipped = "No ammo selected",
    inactive = "No supported ranged weapon",
    hunterOnly = "Ammo tracking for hunters",
    low = "Less than 15 min of ammo",
    font = "Font size",
    opacity = "Opacity",
    bar = "Ammo bar",
    barTip = "Compares current stock with the amount after the latest refill.",
    warning = "Low ammo warning",
    warningTip = "Highlights estimates under 15 minutes on the display.",
    locked = "Lock display",
    lockedTip = "Unlock and drag with the left mouse button to move the display.",
    thousands = ",",
}

addon.defaults = { font = 12, opacity = 90, bar = true, warning = false, locked = true }

local function Number(value)
    if not value then return "—" end
    local digits = tostring(math.floor(value + 0.5))
    local grouped = digits:reverse():gsub("(%d%d%d)", "%1" .. L.thousands)
    return (grouped:gsub("%D$", ""):reverse())
end

local function Duration(seconds)
    if not seconds then return "—" end
    if seconds > 24 * 3600 then return ">24h" end
    local minutes = math.ceil(seconds / 60)
    if minutes < 60 then return minutes .. "m" end
    return math.floor(minutes / 60) .. "h " .. minutes % 60 .. "m"
end

function addon.CreateDisplay(db)
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:Hide()
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if not db.locked and not InCombatLockdown() then
            self.moving = true
            self:StartMoving()
        end
    end)

    local function StopDrag(self)
        if not self.moving then return end
        self.moving = false
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local parentX, parentY = UIParent:GetCenter()
        if not (x and y and parentX and parentY) then return end
        db.x, db.y = x - parentX, y - parentY
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)
    end

    frame:SetScript("OnDragStop", StopDrag)
    frame:SetScript("OnHide", StopDrag)
    frame:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)

    local function Fill(parent, red, green, blue, alpha)
        local texture = parent:CreateTexture(nil, "BACKGROUND")
        texture:SetAllPoints()
        texture:SetColorTexture(red, green, blue, alpha)
        return texture
    end

    Fill(frame, 0.055, 0.065, 0.08, 0.97)
    local accent = frame:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("TOPRIGHT")
    accent:SetHeight(2)
    accent:SetColorTexture(0.35, 0.72, 0.64)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -9)
    title:SetTextColor(0.62, 0.89, 0.81)
    title:SetText(name)
    local fontPath = title:GetFont()
    local labels, values = {}, {}
    for index, key in ipairs({ "ammo", "rate", "eta" }) do
        local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetText(L[key])
        label:SetTextColor(0.72, 0.76, 0.81)
        local value = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        value:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
        value:SetPoint("TOP", label, "TOP")
        value:SetTextColor(0.95, 0.97, 0.99)
        labels[index], values[index] = label, value
    end

    local status = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    status:SetTextColor(0.70, 0.76, 0.80)
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetPoint("BOTTOMLEFT", 12, 9)
    bar:SetPoint("BOTTOMRIGHT", -12, 9)
    bar:SetHeight(3)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetStatusBarColor(0.35, 0.72, 0.64)
    bar:SetMinMaxValues(0, 1)
    Fill(bar, 0.19, 0.24, 0.28, 1)

    local function Resize()
        local size = db.font
        frame:SetSize(20 + 17 * size, 27 + 4.8 * size
            + (status:IsShown() and size + 2 or 0) + (bar:IsShown() and 8 or 0))
    end

    function frame:ApplySettings()
        if db.locked then StopDrag(self) end
        self:EnableMouse(not db.locked)
        self:SetAlpha(db.opacity / 100)
        local size = db.font
        title:SetFont(fontPath, size + 1)
        for index = 1, #labels do
            local label, value = labels[index], values[index]
            label:SetFont(fontPath, size)
            value:SetFont(fontPath, size)
            label:SetPoint("TOPLEFT", self, "TOPLEFT", 12, -20 - (size + 4) * index)
        end
        status:SetFont(fontPath, math.max(9, size - 1))
        status:SetPoint("TOPLEFT", labels[3], "BOTTOMLEFT", 0, -5)
        Resize()
    end

    function frame:Render(now, meter, state)
        local count, rate, eta, message
        if state == "ready" then
            count = meter.count
            rate, eta, message = meter:Estimate(now)
            if count == 0 then
                eta, message = 0, nil
            elseif db.warning and eta and eta < 900 then
                message = "low"
            end
        else
            message = state
        end
        local changed = (message ~= nil) ~= status:IsShown()
        status:SetShown(message ~= nil)
        status:SetText(message and L[message] or "")
        local warn = message == "low"
        local empty = count == 0
        if empty or warn then
            values[3]:SetTextColor(1, 0.66, 0.35)
        else
            values[3]:SetTextColor(0.95, 0.97, 0.99)
        end
        values[1]:SetText(Number(count))
        values[2]:SetText(Number(rate))
        values[3]:SetText(Duration(eta))

        local showBar = db.bar and count ~= nil and meter.stock > 0
        changed = changed or showBar ~= bar:IsShown()
        bar:SetShown(showBar)
        if showBar then bar:SetValue(count / meter.stock) end
        if changed then Resize() end
    end

    frame:ApplySettings()
    return frame
end

function addon.RegisterSettings(db, apply)
    local category = Settings.RegisterVerticalLayoutCategory(name)
    local settings = {}

    for _, key in ipairs({ "font", "opacity", "bar", "warning", "locked" }) do
        local default = addon.defaults[key]
        local setting = Settings.RegisterAddOnSetting(category, name .. "_" .. key, key,
            db, type(default), L[key], default)
        setting:SetValueChangedCallback(apply)
        settings[key] = setting
        if key == "font" then
            Settings.CreateSlider(category, setting, Settings.CreateSliderOptions(10, 20, 1))
        elseif key == "opacity" then
            Settings.CreateSlider(category, setting, Settings.CreateSliderOptions(30, 100, 5))
        else
            Settings.CreateCheckbox(category, setting, L[key .. "Tip"])
        end
    end
    Settings.RegisterAddOnCategory(category)
    return category, settings
end
