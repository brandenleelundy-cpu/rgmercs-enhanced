-- rgmercs (enhanced fork)
-- Added 2026-12-30. Not part of upstream RGMercs.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- See the LICENSE file in the project root for the full license text.

-- Session Module: experience, AA, kill, death and coin tracking, overall and per zone, with charts.
local mq           = require('mq')
local ImGui        = require('ImGui')
local Base         = require("modules.base")
local Config       = require('utils.config')
local Files        = require("utils.files")
local Globals      = require("utils.globals")
local Logger       = require("utils.logger")
local SessionChart = require("utils.session_chart")
local Tables       = require("utils.tables")
local Ui           = require("utils.ui")

local Module       = { _version = '1.1', _name = "Session", _author = 'Enhanced fork', }
Module.__index     = Module
setmetatable(Module, { __index = Base, })

local SAMPLE_SECONDS   = 2
local HISTORY_SECONDS  = 60
local HISTORY_ENTRIES  = 30
local MIN_RATE_SECONDS = 60
local VIEW_SECONDS     = 5

Module.TempSettings    = {}

Module.FAQ             = {
    {
        Question = "How do I see my experience, AA, kills and coin per hour?",
        Answer = "Open the Session tab, or type /rgl session for a summary in your MQ window.\n\n" ..
            "  /rgl session reset starts a new session.\n\n" ..
            "  /rgl session save writes the per zone totals to a CSV file in (MQconfigdir)/rgmercs/sessions.",
        Settings_Used = "",
    },
    {
        Question = "How do I chart my session or keep the chart on screen?",
        Answer = "Open Charts on the Session tab. Overlay draws every line on one chart as a percent of its own peak; Separate Charts uses real units and can compare against your average and previous session. " ..
            "Combat, deaths, zone changes and level ups can be drawn over the lines. Hover for exact values.\n\n" ..
            "  /rgl session overlay shows or hides a see-through chart on your game screen.\n\n" ..
            "  /rgl session lock makes the on-screen chart click-through; use it again to move or resize the chart.",
        Settings_Used = "SessionOverlay",
    },
}

Module.CommandHandlers = {
    session = {
        usage = "/rgl session [report|reset|save|overlay|lock]",
        about = "Report, restart or save your session totals, or toggle and lock the on-screen chart.",
        handler = function(self, action)
            action = (action or "report"):lower()
            if action == "report" then
                self:Report()
            elseif action == "reset" then
                self:Reset()
                Logger.log_info("\agSession totals reset.")
            elseif action == "save" then
                self:SaveCsv()
            elseif action == "overlay" then
                Config:SetSetting('SessionOverlay', not Config:GetSetting('SessionOverlay'))
                Logger.log_info("\agOn-screen session chart %s.", Config:GetSetting('SessionOverlay') and "shown" or "hidden")
            elseif action == "lock" then
                Config:SetSetting('SessionOverlayLocked', not Config:GetSetting('SessionOverlayLocked'))
                Logger.log_info("\agOn-screen session chart %s.", Config:GetSetting('SessionOverlayLocked') and "locked" or "unlocked")
            else
                Logger.log_error("\arUsage: /rgl session [report|reset|save|overlay|lock]")
            end
            return true
        end,
    },
}

Module.DefaultConfig   = {
    [string.format("%s_Popped", Module._name)] = {
        DisplayName = Module._name .. " Popped",
        Type = "Custom",
        Default = false,
    },
    ['SessionReportOnZone'] = {
        DisplayName = "Session Report On Zone",
        Group = "General",
        Header = "Enhanced",
        Category = "Session",
        Index = 1,
        Tooltip = "Print your session summary each time you zone.",
        Default = false,
    },
    ['SessionOverlay'] = {
        DisplayName = "On-Screen Session Chart",
        Group = "General",
        Header = "Enhanced",
        Category = "Session",
        Index = 2,
        Tooltip = "Show a see-through session chart on your game screen.",
        Default = false,
    },
    ['SessionOverlayLocked'] = {
        DisplayName = "Lock On-Screen Chart",
        Group = "General",
        Header = "Enhanced",
        Category = "Session",
        Index = 3,
        Tooltip = "Make the on-screen chart click-through and fixed in place.",
        Default = false,
    },
    ['SessionOverlayOpacity'] = {
        DisplayName = "On-Screen Chart Background",
        Group = "General",
        Header = "Enhanced",
        Category = "Session",
        Index = 4,
        Tooltip = "Background opacity of the on-screen chart.",
        Default = 35,
        Min = 0,
        Max = 100,
    },
    ['SessionChartSmoothing'] = {
        DisplayName = "Chart Smoothing Minutes",
        Group = "General",
        Header = "Enhanced",
        Category = "Session",
        Index = 5,
        Tooltip = "Minutes of activity averaged into each per hour point.",
        Default = 5,
        Min = 1,
        Max = 30,
    },
    ['SessionChartLayout'] = {
        DisplayName = "Chart Layout",
        Group = "General",
        Header = "Enhanced",
        Category = "Session",
        Index = 6,
        Tooltip = "Draw every line on one chart, or one chart per line.",
        Type = "Combo",
        ComboOptions = SessionChart.Layouts,
        Default = 1,
        Min = 1,
        Max = 2,
    },
    ['SessionChartView'] = {
        DisplayName = "Chart Values",
        Group = "General",
        Header = "Enhanced",
        Category = "Session",
        Index = 7,
        Tooltip = "Chart hourly rates or running totals.",
        Type = "Combo",
        ComboOptions = SessionChart.Views,
        Default = 1,
        Min = 1,
        Max = 2,
    },
    ['SessionChartRange'] = {
        DisplayName = "Chart Time Range",
        Group = "General",
        Header = "Enhanced",
        Category = "Session",
        Index = 8,
        Tooltip = "How much of the session to chart.",
        Type = "Combo",
        ComboOptions = SessionChart.Ranges,
        Default = 3,
        Min = 1,
        Max = 3,
    },
    ['SessionChartShow'] = {
        DisplayName = "Chart Lines and Overlays",
        Type = "Custom",
        Default = { xp = true, aa = true, kills = true, coin = false, combat = true, death = true, zone = true, level = true, average = true, previous = true, },
    },
}

--- Formats a coin amount given in copper as signed platinum.
function Module.FormatCoin(copper)
    return string.format("%.1fpp", (copper or 0) / 1000)
end

--- Formats seconds as h:mm.
function Module.FormatDuration(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    return string.format("%d:%02d", math.floor(seconds / 3600), math.floor((seconds % 3600) / 60))
end

local function newTotals()
    return { seconds = 0, combatSeconds = 0, xp = 0, xpLost = 0, aa = 0, kills = 0, deaths = 0, coin = 0, }
end

function Module:New()
    return Base.New(self)
end

function Module:Init()
    Base.Init(self)
    self:Reset()

    -- Matches the solo, group and raid messages on both Live and emu. AA only gains use the same text.
    self:RegisterEvent("SessionExpGain", "You gain#*#experience#*#", function()
        self:Bump("kills")
    end)

    self:RegisterImGui("RGMercsSessionChart", function() self:RenderOverlay() end)
end

function Module:Reset()
    local chart                = self.TempSettings.Chart
    self.TempSettings.Chart    = SessionChart.new(chart and chart:AsPrevious() or nil)
    self.TempSettings.NextView = 0
    self.TempSettings.Totals   = newTotals()
    self.TempSettings.Zones    = {}
    self.TempSettings.History  = {}
    self.TempSettings.Last     = nil
    self.TempSettings.IsDead   = false
    self.TempSettings.NextTick = 0
end

--- Returns the totals row for a zone, creating it when needed.
function Module:ZoneTotals(zoneName)
    local zones = self.TempSettings.Zones
    zones[zoneName] = zones[zoneName] or newTotals()
    return zones[zoneName]
end

--- Adds to one counter in both the session and current zone totals.
function Module:Bump(field, amount, zoneName)
    if not self.TempSettings.Totals then return end
    amount = amount or 1
    zoneName = zoneName or (self.TempSettings.Last and self.TempSettings.Last.zone) or mq.TLO.Zone.Name() or "Unknown"
    local zone = self:ZoneTotals(zoneName)
    self.TempSettings.Totals[field] = self.TempSettings.Totals[field] + amount
    zone[field] = zone[field] + amount
end

--- Reads the character values we track, or nil when they are not all readable (zoning, camping).
function Module:TakeSnapshot()
    local me = mq.TLO.Me
    local level, pctExp, zone = me.Level(), me.PctExp(), mq.TLO.Zone.Name()
    if not zone or not pctExp or (level or 0) < 1 then return nil end

    return {
        class    = me.Class.ShortName(),
        zone     = zone,
        level    = level,
        pctExp   = pctExp,
        xp       = (level * 100) + pctExp,
        aa       = (me.AAPointsTotal() or 0) + ((me.PctAAExp() or 0) / 100),
        coin     = me.Cash() or 0,
        inCombat = Globals.CurrentState == "Combat",
    }
end

--- Applies the change between the previous snapshot and this one.
function Module:ApplySnapshot(snap, now)
    local last = self.TempSettings.Last
    snap.time = now

    local chart = self.TempSettings.Chart
    if last and last.class == snap.class and snap.level > last.level then
        chart:AddEvent(now, "level", string.format("Reached level %d", snap.level))
    end
    if last and last.zone ~= snap.zone then
        chart:AddEvent(now, "zone", "Entered " .. snap.zone)
    end

    -- a persona swap changes every value at once, so take a new baseline instead of counting it.
    if not last or last.class ~= snap.class then
        self.TempSettings.Last = snap
        self.TempSettings.History = {}
        self:ZoneTotals(snap.zone)
        self:RecordHistory(now)
        return
    end

    local elapsed = now - last.time
    self:Bump("seconds", elapsed, snap.zone)
    if snap.inCombat then self:Bump("combatSeconds", elapsed, snap.zone) end

    local xpDelta = snap.xp - last.xp
    if xpDelta >= 0 then
        self:Bump("xp", xpDelta, snap.zone)
    else
        self:Bump("xpLost", -xpDelta, snap.zone)
    end

    -- spending does not change the total, so a drop only ever means an unreliable read.
    self:Bump("aa", math.max(0, snap.aa - last.aa), snap.zone)
    self:Bump("coin", snap.coin - last.coin, snap.zone)

    self.TempSettings.Last = snap
    self:RecordHistory(now)
end

function Module:RecordHistory(now)
    local history = self.TempSettings.History
    if #history > 0 and now - history[#history].time < HISTORY_SECONDS then return end

    table.insert(history, { time = now, xp = self.TempSettings.Totals.xp, aa = self.TempSettings.Totals.aa, })
    if #history > HISTORY_ENTRIES then table.remove(history, 1) end
end

--- Per hour rate for a counter; 0 until there is a minute of data.
function Module.PerHour(totals, field)
    if totals.seconds < MIN_RATE_SECONDS then return 0 end
    return totals[field] * 3600 / totals.seconds
end

--- Per hour rate over the last half hour, falling back to the whole session early on.
function Module:RecentPerHour(field)
    local oldest, last = self.TempSettings.History[1], self.TempSettings.Last
    if oldest and last and last.time - oldest.time >= MIN_RATE_SECONDS then
        return (self.TempSettings.Totals[field] - oldest[field]) * 3600 / (last.time - oldest.time)
    end
    return Module.PerHour(self.TempSettings.Totals, field)
end

--- Seconds until the next level at the recent rate, or nil when no estimate is possible.
function Module:SecondsToLevel()
    local rate, last = self:RecentPerHour("xp"), self.TempSettings.Last
    if not last or rate <= 0 then return nil end
    return (100 - last.pctExp) * 3600 / rate
end

--- The chart options currently chosen in settings.
function Module:ChartOptions()
    return {
        isRate       = Config:GetSetting('SessionChartView') ~= 2,
        window       = (Config:GetSetting('SessionChartSmoothing') or 5) * 60,
        rangeSeconds = SessionChart.RangeSeconds[Config:GetSetting('SessionChartRange')],
        show         = Config:GetSetting('SessionChartShow') or {},
    }
end

--- Stores a chart point when one is due and refreshes what the charts draw.
function Module:UpdateChart(now)
    local chart, last = self.TempSettings.Chart, self.TempSettings.Last
    local added = last and chart:AddSample(now, self.TempSettings.Totals, last.zone)
    if not added and now < self.TempSettings.NextView then return end
    self.TempSettings.NextView = now + VIEW_SECONDS

    if self.TempSettings.ChartsVisible or Config:GetSetting('SessionOverlay') then
        chart:BuildView(self:ChartOptions(), now)
    end
end

function Module:GiveTime()
    local now = Globals.GetTimeSeconds()

    -- the UI asks for a reset rather than doing it, so totals never change under a tick in progress.
    if self.TempSettings.ResetRequested then
        self.TempSettings.ResetRequested = false
        self:Reset()
    end

    if self.TempSettings.IsDead and not mq.TLO.Me.Hovering() then self.TempSettings.IsDead = false end

    if now < self.TempSettings.NextTick then return end
    self.TempSettings.NextTick = now + SAMPLE_SECONDS

    local snap = self:TakeSnapshot()
    if snap then
        self:ApplySnapshot(snap, now)
        self:UpdateChart(now)
    end
end

function Module:OnDeath()
    -- fires again every loop while hovering without a release or rez.
    if self.TempSettings.IsDead then return end
    self.TempSettings.IsDead = true
    self:Bump("deaths")
    self.TempSettings.Chart:AddEvent(Globals.GetTimeSeconds(), "death", "Died")
end

function Module:OnZone()
    if Config:GetSetting('SessionReportOnZone') then self:Report() end
end

--- Zone names sorted by time spent, longest first.
function Module:SortedZones()
    local names = {}
    for name in pairs(self.TempSettings.Zones) do table.insert(names, name) end
    table.sort(names, function(a, b)
        local timeA, timeB = self.TempSettings.Zones[a].seconds, self.TempSettings.Zones[b].seconds
        if timeA == timeB then return a < b end
        return timeA > timeB
    end)
    return names
end

function Module:Report()
    local totals = self.TempSettings.Totals
    local toLevel = self:SecondsToLevel()

    Logger.log_info("\agSession \aw%s \ay| \awExp \ag+%.2f%% \aw(%.2f%%/hr) \ay| \awAA \ag+%.2f \aw(%.2f/hr)",
        Module.FormatDuration(totals.seconds), totals.xp, Module.PerHour(totals, "xp"), totals.aa, Module.PerHour(totals, "aa"))
    Logger.log_info("\awKills \ag%d \aw(%.0f/hr) \ay| \awDeaths \ar%d \ay| \awNet coin \ag%s \ay| \awNext level \ag%s",
        totals.kills, Module.PerHour(totals, "kills"), totals.deaths, Module.FormatCoin(totals.coin),
        toLevel and Module.FormatDuration(toLevel) or "n/a")
end

--- Builds the CSV text for the current session.
function Module:BuildCsv()
    local lines = { "zone,minutes,combat_minutes,exp_pct,exp_lost_pct,aa,kills,deaths,net_platinum", }
    for _, name in ipairs(self:SortedZones()) do
        local z = self.TempSettings.Zones[name]
        table.insert(lines, string.format('"%s",%.1f,%.1f,%.3f,%.3f,%.3f,%d,%d,%.3f', name:gsub('"', '""'),
            z.seconds / 60, z.combatSeconds / 60, z.xp, z.xpLost, z.aa, z.kills, z.deaths, z.coin / 1000))
    end
    return table.concat(lines, "\n") .. "\n"
end

function Module:SaveCsv()
    local path = string.format("%s/rgmercs/sessions/%s_%s_%s.csv", mq.configDir, Globals.CurServerNormalized, Globals.CurLoadedChar,
        os.date("%Y%m%d_%H%M%S"))

    local created, dirError = Files.make_p_for_file(path)
    local file, openError
    if created then file, openError = io.open(path, "w") end
    if not file then
        Logger.log_error("\arCould not save the session to %s: %s", path, dirError or openError or "unknown error")
        return
    end

    file:write(self:BuildCsv())
    file:close()
    Logger.log_info("\agSession saved to \at%s", path)
end

--- Forces the chart to be rebuilt on the next tick after an option changes.
function Module:RefreshChart()
    self.TempSettings.NextView = 0
end

function Module:RenderChartCombo(id, setting, options)
    ImGui.SetNextItemWidth(170)
    local selected, changed = ImGui.Combo(id, Config:GetSetting(setting), options, #options)
    if changed then
        Config:SetSetting(setting, selected)
        self:RefreshChart()
    end
end

function Module:RenderChartToggles(entries)
    local show = Config:GetSetting('SessionChartShow') or {}
    local separate = Config:GetSetting('SessionChartLayout') == 2
    for idx, entry in ipairs(entries) do
        if entry.separateOnly and not separate then break end
        if idx > 1 and idx ~= 5 then ImGui.SameLine() end
        local checked, changed = ImGui.Checkbox(entry.label .. "##SessionShow", show[entry.key] == true)
        if changed then
            local updated = Tables.DeepCopy(show)
            updated[entry.key] = checked
            Config:SetSetting('SessionChartShow', updated)
            self:RefreshChart()
        end
    end
end

function Module:RenderCharts()
    self.TempSettings.ChartsVisible = ImGui.CollapsingHeader("Charts")
    if not self.TempSettings.ChartsVisible then return end

    self:RenderChartCombo("##SessionLayout", 'SessionChartLayout', SessionChart.Layouts)
    ImGui.SameLine()
    self:RenderChartCombo("##SessionView", 'SessionChartView', SessionChart.Views)
    ImGui.SameLine()
    self:RenderChartCombo("##SessionRange", 'SessionChartRange', SessionChart.Ranges)
    self:RenderChartToggles(SessionChart.Metrics)
    self:RenderChartToggles(SessionChart.Overlays)

    local overlay, changed = ImGui.Checkbox("Show On Game Screen", Config:GetSetting('SessionOverlay'))
    if changed then Config:SetSetting('SessionOverlay', overlay) end
    ImGui.SameLine()
    local locked, lockChanged = ImGui.Checkbox("Click-Through", Config:GetSetting('SessionOverlayLocked'))
    if lockChanged then Config:SetSetting('SessionOverlayLocked', locked) end
    Ui.Tooltip("Lock the on-screen chart in place and let clicks reach the game.")

    local layout = Config:GetSetting('SessionChartLayout')
    self.TempSettings.Chart:Render({ id = "Tab", layout = layout, height = layout == 2 and 170 or 280, })
end

--- Draws the see-through chart window on the game screen.
function Module:RenderOverlay()
    if not self.ModuleLoaded or not self.TempSettings.Chart then return end
    if mq.TLO.MacroQuest.GameState() ~= "INGAME" or not Config:GetSetting('SessionOverlay') then return end

    local flags = bit32.bor(ImGuiWindowFlags.NoTitleBar, ImGuiWindowFlags.NoScrollbar, ImGuiWindowFlags.NoFocusOnAppearing, ImGuiWindowFlags.NoNav)
    if Config:GetSetting('SessionOverlayLocked') then flags = bit32.bor(flags, ImGuiWindowFlags.NoInputs) end

    ImGui.SetNextWindowSize(ImVec2(520, 240), ImGuiCond.FirstUseEver)
    ImGui.SetNextWindowBgAlpha((Config:GetSetting('SessionOverlayOpacity') or 35) / 100)
    local _, show = ImGui.Begin("Session Chart##RGMercsSessionOverlay", true, flags)
    if show then
        self.TempSettings.Chart:Render({ id = "Overlay", layout = 1, height = -1, transparent = true, compact = true, })
    end
    ImGui.End()
end

function Module:Render()
    Base.Render(self)
    if not self.ModuleLoaded or not self.TempSettings.Totals then return end

    local totals = self.TempSettings.Totals
    local toLevel = self:SecondsToLevel()
    local rows = {
        { "Time",             Module.FormatDuration(totals.seconds), string.format("%.0f%% in combat", totals.seconds > 0 and totals.combatSeconds * 100 / totals.seconds or 0), },
        { "Experience",       string.format("+%.2f%%", totals.xp),   string.format("%.2f%%/hr", Module.PerHour(totals, "xp")), },
        { "Recent Exp",       "",                                    string.format("%.2f%%/hr", self:RecentPerHour("xp")), },
        { "Experience Lost",  string.format("%.2f%%", totals.xpLost), "", },
        { "AA",               string.format("+%.2f", totals.aa),     string.format("%.2f/hr", Module.PerHour(totals, "aa")), },
        { "Kills (with exp)", tostring(totals.kills),                string.format("%.0f/hr", Module.PerHour(totals, "kills")), },
        { "Deaths",           tostring(totals.deaths),               "", },
        { "Net Coin",         Module.FormatCoin(totals.coin),        Module.FormatCoin(Module.PerHour(totals, "coin")) .. "/hr", },
        { "Next Level",       toLevel and Module.FormatDuration(toLevel) or "n/a", "", },
    }

    ImGui.NewLine()
    if ImGui.BeginTable("##SessionTotals", 3, bit32.bor(ImGuiTableFlags.BordersInner, ImGuiTableFlags.SizingFixedFit)) then
        for _, row in ipairs(rows) do
            for _, cell in ipairs(row) do
                ImGui.TableNextColumn()
                Ui.RenderText(cell)
            end
        end
        ImGui.EndTable()
    end

    if ImGui.SmallButton("Reset Session") then self.TempSettings.ResetRequested = true end
    ImGui.SameLine()
    if ImGui.SmallButton("Save CSV") then self:SaveCsv() end

    self:RenderCharts()

    if ImGui.BeginTable("##SessionZones", 6, bit32.bor(ImGuiTableFlags.Borders, ImGuiTableFlags.Resizable)) then
        for _, header in ipairs({ "Zone", "Time", "Exp/hr", "AA/hr", "Kills/hr", "Net Coin", }) do
            ImGui.TableSetupColumn(header)
        end
        ImGui.TableHeadersRow()
        for _, name in ipairs(self:SortedZones()) do
            local z = self.TempSettings.Zones[name]
            local cells = {
                name, Module.FormatDuration(z.seconds), string.format("%.2f%%", Module.PerHour(z, "xp")), string.format("%.2f", Module.PerHour(z, "aa")),
                string.format("%.0f", Module.PerHour(z, "kills")), Module.FormatCoin(z.coin),
            }
            for _, cell in ipairs(cells) do
                ImGui.TableNextColumn()
                Ui.RenderText(cell)
            end
        end
        ImGui.EndTable()
    end
end

return Module
