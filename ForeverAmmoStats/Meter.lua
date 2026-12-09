local _, addon = ...

local WINDOW = 15 * 60
local MIN_SECONDS = 60
local MIN_AMMO = 3

local Meter = {}
Meter.__index = Meter

function addon.NewMeter()
    return setmetatable({ buckets = {}, spent = 0 }, Meter)
end

function Meter:Reset(now, count)
    self.buckets = {}
    self.spent = 0
    self.second = math.floor(now)
    self.started = now
    self.count = count
    self.stock = count
end

function Meter:Advance(now)
    local second = math.floor(now)
    if second - self.second >= WINDOW then
        self.buckets = {}
        self.spent = 0
    else
        -- Reusing a bucket evicts the count from exactly one window ago.
        for elapsedSecond = self.second + 1, second do
            local slot = elapsedSecond % WINDOW
            local expired = self.buckets[slot]
            if expired then
                self.spent = self.spent - expired
                self.buckets[slot] = nil
            end
        end
    end
    self.second = second
end

function Meter:Observe(now, count, canCountLoss)
    if self.count == nil then
        self:Reset(now, count)
        return
    end

    self:Advance(now)
    local change = count - self.count
    self.count = count
    if change > 0 then
        self.stock = count
    elseif change < 0 and canCountLoss then
        local slot = self.second % WINDOW
        self.buckets[slot] = (self.buckets[slot] or 0) - change
        self.spent = self.spent - change
    end
end

function Meter:Estimate(now)
    self:Advance(now)
    local elapsed = math.min(now - self.started, WINDOW)
    if elapsed < MIN_SECONDS then
        return nil, nil, "measuring"
    end
    if self.spent == 0 then
        return 0, nil, "idle"
    end
    if self.spent < MIN_AMMO then
        return nil, nil, "measuring"
    end

    local rate = self.spent * 3600 / elapsed
    return rate, self.count * 3600 / rate
end
