-- EQ Plat Overlay interface: the Track, Farm, Sell and Routine tabs, plus the on-screen window.
-- Shared by the RGMercs Plat module and the standalone platoverlay script.
-- SPDX-License-Identifier: GPL-3.0-or-later

local ImGui       = require('ImGui')

local View        = {}
View.__index      = View

View.Styles       = { "All", "Solo", "Group", "Forum", }
View.Fades        = { 100, 92, 80, 65, 50, }
View.MIN_LEVEL    = 20
View.MAX_LEVEL    = 70

-- Every value the interface remembers. The host supplies storage for these.
View.Defaults     = { goal = 10000, level = 0, style = "All", opacity = 92, compact = false, day = 0, done = {}, }

local function hex(value, alpha)
    return ImVec4(math.floor(value / 65536) % 256 / 255, math.floor(value / 256) % 256 / 255, value % 256 / 255, alpha or 1)
end

local COLORS      = {
    window = 0x12161c, panel = 0x1c222b, line = 0x343e4c, text = 0xe6ebf2, dim = 0x9ba8b9,
    plat = 0xc9d8ee, gain = 0x8ed3a4, spend = 0xe59a86, here = 0x26394a,
}

--- Dates

--- Days since 1970-01-01 for a calendar date.
function View.DayNumber(year, month, day)
    if month <= 2 then year = year - 1 end
    local era = math.floor(year / 400)
    local yearOfEra = year - era * 400
    local dayOfYear = math.floor((153 * (month + (month > 2 and -3 or 9)) + 2) / 5) + day - 1
    return era * 146097 + yearOfEra * 365 + math.floor(yearOfEra / 4) - math.floor(yearOfEra / 100) + dayOfYear - 719468
end

--- Current day number in Pacific time, when Fangbreaker's zone bonuses reroll. US daylight saving: 2nd Sunday of March to 1st of November.
function View.PacificDay(utcSeconds)
    local function firstSundayFrom(dayNumber)
        return dayNumber + (7 - (dayNumber + 4) % 7) % 7
    end
    local year = os.date("!*t", utcSeconds).year
    local starts = firstSundayFrom(View.DayNumber(year, 3, 8)) * 86400 + 10 * 3600
    local ends = firstSundayFrom(View.DayNumber(year, 11, 1)) * 86400 + 9 * 3600
    local offset = (utcSeconds >= starts and utcSeconds < ends) and 7 or 8
    return math.floor((utcSeconds - offset * 3600) / 86400)
end

--- Text

local function commas(number)
    local text = string.format("%.0f", math.abs(number))
    text = text:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (number < 0 and "-" or "") .. text
end

function View.FormatPlat(value)
    if not value then return "-" end
    if math.abs(value) >= 100 then return commas(value) end
    return string.format("%.1f", value)
end

function View.FormatClock(seconds)
    seconds = math.floor(seconds)
    return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

function View.FormatSpan(seconds)
    local minutes = math.floor(seconds / 60) + 1
    if minutes < 60 then return string.format("%d min", minutes) end
    return string.format("%d h %02d min", math.floor(minutes / 60), minutes % 60)
end

--- Logic shared by the tabs and commands

---@param opts table { tracker, guide, get = function(key), set = function(key, value), level = function(), group = function()? }
function View.new(opts)
    return setmetatable({ tracker = opts.tracker, guide = opts.guide, get = opts.get, set = opts.set, level = opts.level, group = opts.group, }, View)
end

--- Moves the goal to the next listed amount up or down.
function View:StepGoal(step)
    local goals, current = self.guide.Goals, self.get("goal")
    local nearest = 1
    for idx, goal in ipairs(goals) do
        if math.abs(goal - current) < math.abs(goals[nearest] - current) then nearest = idx end
    end
    self.set("goal", goals[math.max(1, math.min(#goals, nearest + step))])
end

--- The level spots are filtered by. A saved level of 0 follows your character.
function View:FarmLevel()
    local saved = self.get("level")
    local level = saved > 0 and saved or self.level() or 50
    return math.max(View.MIN_LEVEL, math.min(View.MAX_LEVEL, level))
end

function View.IsHere(spot, zone)
    zone = (zone or ""):lower():gsub("`", "'")
    if zone == "" then return false end
    for _, keyword in ipairs(spot.zones) do
        if zone:find((keyword:gsub("`", "'")), 1, true) then return true end
    end
    return false
end

--- Spots for a level and style, with the zone you are in first and then the highest starting level.
function View:FindSpots(level, style, zone)
    local found = {}
    for idx, spot in ipairs(self.guide.Spots) do
        local styleOk = style == "All" or spot.style == style or (style == "Forum" and spot.note ~= "") or (style == "Solo" and spot.style == "Craft")
        if styleOk and level >= spot.min and level <= spot.max then
            table.insert(found, { spot = spot, here = View.IsHere(spot, zone), order = idx, })
        end
    end
    table.sort(found, function(a, b)
        if a.here ~= b.here then return a.here end
        if a.spot.min ~= b.spot.min then return a.spot.min > b.spot.min end
        return a.order < b.order
    end)
    return found
end

--- Checked routine steps for today; yesterday's checks do not count.
function View:RoutineDone(today)
    local done = {}
    if self.get("day") == today then
        for _, idx in ipairs(self.get("done")) do done[idx] = true end
    end
    return done
end

function View:ToggleRoutine(idx, today)
    local done, list = self:RoutineDone(today), {}
    done[idx] = not done[idx] or nil
    for step = 1, #self.guide.Routine do
        if done[step] then table.insert(list, step) end
    end
    self.set("day", today)
    self.set("done", list)
end

function View:NextUnlock(today)
    for _, unlock in ipairs(self.guide.Unlocks) do
        local days = View.DayNumber(unlock.year, unlock.month, unlock.day) - today
        if days >= 0 then return unlock, days end
    end
    return nil, nil
end

--- Drawing

local function colored(name, text)
    ImGui.TextColored(hex(COLORS[name]), text)
end

local function wrapped(name, text)
    ImGui.PushStyleColor(ImGuiCol.Text, hex(COLORS[name]))
    ImGui.TextWrapped(text)
    ImGui.PopStyleColor(1)
end

--- Places the cursor so text ends at the right edge of the current line.
local function rightAlign(text)
    ImGui.SameLine()
    local available = ImGui.GetContentRegionAvailVec().x
    local width = ImGui.CalcTextSizeVec(text).x
    if available > width then ImGui.SetCursorPosX(ImGui.GetCursorPosX() + available - width) end
end

local function beginCard(id, background)
    ImGui.PushStyleColor(ImGuiCol.ChildBg, hex(COLORS[background or "panel"]))
    ImGui.BeginChild(id, ImVec2(0, 0), bit32.bor(ImGuiChildFlags.AutoResizeY, ImGuiChildFlags.AlwaysUseWindowPadding), ImGuiWindowFlags.None)
end

local function endCard()
    ImGui.EndChild()
    ImGui.PopStyleColor(1)
end

local function feedLine(label, amount, color)
    ImGui.Text(label:len() < 36 and label or label:sub(1, 33) .. "...")
    rightAlign(amount)
    colored(color, amount)
end

function View:RenderTrack()
    local tracker, get = self.tracker, self.get
    local rate, earned = tracker:Rate(), tracker:Earned()

    ImGui.PushFont(ImGui.GetFont(), ImGui.GetFontSize() * 1.9)
    colored("plat", View.FormatPlat(rate))
    ImGui.PopFont()
    ImGui.SameLine()
    colored("dim", rate and "plat per hour" or "plat per hour (after a minute)")
    if tracker.zone then colored("dim", tracker.zone) end

    local cells = {
        { "Earned", View.FormatPlat(earned), },             { "Time", View.FormatClock(tracker.seconds), },     { "Spent", View.FormatPlat(tracker.by.spent), },
        { "Coin looted", View.FormatPlat(tracker.by.loot), }, { "Merchant", View.FormatPlat(tracker.by.sold), }, { "Bazaar", View.FormatPlat(tracker.by.bazaar), },
    }
    if ImGui.BeginTable("##PlatNumbers", 3, ImGuiTableFlags.SizingStretchSame) then
        for _, cell in ipairs(cells) do
            ImGui.TableNextColumn()
            colored("dim", cell[1])
            ImGui.Text(cell[2])
        end
        ImGui.EndTable()
    end

    local goal = get("goal")
    local left = tracker:SecondsToGoal(goal)
    ImGui.Text("Goal " .. commas(goal) .. (left == 0 and "  reached" or left and "  about " .. View.FormatSpan(left) .. " to go" or ""))
    ImGui.SameLine()
    if ImGui.SmallButton("-##PlatGoal") then self:StepGoal(-1) end
    ImGui.SameLine()
    if ImGui.SmallButton("+##PlatGoal") then self:StepGoal(1) end
    ImGui.PushStyleColor(ImGuiCol.PlotHistogram, hex(COLORS.gain))
    ImGui.ProgressBar(math.max(0, math.min(1, earned / goal)), ImVec2(-1, 6), "")
    ImGui.PopStyleColor(1)

    if ImGui.SmallButton(tracker.paused and "Resume" or "Pause") then tracker.paused = not tracker.paused end
    ImGui.SameLine()
    if ImGui.SmallButton("Reset") then tracker:RequestReset() end
    ImGui.Separator()

    local group = self.group and self.group() or {}
    if #group > 0 then
        local total = 0
        colored("dim", "Your characters, plat per hour")
        for _, member in ipairs(group) do
            total = total + (member.rate or 0)
            feedLine(member.name, View.FormatPlat(member.rate), "plat")
        end
        feedLine("Together", View.FormatPlat(total), "gain")
    end

    local zones = tracker:BestZones(3)
    if #zones > 0 then
        colored("dim", "Best zones, plat per hour")
        for _, zone in ipairs(zones) do feedLine(zone.name, View.FormatPlat(zone.rate), "plat") end
    end

    colored("dim", "Latest")
    if #tracker.feed == 0 then wrapped("dim", "Loot a corpse or sell something, and it shows up here.") end
    for idx = 1, math.min(5, #tracker.feed) do
        local entry = tracker.feed[idx]
        local spent = entry.kind == "spent"
        feedLine(entry.label, (spent and "-" or "+") .. View.FormatPlat(entry.amount), spent and "spend" or "gain")
    end
end

function View:RenderFarm()
    local level, style = self:FarmLevel(), self.get("style")

    ImGui.Text("Level " .. level)
    ImGui.SameLine()
    if ImGui.SmallButton("-##PlatLevel") then self.set("level", math.max(View.MIN_LEVEL, level - 5)) end
    ImGui.SameLine()
    if ImGui.SmallButton("+##PlatLevel") then self.set("level", math.min(View.MAX_LEVEL, level + 5)) end
    ImGui.SameLine()
    if self.get("level") > 0 then
        if ImGui.SmallButton("Use Mine") then self.set("level", 0) end
    else
        colored("dim", "(yours)")
    end
    for idx, name in ipairs(View.Styles) do
        if idx > 1 then ImGui.SameLine() end
        if ImGui.SmallButton(style == name and "[" .. name .. "]" or name .. "##PlatStyle") then self.set("style", name) end
    end

    ImGui.BeginChild("##PlatFarmList", ImVec2(0, 0), ImGuiChildFlags.None, ImGuiWindowFlags.None)
    local spots = self:FindSpots(level, style, self.tracker.zone)
    for idx, entry in ipairs(spots) do
        local spot = entry.spot
        beginCard("##PlatSpot" .. idx, entry.here and "here" or "panel")
        colored("plat", spot.name)
        colored(entry.here and "gain" or "dim", string.format("%s%s %d-%d", entry.here and "You are here  " or "", spot.style, spot.min, spot.max))
        ImGui.TextWrapped(spot.tip)
        for said in spot.note:gmatch("[^\n]+") do
            wrapped("dim", said:find("^Allakhazam:") and said or "Forum: " .. said)
        end
        endCard()
    end
    if #spots == 0 then wrapped("dim", string.format("No %s spots listed at level %d. Try All or another level.", style:lower(), level)) end
    wrapped("dim", "Level ranges are a guide, and player numbers are mostly old or from other servers. Your own plat per hour on Track is the real test.")
    ImGui.EndChild()
end

function View:RenderSell()
    ImGui.BeginChild("##PlatSellList", ImVec2(0, 0), ImGuiChildFlags.None, ImGuiWindowFlags.None)
    for idx, section in ipairs(self.guide.Sell) do
        colored("plat", section.title)
        beginCard("##PlatSell" .. idx)
        for _, item in ipairs(section.items) do ImGui.TextWrapped(item) end
        endCard()
    end
    ImGui.EndChild()
end

function View:RenderRoutine()
    local today = View.PacificDay(os.time())
    local done = self:RoutineDone(today)

    ImGui.BeginChild("##PlatRoutineList", ImVec2(0, 0), ImGuiChildFlags.None, ImGuiWindowFlags.None)
    colored("dim", "Clears at midnight Pacific")
    for idx, step in ipairs(self.guide.Routine) do
        beginCard("##PlatStep" .. idx)
        local _, changed = ImGui.Checkbox(step.name, done[idx] == true)
        if changed then self:ToggleRoutine(idx, today) end
        if not done[idx] then wrapped("dim", step.tip) end
        endCard()
    end

    local unlock, days = self:NextUnlock(today)
    if unlock then
        local when = days == 0 and "today" or string.format("in %d day%s", days, days == 1 and "" or "s")
        local months = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec", }
        wrapped("dim", string.format("%s opens on Fangbreaker %s (%s %d, %d). Recheck prices then, because demand can shift.",
            unlock.name, when, months[unlock.month], unlock.day, unlock.year))
    end
    ImGui.EndChild()
end

function View:RenderTabs()
    if not ImGui.BeginTabBar("##PlatTabs") then return end
    for _, name in ipairs({ "Track", "Farm", "Sell", "Routine", }) do
        if ImGui.BeginTabItem(name) then
            self["Render" .. name](self)
            ImGui.EndTabItem()
        end
    end
    ImGui.EndTabBar()
end

function View:StepOpacity()
    local current, nearest = self.get("opacity"), 1
    for idx, fade in ipairs(View.Fades) do
        if math.abs(fade - current) < math.abs(View.Fades[nearest] - current) then nearest = idx end
    end
    self.set("opacity", View.Fades[nearest % #View.Fades + 1])
end

--- Draws the on-screen window. Returns false when the player closes it.
function View:RenderWindow(id)
    local compact = self.get("compact")
    local flags = bit32.bor(ImGuiWindowFlags.NoFocusOnAppearing, ImGuiWindowFlags.NoTitleBar, ImGuiWindowFlags.NoScrollbar,
        compact and ImGuiWindowFlags.AlwaysAutoResize or 0)

    ImGui.SetNextWindowSize(ImVec2(370, 480), ImGuiCond.FirstUseEver)
    if self.wasCompact and not compact then ImGui.SetNextWindowSize(self.fullSize or ImVec2(370, 480), ImGuiCond.Always) end
    self.wasCompact = compact

    local colorsPushed = 5
    ImGui.PushStyleColor(ImGuiCol.WindowBg, hex(COLORS.window))
    ImGui.PushStyleColor(ImGuiCol.Border, hex(COLORS.line))
    ImGui.PushStyleColor(ImGuiCol.Text, hex(COLORS.text))
    ImGui.PushStyleColor(ImGuiCol.Button, hex(COLORS.line))
    ImGui.PushStyleColor(ImGuiCol.FrameBg, hex(COLORS.line))
    ImGui.PushStyleVar(ImGuiStyleVar.Alpha, self.get("opacity") / 100)

    local stayOpen = true
    local _, show = ImGui.Begin("Plat Overlay##" .. id, true, flags)
    if show then
        if compact then
            colored("plat", string.format("%s pp/hr   %s earned", View.FormatPlat(self.tracker:Rate()), View.FormatPlat(self.tracker:Earned())))
        else
            self.fullSize = ImVec2(ImGui.GetWindowWidth(), ImGui.GetWindowHeight())
            colored("plat", "Plat Overlay")
        end
        ImGui.SameLine()
        if ImGui.SmallButton(compact and "+##PlatSize" or "_##PlatSize") then self.set("compact", not compact) end
        ImGui.SameLine()
        if ImGui.SmallButton("Fade") then self:StepOpacity() end
        ImGui.SameLine()
        if ImGui.SmallButton("x##PlatClose") then stayOpen = false end
        if not compact then self:RenderTabs() end
    end
    ImGui.End()

    ImGui.PopStyleVar(1)
    ImGui.PopStyleColor(colorsPushed)
    return stayOpen
end

return View
