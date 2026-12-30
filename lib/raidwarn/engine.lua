-- Raid warnings engine: decides what to warn about, and keeps the on-screen messages and timer bars.
-- Shared by the RGMercs Warnings module and the standalone raidwarnings script. Plain Lua only.
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Message and bar lists are replaced rather than edited, so the interface never draws a half changed list.

local Engine            = {}
Engine.__index          = Engine

Engine.MAX_MESSAGES     = 4
Engine.MAX_BARS         = 8
Engine.MAX_LEARNED      = 200
Engine.MAX_TEXT         = 120
Engine.SAME_CAST        = 3    -- the same cast seen twice (polled and in chat) within this many seconds is one cast
Engine.MIN_INTERVAL     = 6
Engine.MAX_INTERVAL     = 600
Engine.SOON             = 5
Engine.FADE             = 0.6

Engine.Durations        = { critical = 5, warning = 4, info = 3, }
Engine.CastModes        = { "Off", "Named Only", "Named and Dangerous", "Everything", }
Engine.SoundModes       = { "Off", "Serious Only", "All Warnings", }

-- What each kind of dangerous spell is called on screen, and how loud it is. Checked in this order.
Engine.Tags             = {
    { key = "heal",    hint = "heal - interrupt",    level = "warning", },
    { key = "gate",    hint = "gating - interrupt",  level = "warning", },
    { key = "charm",   hint = "charm",               level = "critical", },
    { key = "fear",    hint = "fear",                level = "critical", },
    { key = "mez",     hint = "mez",                 level = "critical", },
    { key = "silence", hint = "silence",             level = "warning", },
    { key = "stun",    hint = "stun",                level = "warning", },
}

---@param opts table { get = function(key), learned = table }
function Engine.new(opts)
    return setmetatable({
        get = opts.get, learned = opts.learned or {}, learnedDirty = false,
        messages = {}, bars = {}, lastRaised = {}, lastCast = {}, intervals = {}, active = {}, pull = nil, sound = nil,
    }, Engine)
end

--- Removes colors and line breaks and limits length, for text that came from other people or the game.
function Engine.CleanText(text)
    text = tostring(text or ""):gsub("\a%-?.", ""):gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return text:sub(1, Engine.MAX_TEXT)
end

--- Messages

--- Shows a message. A message with the same key is replaced, and ignored while its cooldown runs.
---@return boolean shown
function Engine:Raise(key, level, text, now, cooldown)
    if cooldown and self.lastRaised[key] and now - self.lastRaised[key] < cooldown then return false end
    self.lastRaised[key] = now

    local messages = { { key = key, level = level, text = text, start = now, finish = now + Engine.Durations[level], }, }
    for _, message in ipairs(self.messages) do
        if message.key ~= key and message.finish > now and #messages < Engine.MAX_MESSAGES then table.insert(messages, message) end
    end
    self.messages = messages

    if level == "critical" or not self.sound then self.sound = level end
    return true
end

--- Hands over the loudest sound waiting to be played, if the sound setting allows it.
function Engine:TakeSound()
    local sound, mode = self.sound, self.get("sound")
    self.sound = nil
    if not sound or mode == 1 or (mode == 2 and sound ~= "critical") then return nil end
    return sound
end

--- Bars

function Engine:SetBar(key, text, seconds, level, now, soon)
    local bars = { { key = key, text = text, start = now, finish = now + seconds, level = level, soon = soon, }, }
    for _, bar in ipairs(self.bars) do
        if bar.key ~= key then table.insert(bars, bar) end
    end
    table.sort(bars, function(a, b)
        if a.finish == b.finish then return a.key < b.key end
        return a.finish < b.finish
    end)
    bars[Engine.MAX_BARS + 1] = nil
    self.bars = bars
end

--- Removes the bar with this exact key.
function Engine:ClearBar(key)
    local bars = {}
    for _, bar in ipairs(self.bars) do
        if bar.key ~= key then table.insert(bars, bar) end
    end
    self.bars = bars
end

--- Removes every bar whose key starts with prefix.
function Engine:ClearBars(prefix)
    local bars = {}
    for _, bar in ipairs(self.bars) do
        if bar.key:sub(1, #prefix) ~= prefix then table.insert(bars, bar) end
    end
    self.bars = bars
end

--- Enemy casts

--- Works out how to describe and rank a spell.
---@param tags table Set of tag keys, plus aoe.
---@return string level
---@return string|nil hint
---@return boolean dangerous
function Engine.Classify(tags)
    for _, tag in ipairs(Engine.Tags) do
        if tags[tag.key] then
            local area = tags.aoe and tag.key ~= "heal" and tag.key ~= "gate"
            return area and "critical" or tag.level, area and "area " .. tag.hint or tag.hint, true
        end
    end
    if tags.aoe then return "critical", "area damage", true end
    return "info", nil, false
end

--- An enemy started casting.
---@param info table { named, tags, seconds }
---@return boolean warned
function Engine:EnemyCast(now, mob, spell, info)
    local key = mob .. "|" .. spell
    if self.lastCast[key] and now - self.lastCast[key] < Engine.SAME_CAST then return false end
    local previous = self.lastCast[key]
    self.lastCast[key] = now

    local level, hint, dangerous = Engine.Classify(info.tags or {})
    if info.named then self:LearnInterval(key, spell, previous, now, dangerous and hint or nil) end

    local mode = self.get("casts")
    local wanted = mode == 4 or (mode >= 2 and info.named) or (mode == 3 and dangerous)
    if not wanted then return false end

    self:Raise("cast:" .. mob, level, string.format("%s: %s%s", mob, spell, hint and " (" .. hint .. ")" or ""), now)
    if (info.seconds or 0) >= 1 then self:SetBar("cast:" .. mob, spell, info.seconds, level, now) end
    return true
end

function Engine:EnemyCastStopped(mob)
    self:ClearBar("cast:" .. mob)
end

--- Times how often a named repeats a spell, and shows a bar for the next one.
function Engine:LearnInterval(key, spell, previous, now, hint)
    local gap = previous and now - previous or nil
    if gap and gap >= Engine.MIN_INTERVAL and gap <= Engine.MAX_INTERVAL then
        local intervals = self.intervals[key] or {}
        table.insert(intervals, gap)
        if #intervals > 5 then table.remove(intervals, 1) end
        self.intervals[key] = intervals

        local sorted = {}
        for idx, value in ipairs(intervals) do sorted[idx] = value end
        table.sort(sorted)
        self:Remember(key, math.floor(sorted[math.floor((#sorted + 1) / 2)] + 0.5))
    end

    if self.learned[key] and self.get("timers") then
        self:SetBar("next:" .. key, "Next " .. spell, self.learned[key], "info", now, hint and string.format("%s soon (%s)", spell, hint) or nil)
    end
end

function Engine:Remember(key, seconds)
    if self.learned[key] == seconds then return end
    if self.learned[key] == nil then
        local count = 0
        for _ in pairs(self.learned) do count = count + 1 end
        if count >= Engine.MAX_LEARNED then return end
    end
    self.learned[key] = seconds
    self.learnedDirty = true
end

function Engine:Forget()
    self.learned, self.intervals, self.learnedDirty = {}, {}, true
    self:ClearBars("next:")
end

--- Clears fight timers. Learned times are kept for the next fight.
function Engine:EndFight()
    self.lastCast, self.intervals = {}, {}
    self:ClearBars("next:")
    self:ClearBars("cast:")
    self:ClearBars("enrage:")
end

--- Game messages

--- Handles the enrage, rampage and summon lines. Returns true when the line was one of them.
function Engine:HandleCombatLine(line, now, isMine)
    if not self.get("status") then return false end

    if line:find("^You have been summoned!") then
        self:Raise("summoned", "critical", "You have been SUMMONED", now, 3)
        return true
    end
    local mob = line:match("^(.-) has become ENRAGED%.")
    if mob then
        if isMine(mob) then
            self:Raise("enrage:" .. mob, "critical", mob .. " is ENRAGED - stop attacking from the front", now, 3)
            self:SetBar("enrage:" .. mob, "Enrage", 10, "critical", now)
        end
        return true
    end
    mob = line:match("^(.-) is no longer enraged%.")
    if mob then
        if isMine(mob) then
            self:ClearBar("enrage:" .. mob)
            self:Raise("enrage:" .. mob, "info", mob .. " is no longer enraged", now)
        end
        return true
    end
    mob = line:match("^(.-) goes on a WILD RAMPAGE!") or line:match("^(.-) goes on a RAMPAGE!")
    if mob then
        if isMine(mob) then self:Raise("rampage:" .. mob, "warning", mob .. " is RAMPAGING", now, 12) end
        return true
    end
    return false
end

--- Shows a player-made trigger's warning when its words appear in a line.
function Engine:HandleTriggers(line, now)
    local lowered, matched = line:lower(), false
    for _, trigger in ipairs(self.get("triggers")) do
        if lowered:find(trigger.match:lower(), 1, true) then
            matched = true
            if self:Raise("trigger:" .. trigger.match:lower(), "critical", trigger.text, now, 2) and (trigger.seconds or 0) > 0 then
                self:SetBar("trigger:" .. trigger.match:lower(), trigger.text, trigger.seconds, "warning", now)
            end
        end
    end
    return matched
end

--- Your own state

--- Warns when a state starts, not while it lasts. A state must hold for its delay first.
---@param states table Array of { key, active, level, text, delay }.
function Engine:UpdateStates(states, now)
    for _, state in ipairs(states) do
        local current = self.active[state.key]
        if not state.active then
            self.active[state.key] = nil
        elseif not current then
            current = { since = now, raised = false, }
            self.active[state.key] = current
        end
        if state.active and not current.raised and now - current.since >= (state.delay or 0) then
            current.raised = true
            self:Raise("state:" .. state.key, state.level, state.text, now, 4)
        end
    end
end

--- Calls from players

function Engine:Say(from, text, now)
    text = Engine.CleanText(text)
    if text == "" then return false end
    return self:Raise("say", "critical", from and string.format("%s: %s", from, text) or text, now)
end

--- Starts a pull countdown, or cancels it with 0.
function Engine:Pull(from, seconds, now)
    seconds = math.floor(tonumber(seconds) or -1)
    if seconds < 0 or seconds > 60 then return false end
    if seconds == 0 then
        if self.pull then self:Raise("pull", "info", "Pull cancelled", now) end
        self.pull = nil
        self:ClearBar("pull")
        return true
    end
    self.pull = { finish = now + seconds, shown = seconds, }
    self:SetBar("pull", "Pull", seconds, "warning", now)
    self:Raise("pull", "warning", string.format("Pull in %d%s", seconds, from and " - " .. from or ""), now)
    return true
end

--- Advances countdowns and removes what has finished.
function Engine:Tick(now)
    if self.pull then
        local left = math.ceil(self.pull.finish - now)
        if left <= 0 then
            self.pull = nil
            self:Raise("pull", "critical", "PULL NOW", now)
        elseif left <= 5 and left < self.pull.shown then
            self.pull.shown = left
            self:Raise("pull", "warning", "Pull in " .. left, now)
        end
    end

    local bars, soon = {}, {}
    for _, bar in ipairs(self.bars) do
        if bar.finish > now then
            if bar.soon and bar.finish - now <= Engine.SOON and bar.finish - bar.start > Engine.SOON * 2 then
                table.insert(soon, bar)
                bar.soon = nil
            end
            table.insert(bars, bar)
        end
    end
    if #bars ~= #self.bars then self.bars = bars end
    for _, bar in ipairs(soon) do self:Raise("soon:" .. bar.key, "warning", "Next: " .. (bar.text:gsub("^Next ", "")) .. " soon", now) end

    local messages = {}
    for _, message in ipairs(self.messages) do
        if message.finish > now then table.insert(messages, message) end
    end
    if #messages ~= #self.messages then self.messages = messages end
end

--- Example warnings, used by the test command and while the windows are being moved.
function Engine:Test(now)
    self:Raise("test3", "info", "A named begins an ordinary spell", now)
    self:Raise("test2", "warning", "Lich: Complete Heal (heal - interrupt)", now)
    self:Raise("test1", "critical", "Dragon: Wave of Fear (area fear)", now)
    self:SetBar("test:a", "Wave of Fear", 4, "critical", now)
    self:SetBar("test:b", "Complete Heal", 9, "warning", now)
    self:SetBar("test:c", "Next Lava Breath", 22, "info", now)
end

return Engine
