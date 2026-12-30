-- rgmercs (enhanced fork)
-- Added 2026-12-30. Not part of upstream RGMercs.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- See the LICENSE file in the project root for the full license text.

-- Plat Module: platinum per hour tracking plus the farming, selling and routine guides from EQ Plat Overlay.
local mq       = require('mq')
local ImGui    = require('ImGui')
local Guide    = require("lib.plat.guide")
local Tracker  = require("lib.plat.tracker")
local View     = require("lib.plat.view")
local Base     = require("modules.base")
local Comms    = require("utils.comms")
local Config   = require('utils.config')
local Globals  = require("utils.globals")
local Logger   = require("utils.logger")

local Module   = { _version = '1.0', _name = "Plat", _author = 'EQ Plat Overlay', }
Module.__index = Module
setmetatable(Module, { __index = Base, })

local TICK_SECONDS  = 1
local SHARE_SECONDS = 10

Module.TempSettings = {}

-- Interface value -> RGMercs setting.
Module.SettingNames = {
    goal = 'PlatGoal', level = 'PlatFarmLevel', style = 'PlatFarmStyle', opacity = 'PlatOverlayOpacity', compact = 'PlatOverlayCompact',
    day = 'PlatRoutineDay', done = 'PlatRoutineDone',
}

Module.FAQ          = {
    {
        Question = "How do I track platinum per hour and find places to farm?",
        Answer = "Open the Plat tab, or type /rgl plat to show it on your game screen. Track counts coin looted, group splits, merchant sales and Bazaar sales as they happen. " ..
            "Farm lists spots for your level, Sell covers prices and buyers, and Routine is a daily checklist.\n\n" ..
            "  /rgl plat compact shrinks the window to one line. /rgl plat pause, /rgl plat reset and /rgl plat goal 25000 also work.\n\n" ..
            "  Session shows the change in coin you carry; Plat shows what you earned and where it came from.",
        Settings_Used = "PlatOverlay",
    },
}

Module.CommandHandlers = {
    plat = {
        usage = "/rgl plat [overlay|compact|pause|reset|report|goal <amount>]",
        about = "Show or hide the platinum overlay, shrink it, pause or reset tracking, print a summary or set a goal.",
        handler = function(self, action, amount)
            action = (action or "overlay"):lower()
            local tracker = self.TempSettings.Tracker
            if action == "overlay" then
                Config:SetSetting('PlatOverlay', not Config:GetSetting('PlatOverlay'))
            elseif action == "compact" then
                Config:SetSetting('PlatOverlayCompact', not Config:GetSetting('PlatOverlayCompact'))
            elseif action == "pause" then
                tracker.paused = not tracker.paused
                Logger.log_info("\agPlatinum tracking %s.", tracker.paused and "paused" or "resumed")
            elseif action == "reset" then
                tracker:Reset()
                Logger.log_info("\agPlatinum tracking reset.")
            elseif action == "report" then
                Logger.log_info("\agPlat \aw%s/hr \ay| \awEarned \ag%s \ay| \awLooted %s, merchant %s, Bazaar %s \ay| \awSpent \ar%s",
                    View.FormatPlat(tracker:Rate()), View.FormatPlat(tracker:Earned()), View.FormatPlat(tracker.by.loot),
                    View.FormatPlat(tracker.by.sold), View.FormatPlat(tracker.by.bazaar), View.FormatPlat(tracker.by.spent))
            elseif action == "goal" and tonumber(amount) then
                Config:SetSetting('PlatGoal', tonumber(amount))
            else
                Logger.log_error("\arUsage: /rgl plat [overlay|compact|pause|reset|report|goal <amount>]")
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
    ['PlatOverlay'] = {
        DisplayName = "On-Screen Plat Overlay",
        Group = "General",
        Header = "Enhanced",
        Category = "Plat",
        Index = 1,
        Tooltip = "Show the platinum overlay on your game screen.",
        Default = false,
    },
    ['PlatOverlayCompact'] = {
        DisplayName = "Compact Plat Overlay",
        Group = "General",
        Header = "Enhanced",
        Category = "Plat",
        Index = 2,
        Tooltip = "Shrink the platinum overlay to one line.",
        Default = false,
    },
    ['PlatOverlayOpacity'] = {
        DisplayName = "Plat Overlay Opacity",
        Group = "General",
        Header = "Enhanced",
        Category = "Plat",
        Index = 3,
        Tooltip = "Opacity of the platinum overlay.",
        Default = 92,
        Min = 20,
        Max = 100,
    },
    ['PlatGoal'] = {
        DisplayName = "Platinum Goal",
        Group = "General",
        Header = "Enhanced",
        Category = "Plat",
        Index = 4,
        Tooltip = "Platinum you want to earn this session.",
        Default = 10000,
        Min = 1,
        Max = 100000000,
    },
    ['PlatFarmLevel'] = {
        DisplayName = "Farm Guide Level",
        Group = "General",
        Header = "Enhanced",
        Category = "Plat",
        Index = 5,
        Tooltip = "Level used to pick farming spots; 0 follows your character.",
        Default = 0,
        Min = 0,
        Max = 70,
    },
    ['PlatFarmStyle'] = { DisplayName = "Farm Guide Style", Type = "Custom", Default = "All", },
    ['PlatRoutineDay'] = { DisplayName = "Routine Day", Type = "Custom", Default = 0, },
    ['PlatRoutineDone'] = { DisplayName = "Routine Steps Done", Type = "Custom", Default = {}, },
}

function Module:New()
    return Base.New(self)
end

function Module:Init()
    Base.Init(self)

    local temp    = self.TempSettings
    temp.Peers    = {}
    temp.NextTick = 0
    temp.NextShare = 0
    temp.Tracker  = Tracker.new()
    temp.View     = View.new({
        tracker = temp.Tracker,
        guide   = Guide,
        get     = function(key) return Config:GetSetting(Module.SettingNames[key]) end,
        set     = function(key, value) Config:SetSetting(Module.SettingNames[key], value) end,
        level   = function() return mq.TLO.Me.Level() end,
        group   = function() return self:GroupRates() end,
    })

    for _, event in ipairs(Tracker.Events) do
        self:RegisterEvent(event.name, event.pattern, function(line) temp.Tracker:HandleLine(line, Globals.GetTimeSeconds()) end)
    end
    self:RegisterImGui("RGMercsPlatOverlay", function() self:RenderOverlay() end)
end

function Module:GiveTime()
    local temp, now = self.TempSettings, Globals.GetTimeSeconds()
    if now < temp.NextTick then return end
    temp.NextTick = now + TICK_SECONDS
    temp.Tracker:Tick(now, mq.TLO.Zone.Name())

    if now >= temp.NextShare then
        temp.NextShare = now + SHARE_SECONDS
        Comms.BroadcastMessage(self._name, "PlatUpdate", { Name = Globals.CurLoadedChar, Server = Globals.CurServer, Rate = temp.Tracker:Rate(), })
    end
end

--- Peer message: another character's platinum per hour.
function Module:PlatUpdate(data)
    if not data or not data.Name or data.Server ~= Globals.CurServer or not self.TempSettings.Peers then return end
    self.TempSettings.Peers[data.Name] = { rate = data.Rate, time = Globals.GetTimeSeconds(), }
end

--- Rates for you and your other RGMercs characters; empty when you are playing one.
function Module:GroupRates()
    local rows, now = {}, Globals.GetTimeSeconds()
    for name, peer in pairs(self.TempSettings.Peers) do
        if name ~= Globals.CurLoadedChar and now - peer.time <= SHARE_SECONDS * 3 then table.insert(rows, { name = name, rate = peer.rate, }) end
    end
    if #rows == 0 then return rows end
    table.insert(rows, { name = Globals.CurLoadedChar, rate = self.TempSettings.Tracker:Rate(), })
    table.sort(rows, function(a, b) return a.name < b.name end)
    return rows
end

function Module:Render()
    Base.Render(self)
    if not self.ModuleLoaded or not self.TempSettings.View then return end

    if ImGui.SmallButton(Config:GetSetting('PlatOverlay') and "Hide On-Screen Overlay" or "Show On-Screen Overlay") then
        Config:SetSetting('PlatOverlay', not Config:GetSetting('PlatOverlay'))
    end
    self.TempSettings.View:RenderTabs()
end

function Module:RenderOverlay()
    if not self.ModuleLoaded or not self.TempSettings.View or mq.TLO.MacroQuest.GameState() ~= "INGAME" then return end
    if not Config:GetSetting('PlatOverlay') then return end
    if not self.TempSettings.View:RenderWindow("RGMercs") then Config:SetSetting('PlatOverlay', false) end
end

return Module
