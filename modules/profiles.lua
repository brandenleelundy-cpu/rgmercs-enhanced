-- rgmercs (enhanced fork)
-- Added 2026-12-30. Not part of upstream RGMercs.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- See the LICENSE file in the project root for the full license text.

-- Profiles Module: named snapshots of behavior settings that can be swapped as a set.
local mq        = require('mq')
local ImGui     = require('ImGui')
local Set       = require('mq.set')
local Base      = require("modules.base")
local Config    = require('utils.config')
local Globals   = require("utils.globals")
local Logger    = require("utils.logger")
local Strings   = require("utils.strings")
local Tables    = require("utils.tables")
local Ui        = require("utils.ui")

local Module    = { _version = '1.0', _name = "Profiles", _author = 'Enhanced fork', }
Module.__index  = Module
setmetatable(Module, { __index = Base, })

local SITUATION_SETTLE_SECONDS   = 5

Module.Situations                = { "Solo", "Group", "Raid", }

-- What the character is doing right now rather than how it is configured, so loading a profile can't send it running.
Module.LiveStateSettings         = Set.new({ "DoPull", "ChaseOn", "ChaseTarget", "ReturnToCamp", "DoDrag", })

Module.TempSettings              = {}
Module.TempSettings.NewName      = ""

Module.FAQ                       = {
    {
        Question = "How do I save my settings as a profile and switch between raid, group and solo setups?",
        Answer = "Set RGMercs up the way you want, then /rgl profile save raid. Repeat for each setup and swap with /rgl profile load raid, or use the Profiles tab.\n\n" ..
            "  Profiles hold Movement, Combat, Abilities and Items settings for this character and class. UI, announcement, list and server-wide settings are left alone, " ..
            "and so are pull, chase, camp and drag on/off states.\n\n" ..
            "  /rgl profile undo puts back what you had before the last load.\n\n" ..
            "  /rgl profile auto raid <name> picks the profile to use when you enter a raid. Enable Auto Switch Profiles to act on it.",
        Settings_Used = "ProfileAutoSwitch",
    },
}

Module.DefaultConfig             = {
    [string.format("%s_Popped", Module._name)] = {
        DisplayName = Module._name .. " Popped",
        Type = "Custom",
        Default = false,
    },
    ['ProfileList'] = {
        DisplayName = "Saved Profiles",
        Type = "Custom",
        Default = {},
    },
    ['ProfileAutoMap'] = {
        DisplayName = "Profile Auto Switch Map",
        Type = "Custom",
        Default = {},
    },
    ['ProfileAutoSwitch'] = {
        DisplayName = "Auto Switch Profiles",
        Group = "General",
        Header = "Enhanced",
        Category = "Profiles",
        Index = 1,
        Tooltip = "Load the assigned profile when you move between solo, group and raid.",
        Default = false,
    },
}

Module.CommandHandlers           = {
    profile = {
        usage = "/rgl profile <list|save|load|delete|undo|auto> [name]",
        about = "Save and swap named sets of settings. For auto: /rgl profile auto <solo|group|raid> [name].",
        handler = function(self, action, ...)
            action = (action or "list"):lower()
            local args = { ..., }
            local name = Module.CleanName(table.concat(args, " "))

            if action == "list" then
                self:PrintList()
            elseif action == "undo" then
                self:Undo()
            elseif action == "auto" then
                local situation = table.remove(args, 1)
                self:SetAutoProfile(situation, Module.CleanName(table.concat(args, " ")))
            elseif name:len() > 0 and action == "save" then
                self:SaveProfile(name)
            elseif name:len() > 0 and action == "load" then
                self:LoadProfile(name)
            elseif name:len() > 0 and action == "delete" then
                self:DeleteProfile(name)
            else
                Logger.log_error("\arUsage: /rgl profile <list|save|load|delete|undo|auto> [name]")
            end
            return true
        end,
    },
}

function Module.CleanName(name)
    return Strings.TrimSpaces(name or "")
end

function Module:New()
    return Base.New(self)
end

--- True when a setting describes behavior a profile should carry.
function Module.IsProfileSetting(name, default)
    if default.Type == "Custom" or default.Type == "Color" or default.Scope or default.Group == "General" then return false end
    if Module.LiveStateSettings:contains(name) then return false end
    local valueType = type(default.Default)
    return valueType == "boolean" or valueType == "number" or valueType == "string"
end

--- Collects the current value of every setting a profile carries.
function Module:Capture()
    local values = {}
    for _, defaults in pairs(Config:GetAllModuleDefaultSettings()) do
        for name, default in pairs(defaults) do
            if Module.IsProfileSetting(name, default) then values[name] = Config:GetSetting(name) end
        end
    end
    return values
end

--- Finds a saved profile, ignoring case.
---@return string|nil savedName
---@return table|nil profile
function Module:FindProfile(name)
    for savedName, profile in pairs(Config:GetSetting('ProfileList') or {}) do
        if savedName:lower() == name:lower() then return savedName, profile end
    end
    return nil, nil
end

function Module:SaveProfile(name)
    local profiles = Tables.DeepCopy(Config:GetSetting('ProfileList') or {})
    local savedName = self:FindProfile(name) or name
    local values = self:Capture()

    profiles[savedName] = { saved = os.date("%Y-%m-%d %H:%M"), values = values, }
    Config:SetSetting('ProfileList', profiles)
    Logger.log_info("\agSaved profile \at%s\ag with %d settings.", savedName, Tables.GetTableSize(values))
end

function Module:DeleteProfile(name)
    local savedName = self:FindProfile(name)
    if not savedName then
        Logger.log_error("\arNo profile named \at%s\ar.", name)
        return
    end

    local profiles = Tables.DeepCopy(Config:GetSetting('ProfileList'))
    profiles[savedName] = nil
    Config:SetSetting('ProfileList', profiles)

    local autoMap = Tables.DeepCopy(Config:GetSetting('ProfileAutoMap') or {})
    for _, situation in ipairs(Module.Situations) do
        if autoMap[situation] == savedName then autoMap[situation] = nil end
    end
    Config:SetSetting('ProfileAutoMap', autoMap)
    Logger.log_info("\ayDeleted profile \at%s\ay.", savedName)
end

--- Applies saved values, touching only settings that differ and still exist.
---@return number changed
---@return number skipped
function Module:ApplyValues(values)
    local pending, changed, skipped = {}, 0, 0

    for _, name in ipairs(self:SortedKeys(values)) do
        local default = Config:HaveSetting(name) and Config:GetSettingDefaults(name) or nil
        if default and Module.IsProfileSetting(name, default) and type(values[name]) == type(default.Default) then
            if Config:GetSetting(name) ~= values[name] then table.insert(pending, name) end
        else
            skipped = skipped + 1
        end
    end

    for _, name in ipairs(pending) do
        Config:SetSetting(name, values[name])
    end

    -- some settings rewrite others when they change (Manual Mode), so settle on the saved values without callbacks.
    for name, value in pairs(values) do
        local default = Config:HaveSetting(name) and Config:GetSettingDefaults(name) or nil
        if default and Module.IsProfileSetting(name, default) and type(value) == type(default.Default) and Config:GetSetting(name) ~= value then
            Config:SetSetting(name, value, false, true)
        end
    end

    for _, name in ipairs(pending) do
        if Config:GetSetting(name) == values[name] then changed = changed + 1 else skipped = skipped + 1 end
    end
    return changed, skipped
end

function Module:SortedKeys(t)
    local keys = {}
    for key in pairs(t or {}) do table.insert(keys, key) end
    table.sort(keys, function(a, b) return a:lower() < b:lower() end)
    return keys
end

function Module:LoadProfile(name)
    local savedName, profile = self:FindProfile(name)
    if not savedName or not profile then
        Logger.log_error("\arNo profile named \at%s\ar.", name)
        return
    end

    self.TempSettings.UndoValues = self:Capture()
    self.TempSettings.UndoClass = Globals.CurLoadedClass
    local changed, skipped = self:ApplyValues(profile.values)
    self.TempSettings.Active = savedName
    Logger.log_info("\agLoaded profile \at%s\ag: %d settings changed%s.", savedName, changed,
        skipped > 0 and string.format(", %d skipped", skipped) or "")
end

function Module:Undo()
    if not self.TempSettings.UndoValues or self.TempSettings.UndoClass ~= Globals.CurLoadedClass then
        Logger.log_error("\arThere is no profile load to undo.")
        return
    end

    local changed = self:ApplyValues(self.TempSettings.UndoValues)
    self.TempSettings.UndoValues = nil
    self.TempSettings.Active = nil
    Logger.log_info("\agRestored %d settings from before the last profile load.", changed)
end

--- Assigns a profile to solo, group or raid; an empty name clears it.
function Module:SetAutoProfile(situation, name)
    local match = nil
    for _, known in ipairs(Module.Situations) do
        if known:lower() == (situation or ""):lower() then match = known end
    end
    if not match then
        Logger.log_error("\arUsage: /rgl profile auto <solo|group|raid> [name]")
        return
    end

    local savedName = nil
    if name:len() > 0 then
        savedName = self:FindProfile(name)
        if not savedName then
            Logger.log_error("\arNo profile named \at%s\ar.", name)
            return
        end
    end

    local autoMap = Tables.DeepCopy(Config:GetSetting('ProfileAutoMap') or {})
    autoMap[match] = savedName
    Config:SetSetting('ProfileAutoMap', autoMap)
    Logger.log_info("\ag%s profile: \at%s", match, savedName or "none")
end

function Module:PrintList()
    local profiles = Config:GetSetting('ProfileList') or {}
    local names = self:SortedKeys(profiles)
    if #names == 0 then
        Logger.log_info("\ayNo saved profiles. Use /rgl profile save <name>.")
    end
    for _, name in ipairs(names) do
        Logger.log_info("\at%s \aw(saved %s)%s", name, profiles[name].saved or "?", self.TempSettings.Active == name and " \ag[last loaded]" or "")
    end
end

function Module.GetSituation()
    if (mq.TLO.Raid.Members() or 0) > 0 then return "Raid" end
    if (mq.TLO.Group.Members() or 0) > 0 then return "Group" end
    return "Solo"
end

--- Loads the assigned profile once a solo/group/raid change has settled and combat is over.
function Module:CheckAutoSwitch(situation, now, inCombat)
    local temp = self.TempSettings

    if not temp.Situation then
        temp.Situation = situation
        return
    end

    if situation == temp.Situation then
        temp.PendingSituation = nil
        return
    end

    if situation ~= temp.PendingSituation then
        temp.PendingSituation = situation
        temp.PendingSince = now
        return
    end

    if inCombat or now - temp.PendingSince < SITUATION_SETTLE_SECONDS then return end

    temp.Situation = situation
    temp.PendingSituation = nil

    if not Config:GetSetting('ProfileAutoSwitch') then return end
    local name = (Config:GetSetting('ProfileAutoMap') or {})[situation]
    if name then self:LoadProfile(name) end
end

function Module:GiveTime()
    -- the UI queues work here because settings callbacks must not run on the render thread.
    local action = self.TempSettings.QueuedAction
    if action then
        self.TempSettings.QueuedAction = nil
        self[action.fn](self, action.arg, action.arg2)
    end

    self:CheckAutoSwitch(Module.GetSituation(), Globals.GetTimeSeconds(), Globals.CurrentState == "Combat")
end

function Module:Queue(fn, arg, arg2)
    self.TempSettings.QueuedAction = { fn = fn, arg = arg, arg2 = arg2, }
end

function Module:Render()
    Base.Render(self)
    if not self.ModuleLoaded then return end

    ImGui.NewLine()
    self.TempSettings.NewName = ImGui.InputText("##NewProfileName", self.TempSettings.NewName or "")
    ImGui.SameLine()
    if ImGui.SmallButton("Save Current Settings") then
        local name = Module.CleanName(self.TempSettings.NewName)
        if name:len() > 0 then
            self:Queue("SaveProfile", name)
            self.TempSettings.NewName = ""
        end
    end
    Ui.Tooltip("Save your current settings under this name, replacing any profile that already uses it.")

    if self.TempSettings.UndoValues then
        if ImGui.SmallButton("Undo Last Load") then self:Queue("Undo") end
        Ui.Tooltip("Put back the settings you had before the last profile load.")
    end

    local profiles = Config:GetSetting('ProfileList') or {}
    local names = self:SortedKeys(profiles)
    if #names == 0 then
        Ui.RenderText("No saved profiles yet.")
        return
    end

    local autoMap = Config:GetSetting('ProfileAutoMap') or {}
    if ImGui.BeginTable("##ProfileTable", 4, bit32.bor(ImGuiTableFlags.Borders, ImGuiTableFlags.Resizable)) then
        for _, header in ipairs({ "Profile", "Saved", "Auto Load For", "Controls", }) do
            ImGui.TableSetupColumn(header)
        end
        ImGui.TableHeadersRow()

        for _, name in ipairs(names) do
            ImGui.PushID("##profile_" .. name)
            ImGui.TableNextColumn()
            if self.TempSettings.Active == name then
                Ui.RenderColoredText(Globals.Constants.Colors.ConditionPassColor, name)
                Ui.Tooltip("This was the last profile loaded.")
            else
                Ui.RenderText(name)
            end
            ImGui.TableNextColumn()
            Ui.RenderText(profiles[name].saved or "?")
            ImGui.TableNextColumn()
            for idx, situation in ipairs(Module.Situations) do
                if idx > 1 then ImGui.SameLine() end
                local assigned = autoMap[situation] == name
                if ImGui.SmallButton(assigned and ("[" .. situation .. "]") or situation) then
                    self:Queue("SetAutoProfile", situation, assigned and "" or name)
                end
            end
            ImGui.TableNextColumn()
            if ImGui.SmallButton("Load") then self:Queue("LoadProfile", name) end
            ImGui.SameLine()
            if ImGui.SmallButton("Delete") then self:Queue("DeleteProfile", name) end
            Ui.Tooltip("Delete this profile immediately.")
            ImGui.PopID()
        end
        ImGui.EndTable()
    end
end

return Module
