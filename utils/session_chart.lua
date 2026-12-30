-- rgmercs (enhanced fork)
-- Added 2026-12-30. Not part of upstream RGMercs.
-- SPDX-License-Identifier: GPL-3.0-or-later
-- See the LICENSE file in the project root for the full license text.

-- Session Chart: sample history, rate math and plotting for the Session module.
local ImGui            = require('ImGui')
local ImPlot           = require('ImPlot')

local Chart            = {}
Chart.__index          = Chart

Chart.BASE_INTERVAL    = 15
Chart.MAX_SAMPLES      = 960
Chart.MAX_EVENTS       = 200
Chart.MIN_RATE_SECONDS = 120
Chart.MIN_PREVIOUS     = 300

Chart.Layouts          = { "Overlay (% of peak)", "Separate Charts", }
Chart.Views            = { "Per Hour", "Totals", }
Chart.Ranges           = { "Last 15 Minutes", "Last Hour", "Whole Session", }
Chart.RangeSeconds     = { 900, 3600, }

Chart.Metrics          = {
    { key = "xp",    label = "Exp",   unit = "%",  format = "%.1f", color = { 0.200, 0.549, 0.929, }, },
    { key = "aa",    label = "AA",    unit = "",   format = "%.2f", color = { 0.906, 0.400, 0.141, }, },
    { key = "kills", label = "Kills", unit = "",   format = "%.0f", color = { 0.000, 0.659, 0.533, }, },
    { key = "coin",  label = "Coin",  unit = "pp", format = "%.0f", color = { 0.824, 0.557, 0.020, }, },
}

Chart.Overlays         = {
    { key = "combat",   label = "Combat", },
    { key = "death",    label = "Deaths",       color = { 0.863, 0.235, 0.239, }, },
    { key = "zone",     label = "Zone Changes", color = { 0.612, 0.612, 0.612, }, },
    { key = "level",    label = "Level Ups",    color = { 0.596, 0.529, 0.937, }, },
    { key = "average",  label = "Session Average", separateOnly = true, },
    { key = "previous", label = "Previous Session", separateOnly = true, },
}

local COMBAT_COLOR     = { 1.000, 1.000, 1.000, }
local PREVIOUS_COLOR   = { 0.612, 0.612, 0.612, }

local function color(rgb, alpha)
    return ImVec4(rgb[1], rgb[2], rgb[3], alpha or 1.0)
end

function Chart.new(previous)
    return setmetatable({ samples = {}, events = {}, interval = Chart.BASE_INTERVAL, previous = previous, }, Chart)
end

--- Adds a point of running totals when the current interval has passed. Returns true when one was stored.
---@param now number Seconds.
---@param totals table Session totals: xp, aa, kills, coin (copper), combatSeconds.
---@param zone string
function Chart:AddSample(now, totals, zone)
    local count = #self.samples
    if count > 0 and now - self.samples[count].time < self.interval then return false end

    self.start = self.start or now
    table.insert(self.samples, {
        time = now, zone = zone, xp = totals.xp, aa = totals.aa, kills = totals.kills, coin = totals.coin / 1000, combat = totals.combatSeconds,
    })

    -- long sessions keep their full span by halving the detail instead of dropping the oldest points.
    if #self.samples > Chart.MAX_SAMPLES then
        local kept = {}
        for idx = 1, #self.samples, 2 do table.insert(kept, self.samples[idx]) end
        self.samples = kept
        self.interval = self.interval * 2
    end
    return true
end

function Chart:AddEvent(now, kind, text)
    table.insert(self.events, { time = now, kind = kind, text = text, })
    if #self.events > Chart.MAX_EVENTS then table.remove(self.events, 1) end
end

--- Returns this history for use as the next session's comparison line, or nil if it is too short to be useful.
function Chart:AsPrevious()
    local first, last = self.samples[1], self.samples[#self.samples]
    if not first or last.time - first.time < Chart.MIN_PREVIOUS then return self.previous end
    return { samples = self.samples, start = self.start, }
end

--- Builds x (minutes into the session) and y arrays for every metric.
---@param history table { samples, start }
---@param isRate boolean Per hour over the smoothing window, otherwise running totals.
---@param window number Smoothing window in seconds.
function Chart.BuildSeries(history, isRate, window)
    local series = { x = {}, zone = {}, }
    for _, metric in ipairs(Chart.Metrics) do series[metric.key] = {} end

    local samples, from = history.samples, 1
    for idx, sample in ipairs(samples) do
        while from < idx - 1 and sample.time - samples[from].time > window do from = from + 1 end
        local span = sample.time - samples[from].time

        if not isRate or span >= Chart.MIN_RATE_SECONDS then
            table.insert(series.x, (sample.time - history.start) / 60)
            table.insert(series.zone, sample.zone)
            for _, metric in ipairs(Chart.Metrics) do
                local value = isRate and (sample[metric.key] - samples[from][metric.key]) * 3600 / span or sample[metric.key]
                table.insert(series[metric.key], value)
            end
        end
    end
    return series
end

--- Finds the stretches spent mostly in combat as { from, to } in minutes.
function Chart:CombatBands()
    local bands = {}
    for idx = 2, #self.samples do
        local prev, cur = self.samples[idx - 1], self.samples[idx]
        if (cur.combat - prev.combat) * 2 > cur.time - prev.time then
            local from, to = (prev.time - self.start) / 60, (cur.time - self.start) / 60
            local last = bands[#bands]
            if last and last[2] == from then last[2] = to else table.insert(bands, { from, to, }) end
        end
    end
    return bands
end

--- Lowest and highest value inside an x range, always including zero.
function Chart.Extent(x, y, minX, maxX)
    local low, high = 0, 0
    for idx, value in ipairs(y) do
        if x[idx] >= minX and x[idx] <= maxX then
            low, high = math.min(low, value), math.max(high, value)
        end
    end
    return low, high
end

local function scaled(values, factor)
    local result = {}
    for idx, value in ipairs(values) do result[idx] = value * factor end
    return result
end

--- Prepares everything the render pass needs. Built on the main loop and swapped in whole, so drawing never sees a half built view.
---@param opts table { isRate, window, rangeSeconds, show }
function Chart:BuildView(opts, now)
    if #self.samples == 0 then
        self.view = nil
        return
    end

    local maxX = math.max(1, (now - self.start) / 60)
    local minX = opts.rangeSeconds and math.max(0, maxX - opts.rangeSeconds / 60) or 0
    local view = {
        minX = minX, maxX = maxX, isRate = opts.isRate, series = Chart.BuildSeries(self, opts.isRate, opts.window),
        metrics = {}, events = {}, eventText = {}, bands = {},
    }

    local previous = opts.show.previous and self.previous and Chart.BuildSeries(self.previous, opts.isRate, opts.window) or nil
    local first, last = self.samples[1], self.samples[#self.samples]
    local seconds = last.time - first.time

    for _, metric in ipairs(Chart.Metrics) do
        if opts.show[metric.key] then
            local y = view.series[metric.key]
            local low, high = Chart.Extent(view.series.x, y, minX, maxX)
            local peak = math.max(high, -low)
            local entry = {
                def = metric, y = y, peak = peak, latest = y[#y],
                relative = scaled(y, peak > 0 and 100 / peak or 0), relativeLow = peak > 0 and low * 100 / peak or 0,
            }
            if previous and #previous.x > 1 then
                entry.previousX, entry.previousY = previous.x, previous[metric.key]
                local prevLow, prevHigh = Chart.Extent(previous.x, entry.previousY, minX, maxX)
                low, high = math.min(low, prevLow), math.max(high, prevHigh)
            end
            if opts.show.average and opts.isRate and seconds >= Chart.MIN_RATE_SECONDS then
                entry.average = (last[metric.key] - first[metric.key]) * 3600 / seconds
                low, high = math.min(low, entry.average), math.max(high, entry.average)
            end
            entry.low, entry.high = low * 1.1, high > 0 and high * 1.1 or (low < 0 and 0 or 1)
            table.insert(view.metrics, entry)
        end
    end

    for _, event in ipairs(self.events) do
        local x = (event.time - self.start) / 60
        if opts.show[event.kind] and x >= minX then
            view.events[event.kind] = view.events[event.kind] or {}
            table.insert(view.events[event.kind], x)
            table.insert(view.eventText, { x = x, text = event.text, })
        end
    end

    if opts.show.combat then
        for _, band in ipairs(self:CombatBands()) do
            if band[2] > minX then table.insert(view.bands, { math.max(band[1], minX), band[2], }) end
        end
    end
    self.view = view
end

function Chart.FormatValue(metric, value, isRate)
    if not value then return "n/a" end
    return string.format(metric.format, value) .. metric.unit .. (isRate and "/hr" or "")
end

function Chart.FormatMinutes(minutes)
    minutes = math.max(0, math.floor(minutes))
    return string.format("%d:%02d", math.floor(minutes / 60), minutes % 60)
end

--- Index of the sample closest to an x position.
function Chart.Nearest(x, target)
    local best, bestGap = nil, math.huge
    for idx, value in ipairs(x) do
        local gap = math.abs(value - target)
        if gap >= bestGap then break end
        best, bestGap = idx, gap
    end
    return best
end

--- Lines of hover text for an x position.
function Chart.HoverLines(view, x)
    local idx = Chart.Nearest(view.series.x, x)
    if not idx then return {} end

    local at = view.series.x[idx]
    local lines = { string.format("%s into session - %s", Chart.FormatMinutes(at), view.series.zone[idx] or "Unknown"), }
    for _, entry in ipairs(view.metrics) do
        table.insert(lines, string.format("%s: %s", entry.def.label, Chart.FormatValue(entry.def, entry.y[idx], view.isRate)))
    end
    local reach = (view.maxX - view.minX) / 60
    for _, event in ipairs(view.eventText) do
        if math.abs(event.x - x) <= reach then table.insert(lines, event.text) end
    end
    return lines
end

function Chart.PlotBackdrop(view, low, high, compact)
    local itemFlags = compact and ImPlotItemFlags.NoLegend or ImPlotItemFlags.None
    if #view.bands > 0 then
        local x, bottom, top = {}, {}, {}
        for _, band in ipairs(view.bands) do
            for _, edge in ipairs({ { band[1], low, }, { band[1], high, }, { band[2], high, }, { band[2], low, }, }) do
                table.insert(x, edge[1])
                table.insert(bottom, low)
                table.insert(top, edge[2])
            end
        end
        ImPlot.SetNextFillStyle(color(COMBAT_COLOR), 0.10)
        ImPlot.PlotShaded("Combat", x, bottom, top, #x, itemFlags)
    end

    for _, overlay in ipairs(Chart.Overlays) do
        local marks = view.events[overlay.key]
        if marks and overlay.color then
            ImPlot.SetNextLineStyle(color(overlay.color, 0.9), 1.0)
            ImPlot.PlotInfLines(overlay.label, marks, #marks, itemFlags)
        end
    end
end

--- Keeps the legend above the plot so it never covers the lines.
function Chart.SetupLegend()
    ImPlot.SetupLegend(ImPlotLocation.North, bit32.bor(ImPlotLegendFlags.Outside, ImPlotLegendFlags.Horizontal))
end

function Chart.PlotHover(view)
    if not ImPlot.IsPlotHovered() then return end
    local mouse = ImPlot.GetPlotMousePos()
    ImPlot.SetNextLineStyle(ImVec4(1, 1, 1, 0.35), 1.0)
    ImPlot.PlotInfLines("##Crosshair", { mouse.x, }, 1)

    local lines = Chart.HoverLines(view, mouse.x)
    if #lines == 0 then return end
    ImGui.BeginTooltip()
    for _, line in ipairs(lines) do ImGui.Text(line) end
    ImGui.EndTooltip()
end

--- Draws every metric on one chart, each as a percent of its own peak so different units can share an axis.
function Chart.RenderCombined(view, id, height, plotFlags, compact)
    if not ImPlot.BeginPlot("##SessionCombined" .. id, ImVec2(-1, height), plotFlags) then return end

    local low = 0
    for _, entry in ipairs(view.metrics) do low = math.min(low, entry.relativeLow) end
    low = low < 0 and low * 1.1 or 0

    ImPlot.SetupAxes("Minutes", "% of peak")
    ImPlot.SetupAxisLimits(ImAxis.X1, view.minX, view.maxX, ImGuiCond.Always)
    ImPlot.SetupAxisLimits(ImAxis.Y1, low, 110, ImGuiCond.Always)
    Chart.SetupLegend()
    Chart.PlotBackdrop(view, low, 110, compact)

    for _, entry in ipairs(view.metrics) do
        ImPlot.SetNextLineStyle(color(entry.def.color), 2.0)
        ImPlot.PlotLine(string.format("%s %s###%s", entry.def.label, Chart.FormatValue(entry.def, entry.latest, view.isRate), entry.def.key),
            view.series.x, entry.relative, #view.series.x)
    end
    Chart.PlotHover(view)
    ImPlot.EndPlot()
end

--- Draws one chart per metric in real units, with the average and previous session for comparison.
function Chart.RenderSeparate(view, id, height, plotFlags)
    for _, entry in ipairs(view.metrics) do
        ImGui.Text(string.format("%s: %s", entry.def.label, Chart.FormatValue(entry.def, entry.latest, view.isRate)))
        if ImPlot.BeginPlot(string.format("##Session%s%s", entry.def.key, id), ImVec2(-1, height), plotFlags) then
            ImPlot.SetupAxes("Minutes", entry.def.label .. (entry.def.unit ~= "" and " " .. entry.def.unit or "") .. (view.isRate and "/hr" or ""))
            ImPlot.SetupAxisLimits(ImAxis.X1, view.minX, view.maxX, ImGuiCond.Always)
            ImPlot.SetupAxisLimits(ImAxis.Y1, entry.low, entry.high, ImGuiCond.Always)
            Chart.SetupLegend()
            Chart.PlotBackdrop(view, entry.low, entry.high)

            if entry.previousX then
                ImPlot.SetNextLineStyle(color(PREVIOUS_COLOR, 0.8), 1.5)
                ImPlot.PlotLine("Previous Session", entry.previousX, entry.previousY, #entry.previousX)
            end
            if entry.average then
                ImPlot.SetNextLineStyle(color(entry.def.color, 0.5), 1.0)
                ImPlot.PlotInfLines("Session Average", { entry.average, }, 1, ImPlotInfLinesFlags.Horizontal)
            end
            ImPlot.SetNextLineStyle(color(entry.def.color), 2.0)
            ImPlot.PlotLine(entry.def.label, view.series.x, entry.y, #view.series.x)
            Chart.PlotHover(view)
            ImPlot.EndPlot()
        end
    end
end

---@param opts table { id, layout, height, transparent, compact }
function Chart:Render(opts)
    local view = self.view
    if not view or #view.series.x < 2 then
        ImGui.Text("Collecting data. The chart appears after about two minutes.")
        return
    end
    if #view.metrics == 0 then
        ImGui.Text("Choose at least one line to chart.")
        return
    end

    local flags = bit32.bor(ImPlotFlags.NoMouseText, ImPlotFlags.NoMenus, ImPlotFlags.NoBoxSelect)
    if opts.transparent then
        ImPlot.PushStyleColor(ImPlotCol.FrameBg, ImVec4(0, 0, 0, 0))
        ImPlot.PushStyleColor(ImPlotCol.PlotBg, ImVec4(0, 0, 0, 0))
    end
    if opts.layout == 2 then
        Chart.RenderSeparate(view, opts.id, opts.height, flags)
    else
        Chart.RenderCombined(view, opts.id, opts.height, flags, opts.compact)
    end
    if opts.transparent then ImPlot.PopStyleColor(2) end
end

return Chart
