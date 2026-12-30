-- Raid warnings monitor: reads the game through MacroQuest and feeds the engine. It only reads; it never acts for you.
-- Shared by the RGMercs Warnings module and the standalone raidwarnings script.
-- SPDX-License-Identifier: GPL-3.0-or-later

local mq             = require('mq')

local Monitor        = {}
Monitor.__index      = Monitor

local POLL_SECONDS   = 0.2

-- Spell effect number -> engine tag.
local EFFECT_TAGS    = { [22] = "charm", [23] = "fear", [31] = "mez", [21] = "stun", [96] = "silence", [26] = "gate", }

-- MQ output can set off chat events, so our own lines must never count as game messages.
local OWN_OUTPUT     = { "[RGMercs", "[Raid Warnings]", }

---@param opts table { engine, get, isNamed = function(spawn), isTank = function() }
function Monitor.new(opts)
    return setmetatable({ engine = opts.engine, get = opts.get, isNamed = opts.isNamed, isTank = opts.isTank, casting = {}, nextPoll = 0, inCombat = false, }, Monitor)
end

function Monitor.Now()
    return mq.gettime() / 1000
end

function Monitor.IsOwnOutput(line)
    for _, marker in ipairs(OWN_OUTPUT) do
        if line:find(marker, 1, true) then return true end
    end
    return false
end

--- Reads what makes a spell dangerous, and how long it takes to cast.
function Monitor.SpellInfo(spell)
    local tags = {}
    if not spell or not spell() then return tags, 0 end

    if spell.Beneficial() then
        if spell.HasSPA(0)() or spell.HasSPA(101)() then tags.heal = true end
        if spell.HasSPA(26)() then tags.gate = true end
    else
        for effect, tag in pairs(EFFECT_TAGS) do
            if tag ~= "gate" and spell.HasSPA(effect)() then tags[tag] = true end
        end
        if (spell.TargetType() or ""):find("AE", 1, true) then tags.aoe = true end
    end
    return tags, (tonumber(spell.CastTime()) or 0) / 1000
end

--- Enemies on your extended target list plus your target, by spawn id.
function Monitor.Enemies()
    local enemies, me = {}, mq.TLO.Me
    for slot = 1, me.XTargetSlots() or 0 do
        local spawn = me.XTarget(slot)
        local id = spawn.ID() or 0
        if id > 0 and spawn.Type() == "NPC" and (spawn.TargetType() == "Auto Hater" or spawn.Aggressive()) then enemies[id] = spawn end
    end
    local target = mq.TLO.Target
    if (target.ID() or 0) > 0 and target.Type() == "NPC" then enemies[target.ID()] = target end
    return enemies
end

--- Finds an enemy you are fighting by the name shown in chat.
function Monitor.FindEnemy(name)
    local wanted = name:lower()
    for _, spawn in pairs(Monitor.Enemies()) do
        if (spawn.CleanName() or ""):lower() == wanted or (spawn.DisplayName() or ""):lower() == wanted then return spawn end
    end
    return nil
end

function Monitor:ReportCast(spawn, spell, spellName)
    local tags, seconds = Monitor.SpellInfo(spell)
    self.engine:EnemyCast(Monitor.Now(), spawn.CleanName() or "Enemy", spellName, { named = self.isNamed(spawn), tags = tags, seconds = seconds, })
end

function Monitor:PollCasts()
    local seen = {}
    for id, spawn in pairs(Monitor.Enemies()) do
        local spellId = spawn.Casting.ID() or 0
        if spellId > 0 then
            seen[id] = { spell = spellId, name = spawn.CleanName() or "Enemy", }
            if not self.casting[id] or self.casting[id].spell ~= spellId then self:ReportCast(spawn, spawn.Casting, spawn.Casting.Name() or "a spell") end
        end
    end
    for id, cast in pairs(self.casting) do
        if not seen[id] then self.engine:EnemyCastStopped(cast.name) end
    end
    self.casting = seen
end

function Monitor:PollStates(now)
    local me, target = mq.TLO.Me, mq.TLO.Target
    local status, lowHealth = self.get("status"), self.get("lowHealth")
    local health = me.PctHPs() or 100
    local alive = not me.Dead() and not me.Hovering()

    self.engine:UpdateStates({
        { key = "charmed",  active = status and me.Charmed() ~= nil,       level = "critical", text = "You are CHARMED", },
        { key = "feared",   active = status and me.Feared() ~= nil,        level = "critical", text = "You are FEARED", },
        { key = "mezzed",   active = status and me.Mezzed() ~= nil,        level = "critical", text = "You are MEZZED", },
        { key = "silenced", active = status and me.Silenced() ~= nil,      level = "critical", text = "You are SILENCED", },
        { key = "stunned",  active = status and me.Stunned() == true,      level = "warning",  text = "You are STUNNED", delay = 0.5, },
        { key = "rooted",   active = status and me.Rooted() ~= nil,        level = "warning",  text = "You are ROOTED", },
        { key = "health",   active = alive and lowHealth > 0 and health > 0 and health <= lowHealth, level = "critical", text = "LOW HEALTH", },
        {
            key = "aggro",
            active = alive and self.get("aggro") and self.inCombat and (mq.TLO.Group.Members() or 0) > 0 and target.Type() == "NPC"
                and (me.PctAggro() or 0) >= 100 and not self.isTank(),
            level = "warning", text = "You have AGGRO", delay = 1.5,
        },
    }, now)
end

--- One pass over the game state. Cheap to call often; it limits itself.
function Monitor:Poll()
    local now = Monitor.Now()
    if now < self.nextPoll then return end
    self.nextPoll = now + POLL_SECONDS

    local inCombat = (mq.TLO.Me.CombatState() or "") == "COMBAT"
    if self.inCombat and not inCombat then self.engine:EndFight() end
    self.inCombat = inCombat

    self:PollCasts()
    self:PollStates(now)
    self.engine:Tick(now)
    if self.engine:TakeSound() then mq.cmd("/beep") end
end

--- Chat

--- Registers the built-in chat events through the host's register function.
function Monitor:RegisterEvents(register)
    local function combatLine(line)
        self.engine:HandleCombatLine(line, Monitor.Now(), function(name) return Monitor.FindEnemy(name) ~= nil end)
    end
    local function castLine(_, name, spellName)
        local spawn = Monitor.FindEnemy(name or "")
        if spawn and spellName then self:ReportCast(spawn, mq.TLO.Spell(spellName), spellName) end
    end

    register("RaidWarnEnrage", "#1# has become ENRAGED#*#", combatLine)
    register("RaidWarnEnrageEnd", "#1# is no longer enraged#*#", combatLine)
    register("RaidWarnRampage", "#1# goes on a RAMPAGE#*#", combatLine)
    register("RaidWarnWildRampage", "#1# goes on a WILD RAMPAGE#*#", combatLine)
    register("RaidWarnSummoned", "You have been summoned!", combatLine)
    register("RaidWarnCast", "#1# begins casting #2#.", castLine)
    register("RaidWarnCastOld", "#1# begins to cast a spell. <#2#>", castLine)
end

--- Trigger text without the characters MQ treats specially in event patterns.
function Monitor.CleanMatch(text)
    return (tostring(text or ""):gsub("[#|%c]", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Matches the registered chat events to the saved triggers. Call from the main loop.
function Monitor:SyncTriggers(register)
    for _, name in ipairs(self.triggerEvents or {}) do mq.unevent(name) end
    self.triggerEvents = {}
    self.triggerRun = (self.triggerRun or 0) + 1

    for idx, trigger in ipairs(self.get("triggers")) do
        local name = string.format("RaidWarnTrigger%d_%d", self.triggerRun, idx)
        register(name, "#*#" .. trigger.match .. "#*#", function(line)
            if not Monitor.IsOwnOutput(line) then self.engine:HandleTriggers(line, Monitor.Now()) end
        end)
        table.insert(self.triggerEvents, name)
    end
end

return Monitor
