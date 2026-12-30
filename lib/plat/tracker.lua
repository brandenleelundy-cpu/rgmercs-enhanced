-- EQ Plat Overlay tracker: turns coin messages into earnings, a rate and per zone results.
-- Shared by the RGMercs Plat module and the standalone platoverlay script, so it only depends on plain Lua.
-- SPDX-License-Identifier: GPL-3.0-or-later

local Tracker        = {}
Tracker.__index      = Tracker

Tracker.FEED_SIZE    = 30
Tracker.MIN_SECONDS  = 60

-- MQ event patterns. Each callback should hand its whole line to Tracker:HandleLine.
Tracker.Events       = {
    { name = "PlatReceive", pattern = "You receive #*#", },
    { name = "PlatGive",    pattern = "You give #*#", },
    { name = "PlatBazaar",  pattern = "#1# purchased #2# for (#*#", },
}

local COIN           = { platinum = 1, gold = 0.1, silver = 0.01, copper = 0.001, }
local COIN_SHORT     = { p = 1, g = 0.1, s = 0.01, c = 0.001, }
local SEPARATORS     = { "^, and ", "^, ", "^ and ", "^%s+", }

local function toNumber(text)
    return tonumber((text:gsub(",", ""))) or 0
end

--- Reads a leading list such as "2 platinum, 3 gold and 4 copper". Returns the platinum value and what follows, or nil.
function Tracker.ReadCoins(text)
    local total, rest, found = 0, text, false
    while true do
        local count, unit, after = rest:match("^([%d,]+) (%a+)(.*)$")
        if not count or not COIN[unit] then break end
        total, rest, found = total + toNumber(count) * COIN[unit], after, true
        for _, separator in ipairs(SEPARATORS) do
            local trimmed, hits = rest:gsub(separator, "", 1)
            if hits > 0 then
                rest = trimmed
                break
            end
        end
    end
    if not found then return nil end
    return total, rest
end

--- Returns kind, amount and label for a coin message, or nil for anything else.
function Tracker.Parse(line)
    line = (line or ""):gsub("%s+$", "")

    local received = line:match("^You receive (.*)$")
    if received then
        local amount, rest = Tracker.ReadCoins(received)
        if not amount then return nil end
        if rest:find("^from the corpse") then return "loot", amount, "Corpse" end
        if rest:find("^as your split") then return "split", amount, "Group split" end

        local item = rest:match("^from .- for (.+)$")
        if item then
            item = item:gsub("%.$", ""):gsub("%(s%)$", ""):gsub("^the ", "")
            return "sold", amount, item
        end
        rest = rest:gsub("%.+$", "")
        return "other", amount, rest ~= "" and rest or "Coin"
    end

    local given = line:match("^You give (.*)$")
    if given then
        local amount, rest = Tracker.ReadCoins(given)
        local target = amount and rest:match("^to (.-)%.?$")
        if not target or target == "" then return nil end
        return "spent", amount, target
    end

    local count, item, price = line:match("^[%w_]+ purchased (%d+) (.-) for %(%s*([^)]*)%)")
    if count then
        local amount = 0
        for number, unit in price:gmatch("([%d,]+)%s*([pgsc])") do amount = amount + toNumber(number) * COIN_SHORT[unit] end
        return "bazaar", amount, item
    end
    return nil
end

function Tracker.new()
    local tracker = setmetatable({ paused = false, zone = nil, }, Tracker)
    tracker:Reset()
    return tracker
end

function Tracker:Reset()
    self.seconds  = 0
    self.by       = { loot = 0, sold = 0, bazaar = 0, other = 0, spent = 0, }
    self.zones    = {}
    self.feed     = {}
    self.lastLoot = nil
    self.lootZone = nil
end

--- Asks for a reset on the next tick. Used by the UI, which must not change totals while an update is in progress.
function Tracker:RequestReset()
    self.resetRequested = true
end

function Tracker:Earned()
    return self.by.loot + self.by.sold + self.by.bazaar + self.by.other
end

--- Platinum per hour, or nil in the first minute while the number would swing wildly.
function Tracker:Rate()
    if self.seconds < Tracker.MIN_SECONDS then return nil end
    return self:Earned() / self.seconds * 3600
end

function Tracker:ZoneRow(name)
    self.zones[name] = self.zones[name] or { seconds = 0, earned = 0, }
    return self.zones[name]
end

--- Advances the clock. now is in seconds; long gaps such as zoning or a sleeping PC are not counted.
function Tracker:Tick(now, zone)
    if self.resetRequested then
        self.resetRequested = false
        self:Reset()
    end

    local elapsed = self.lastTick and now - self.lastTick or 0
    self.lastTick = now
    if zone and zone ~= "" then self.zone = zone end
    if self.paused or elapsed <= 0 or elapsed >= 30 then return end

    self.seconds = self.seconds + elapsed
    if self.zone then
        local row = self:ZoneRow(self.zone)
        row.seconds = row.seconds + elapsed
    end
end

function Tracker:AddIncome(kind, amount)
    self.by[kind] = self.by[kind] + amount
    if kind == "loot" then self.lootZone = self.zone end

    -- merchant sales in town belong to the zone you last looted in. Bazaar sales can be days old, so they belong to none.
    local zone = kind == "sold" and (self.lootZone or self.zone) or self.zone
    if zone and kind ~= "bazaar" then
        local row = self:ZoneRow(zone)
        row.earned = row.earned + amount
    end
end

--- Records one game message. Returns true when it was a coin message.
---@param line string
---@param now number Seconds.
function Tracker:HandleLine(line, now)
    local kind, amount, label = Tracker.Parse(line)
    if not kind then return false end
    if self.paused then return true end

    if kind == "split" then
        -- auto-split can report the whole pile and then your share: keep the share.
        local last = self.lastLoot
        if last and now - last.time <= 1.5 and amount < last.amount then
            self:AddIncome("loot", -last.amount)
            if self.feed[1] and self.feed[1].kind == "loot" then table.remove(self.feed, 1) end
        end
        self.lastLoot = nil
        kind = "loot"
    elseif kind == "loot" then
        self.lastLoot = { time = now, amount = amount, }
    end

    if kind == "spent" then
        self.by.spent = self.by.spent + amount
    else
        self:AddIncome(kind, amount)
    end

    table.insert(self.feed, 1, { kind = kind, amount = amount, label = label, })
    self.feed[Tracker.FEED_SIZE + 1] = nil
    return true
end

--- Zones by platinum per hour, best first.
function Tracker:BestZones(limit)
    local rows = {}
    for name, zone in pairs(self.zones) do
        if zone.seconds >= Tracker.MIN_SECONDS and zone.earned > 0 then
            table.insert(rows, { name = name, rate = zone.earned / zone.seconds * 3600, })
        end
    end
    table.sort(rows, function(a, b)
        if a.rate == b.rate then return a.name < b.name end
        return a.rate > b.rate
    end)
    for idx = #rows, limit + 1, -1 do rows[idx] = nil end
    return rows
end

--- Seconds left to reach a goal: 0 when reached, nil when there is no rate yet.
function Tracker:SecondsToGoal(goal)
    local left = goal - self:Earned()
    if left <= 0 then return 0 end
    local rate = self:Rate()
    if not rate or rate <= 0 then return nil end
    return left / rate * 3600
end

return Tracker
