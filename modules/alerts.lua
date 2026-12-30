-- rgmercs (enhanced fork)
-- Added 2026-12-30. Not part of upstream RGMercs.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- See the LICENSE file in the project root for the full license text.

-- Alerts Module: one-time warnings about group problems, supply minimums and a readiness check.
local mq        = require('mq')
local ImGui     = require('ImGui')
local Base      = require("modules.base")
local Comms     = require("utils.comms")
local Config    = require('utils.config')
local Globals   = require("utils.globals")
local Logger    = require("utils.logger")
local Strings   = require("utils.strings")
local Tables    = require("utils.tables")
local Ui        = require("utils.ui")

local Module    = { _version = '1.0', _name = "Alerts", _author = 'Enhanced fork', }
Module.__index  = Module
setmetatable(Module, { __index = Base, })

local CHECK_SECONDS         = 1
local SUPPLY_SECONDS        = 5
local SUPPLY_SHARE_SECONDS  = 30
local SUPPLY_EXPIRE_SECONDS = 90
local REARM_SECONDS         = 30
local ZONE_GRACE_SECONDS    = 15

Module.TempSettings         = {}

Module.FAQ                  = {
    {
        Question = "How do I get warned about dead, paused, missing or full inventory group members?",
        Answer = "Group Alerts does this by default, using the status your other RGMercs characters already share. Each problem is reported once, and again only if it clears and comes back.\n\n" ..
            "  /rgl ready prints a readiness check: health, mana, zone, bags, paused state and short supplies for everyone.",
        Settings_Used = "AlertsEnabled",
    },
    {
        Question = "How do I track reagents, food, ammo or other supplies?",
        Answer = "  /rgl supply add \"Peridot\" 20 warns when you carry fewer than 20.\n\n" ..
            "  /rgl supply remove \"Peridot\" stops tracking it, and /rgl supply list shows your counts.\n\n" ..
            "  Lists are saved per character and class. Shortages are shared, so /rgl ready shows them for your other characters too.",
        Settings_Used = "AlertsEnabled",
    },
}

Module.DefaultConfig        = {
    [string.format("%s_Popped", Module._name)] = {
        DisplayName = Module._name .. " Popped",
        Type = "Custom",
        Default = false,
    },
    ['AlertsSupplyList'] = {
        DisplayName = "Tracked Supplies",
        Type = "Custom",
        Default = {},
    },
    ['AlertsEnabled'] = {
        DisplayName = "Group Alerts",
        Group = "General",
        Header = "Enhanced",
        Category = "Alerts",
        Index = 1,
        Tooltip = "Warn about dead, paused, missing, full or undersupplied characters.",
        Default = true,
    },
    ['AlertsAllPeers'] = {
        DisplayName = "Alert For All Peers",
        Group = "General",
        Header = "Enhanced",
        Category = "Alerts",
        Index = 2,
        Tooltip = "Watch every RGMercs peer on this server instead of only your group.",
        Default = false,
    },
    ['AlertsPopup'] = {
        DisplayName = "Alert Popups",
        Group = "General",
        Header = "Enhanced",
        Category = "Alerts",
        Index = 3,
        Tooltip = "Show alerts as an on-screen popup as well as in the MQ window.",
        Default = true,
    },
    ['AlertsBeep'] = {
        DisplayName = "Alert Sound",
        Group = "General",
        Header = "Enhanced",
        Category = "Alerts",
        Index = 4,
        Tooltip = "Beep when an alert is raised.",
        Default = false,
    },
    ['AlertsMinBagSlots'] = {
        DisplayName = "Min Free Bag Slots",
        Group = "General",
        Header = "Enhanced",
        Category = "Alerts",
        Index = 5,
        Tooltip = "Alert when a character has fewer free bag slots than this.",
        Default = 3,
        Min = 0,
        Max = 200,
    },
    ['AlertsLostSeconds'] = {
        DisplayName = "Lost Contact Seconds",
        Group = "General",
        Header = "Enhanced",
        Category = "Alerts",
        Index = 6,
        Tooltip = "Alert when a character has not reported for this many seconds.",
        Default = 60,
        Min = 10,
        Max = 600,
    },
    ['AlertsReadyPct'] = {
        DisplayName = "Ready Health and Mana Pct",
        Group = "General",
        Header = "Enhanced",
        Category = "Alerts",
        Index = 7,
        Tooltip = "Health and mana a character needs to pass the readiness check.",
        Default = 80,
        Min = 1,
        Max = 100,
    },
}

Module.CommandHandlers      = {
    ready = {
        usage = "/rgl ready",
        about = "Check health, mana, zone, bags, paused state and supplies for this character and its RGMercs peers.",
        handler = function(self)
            self:PrintReadiness()
            return true
        end,
    },
    supply = {
        usage = "/rgl supply <list|add|remove> [\"item name\"] [minimum]",
        about = "Track items this character should keep stocked, with an alert when the count drops below the minimum.",
        handler = function(self, action, ...)
            action = (action or "list"):lower()
            local args = { ..., }
            if action == "list" then
                self:PrintSupplies()
            elseif action == "add" then
                local minimum = tonumber(args[#args])
                if minimum then table.remove(args) end
                self:AddSupply(table.concat(args, " "), minimum)
            elseif action == "remove" then
                self:RemoveSupply(table.concat(args, " "))
            else
                Logger.log_error("\arUsage: /rgl supply <list|add|remove> [\"item name\"] [minimum]")
            end
            return true
        end,
    },
}

function Module:New()
    return Base.New(self)
end

function Module:Init()
    Base.Init(self)
    self.TempSettings.Conditions   = {}
    self.TempSettings.Known        = {}
    self.TempSettings.Shortages    = {}
    self.TempSettings.PeerSupplies = {}
    self.TempSettings.NextCheck    = 0
    self.TempSettings.NextSupply   = 0
    self.TempSettings.NextShare    = 0
    self.TempSettings.GraceUntil   = Globals.GetTimeSeconds() + ZONE_GRACE_SECONDS
end

function Module:OnZone()
    self.TempSettings.GraceUntil = Globals.GetTimeSeconds() + ZONE_GRACE_SECONDS
end

--- Supplies

function Module:AddSupply(name, minimum)
    name = Strings.TrimSpaces(name or "")
    if name:len() == 0 or not minimum or minimum < 1 then
        Logger.log_error("\arUsage: /rgl supply add \"item name\" <minimum>")
        return
    end

    local supplies = Tables.DeepCopy(Config:GetSetting('AlertsSupplyList') or {})
    local existing = nil
    for _, supply in ipairs(supplies) do
        if supply.name:lower() == name:lower() then existing = supply end
    end
    if existing then
        existing.min = minimum
    else
        table.insert(supplies, { name = name, min = minimum, })
    end
    Config:SetSetting('AlertsSupplyList', supplies)
    self.TempSettings.NextSupply = 0
    Logger.log_info("\agTracking \at%s\ag, minimum %d.", name, minimum)
end

function Module:RemoveSupply(name)
    name = Strings.TrimSpaces(name or "")
    local supplies = Tables.DeepCopy(Config:GetSetting('AlertsSupplyList') or {})
    for idx, supply in ipairs(supplies) do
        if supply.name:lower() == name:lower() then
            table.remove(supplies, idx)
            Config:SetSetting('AlertsSupplyList', supplies)
            self.TempSettings.NextSupply = 0
            Logger.log_info("\ayNo longer tracking \at%s\ay.", supply.name)
            return
        end
    end
    Logger.log_error("\arNot tracking an item named \at%s\ar.", name)
end

function Module.CountItem(name)
    return mq.TLO.FindItemCount("=" .. name)() or 0
end

function Module:PrintSupplies()
    local supplies = Config:GetSetting('AlertsSupplyList') or {}
    if #supplies == 0 then
        Logger.log_info("\ayNo tracked supplies. Use /rgl supply add \"item name\" <minimum>.")
    end
    for _, supply in ipairs(supplies) do
        local count = Module.CountItem(supply.name)
        Logger.log_info("%s%s\aw: %d of %d", count < supply.min and "\ar" or "\ag", supply.name, count, supply.min)
    end
end

--- Recounts tracked supplies and shares the shortages with peers.
function Module:UpdateSupplies(now)
    if now < self.TempSettings.NextSupply then return end
    self.TempSettings.NextSupply = now + SUPPLY_SECONDS

    local shortages, labels = {}, {}
    for _, supply in ipairs(Config:GetSetting('AlertsSupplyList') or {}) do
        local count = Module.CountItem(supply.name)
        if count < supply.min then
            table.insert(shortages, { name = supply.name, count = count, min = supply.min, })
            table.insert(labels, string.format("%s %d/%d", supply.name, count, supply.min))
        end
    end
    self.TempSettings.Shortages = shortages

    local summary = table.concat(labels, ", ")
    if summary ~= self.TempSettings.LastSummary or now >= self.TempSettings.NextShare then
        self.TempSettings.LastSummary = summary
        self.TempSettings.NextShare = now + SUPPLY_SHARE_SECONDS
        Comms.BroadcastMessage(self._name, "SupplyUpdate", { Name = Globals.CurLoadedChar, Server = Globals.CurServer, Summary = summary, })
    end
end

--- Peer message: another character's current supply shortages.
function Module:SupplyUpdate(data)
    if not data or data.Server ~= Globals.CurServer or not data.Name or not self.TempSettings.PeerSupplies then return end
    self.TempSettings.PeerSupplies[data.Name] = { summary = data.Summary or "", time = Globals.GetTimeSeconds(), }
end

function Module:GetSupplySummary(name, now)
    if name == Globals.CurLoadedChar then return self.TempSettings.LastSummary or "" end
    local entry = self.TempSettings.PeerSupplies[name]
    return entry and now - entry.time <= SUPPLY_EXPIRE_SECONDS and entry.summary or ""
end

--- Alerts

function Module:IsWatched(name)
    return name == Globals.CurLoadedChar or Config:GetSetting('AlertsAllPeers') or mq.TLO.Group.Member(name)() ~= nil
end

--- Lists what is wrong with a character right now.
---@param data table Heartbeat payload.
---@param ctx table { zoneId, instanceId, inCombat, minBagSlots, isSelf }
---@return table problems Array of { key, text }.
function Module.EvaluatePeer(data, ctx)
    local problems = {}
    if data.HPs ~= nil and data.HPs <= 0 then
        table.insert(problems, { key = "dead", text = "is dead", })
    end
    if data.FreeInventory ~= nil and data.FreeInventory < ctx.minBagSlots then
        table.insert(problems, { key = "bags", text = string.format("has %d free bag slots", data.FreeInventory), })
    end

    local sameZone = data.ZoneId == ctx.zoneId and data.InstanceId == ctx.instanceId
    if not ctx.isSelf and not sameZone then
        table.insert(problems, { key = "zone", delay = 60, text = string.format("is in %s", data.Zone or "another zone"), })
    end
    if data.State == "Paused" and ctx.inCombat and sameZone then
        table.insert(problems, { key = "paused", delay = 5, text = "is paused during combat", })
    end
    return problems
end

--- Raises an alert once per occurrence. A problem must hold for its delay, and must stay clear for a while before it can alert again.
---@return boolean raised
function Module:Track(id, text, delay, now)
    local condition = self.TempSettings.Conditions[id]
    if not condition or now - condition.lastSeen > REARM_SECONDS then
        condition = { since = now, raised = false, }
        self.TempSettings.Conditions[id] = condition
    elseif now - condition.lastSeen > CHECK_SECONDS * 5 and not condition.raised then
        condition.since = now
    end
    condition.lastSeen = now

    if condition.raised or now - condition.since < (delay or 0) then return false end
    condition.raised = true
    self:RaiseAlert(text)
    return true
end

function Module:RaiseAlert(text)
    Logger.log_warn("\ay[Alert] \aw%s", text)
    if Config:GetSetting('AlertsPopup') then Comms.PopUp("%s", text) end
    if Config:GetSetting('AlertsBeep') then mq.cmd("/beep") end
end

function Module:CheckPeers(now)
    local known = self.TempSettings.Known
    local ctx = {
        zoneId      = mq.TLO.Zone.ID(),
        instanceId  = mq.TLO.Me.Instance(),
        inCombat    = Globals.CurrentState == "Combat" or (mq.TLO.Me.CombatState() or ""):lower() == "combat",
        minBagSlots = Config:GetSetting('AlertsMinBagSlots') or 0,
    }

    for _, heartbeat in pairs(Comms.GetAllPeerHeartbeats(true)) do
        local data = heartbeat.Data
        if data and data.Name and data.Server == Globals.CurServer and self:IsWatched(data.Name) then
            local lastSeen = heartbeat.LastHeartbeat or 0
            if data.Name ~= Globals.CurLoadedChar then known[data.Name] = lastSeen end

            if now - lastSeen <= 5 then
                ctx.isSelf = data.Name == Globals.CurLoadedChar
                for _, problem in ipairs(Module.EvaluatePeer(data, ctx)) do
                    self:Track(data.Name .. ":" .. problem.key, string.format("%s %s", data.Name, problem.text), problem.delay, now)
                end
            end
        end
    end

    -- peers drop out of the heartbeat list once they time out, so remember who we have seen.
    for name, lastSeen in pairs(known) do
        if not self:IsWatched(name) then
            known[name] = nil
        elseif now - lastSeen > (Config:GetSetting('AlertsLostSeconds') or 60) then
            self:RaiseAlert(string.format("%s has stopped reporting", name))
            known[name] = nil
        end
    end

    for _, shortage in ipairs(self.TempSettings.Shortages) do
        self:Track("supply:" .. shortage.name:lower(), string.format("Low on %s: %d of %d", shortage.name, shortage.count, shortage.min), 0, now)
    end
end

function Module:GiveTime()
    local now = Globals.GetTimeSeconds()
    if now < self.TempSettings.NextCheck then return end
    self.TempSettings.NextCheck = now + CHECK_SECONDS

    -- heartbeats and inventory are both unreliable while zoning.
    if now < self.TempSettings.GraceUntil then return end

    self:UpdateSupplies(now)
    if Config:GetSetting('AlertsEnabled') then self:CheckPeers(now) end
end

--- Readiness

--- Builds a sorted readiness row for every peer that is currently reporting.
---@return table rows Array of { name, ready, detail }.
function Module:BuildReadiness(now)
    local rows = {}
    local readyPct = Config:GetSetting('AlertsReadyPct') or 80
    local ctx = {
        zoneId      = mq.TLO.Zone.ID(),
        instanceId  = mq.TLO.Me.Instance(),
        inCombat    = false,
        minBagSlots = Config:GetSetting('AlertsMinBagSlots') or 0,
    }

    for _, heartbeat in pairs(Comms.GetAllPeerHeartbeats(true)) do
        local data = heartbeat.Data
        if data and data.Name and data.Server == Globals.CurServer and self:IsWatched(data.Name) then
            local issues = {}
            ctx.isSelf = data.Name == Globals.CurLoadedChar
            if now - (heartbeat.LastHeartbeat or 0) > 5 then table.insert(issues, "not reporting") end
            for _, problem in ipairs(Module.EvaluatePeer(data, ctx)) do table.insert(issues, problem.text) end
            if (data.HPs or 100) > 0 and (data.HPs or 100) < readyPct then table.insert(issues, string.format("health %d%%", data.HPs)) end
            if data.Mana and data.Mana < readyPct then table.insert(issues, string.format("mana %d%%", data.Mana)) end
            if data.State == "Paused" then table.insert(issues, "paused") end

            local supplies = self:GetSupplySummary(data.Name, now)
            if supplies:len() > 0 then table.insert(issues, "low on " .. supplies) end

            table.insert(rows, { name = data.Name, ready = #issues == 0, detail = #issues == 0 and "ready" or table.concat(issues, ", "), })
        end
    end

    table.sort(rows, function(a, b) return a.name < b.name end)
    return rows
end

function Module:PrintReadiness()
    local rows, readyCount = self:BuildReadiness(Globals.GetTimeSeconds()), 0
    for _, row in ipairs(rows) do
        if row.ready then readyCount = readyCount + 1 end
        Logger.log_info("%s%s\aw: %s", row.ready and "\ag" or "\ar", row.name, row.detail)
    end
    Logger.log_info("\aw%d of %d ready.", readyCount, #rows)
end

function Module:Render()
    Base.Render(self)
    if not self.ModuleLoaded or not self.TempSettings.PeerSupplies then return end

    local colors = Globals.Constants.Colors
    ImGui.NewLine()
    if ImGui.BeginTable("##AlertsReady", 2, bit32.bor(ImGuiTableFlags.Borders, ImGuiTableFlags.Resizable)) then
        ImGui.TableSetupColumn("Character", ImGuiTableColumnFlags.WidthFixed, 120.0)
        ImGui.TableSetupColumn("Readiness", ImGuiTableColumnFlags.WidthStretch)
        ImGui.TableHeadersRow()
        for _, row in ipairs(self:BuildReadiness(Globals.GetTimeSeconds())) do
            ImGui.TableNextColumn()
            Ui.RenderText(row.name)
            ImGui.TableNextColumn()
            Ui.RenderColoredText(row.ready and colors.ConditionPassColor or colors.ConditionMidColor, row.detail)
        end
        ImGui.EndTable()
    end

    ImGui.Spacing()
    Ui.RenderText("Supplies: /rgl supply add \"item name\" <minimum>")
    local short = {}
    for _, shortage in ipairs(self.TempSettings.Shortages) do short[shortage.name] = shortage.count end
    for idx, supply in ipairs(Config:GetSetting('AlertsSupplyList') or {}) do
        ImGui.PushID("##supply_" .. idx)
        if ImGui.SmallButton("Remove") then self:RemoveSupply(supply.name) end
        ImGui.SameLine()
        Ui.RenderColoredText(short[supply.name] and colors.ConditionFailColor or colors.ConditionPassColor,
            short[supply.name] and string.format("%s: %d of %d", supply.name, short[supply.name], supply.min) or string.format("%s: stocked (min %d)", supply.name, supply.min))
        ImGui.PopID()
    end
end

return Module
