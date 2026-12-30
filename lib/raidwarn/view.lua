-- Raid warnings interface: the big text, the timer bars and the settings lists.
-- Shared by the RGMercs Warnings module and the standalone raidwarnings script.
-- SPDX-License-Identifier: GPL-3.0-or-later

local ImGui  = require('ImGui')

local View   = {}
View.__index = View

local COLORS = {
    critical = { 1.00, 0.42, 0.38, },
    warning  = { 1.00, 0.78, 0.30, },
    info     = { 0.62, 0.82, 1.00, },
}
local BARS   = {
    critical = { 0.72, 0.18, 0.18, },
    warning  = { 0.62, 0.42, 0.06, },
    info     = { 0.14, 0.36, 0.64, },
}
local SIZES  = { critical = 2.4, warning = 2.0, info = 1.6, }

local function rgba(rgb, alpha)
    return ImVec4(rgb[1], rgb[2], rgb[3], alpha)
end

---@param opts table { engine, get = function(key) }
function View.new(opts)
    return setmetatable({ engine = opts.engine, get = opts.get, }, View)
end

--- Opacity of a message: solid, then fading over its last moments.
function View.MessageAlpha(message, now, fade)
    local left = message.finish - now
    if left <= 0 then return 0 end
    return math.min(1, left / fade)
end

local function beginWindow(name, position, size, moving)
    ImGui.SetNextWindowPos(position, ImGuiCond.FirstUseEver)
    ImGui.SetNextWindowSize(size, ImGuiCond.FirstUseEver)

    local flags = bit32.bor(ImGuiWindowFlags.NoTitleBar, ImGuiWindowFlags.NoScrollbar, ImGuiWindowFlags.NoFocusOnAppearing, ImGuiWindowFlags.NoNav)
    if not moving then flags = bit32.bor(flags, ImGuiWindowFlags.NoInputs, ImGuiWindowFlags.NoBackground) end
    local _, show = ImGui.Begin(name, true, flags)
    return show
end

--- Draws centered text with a dark outline so it stays readable over any scenery.
local function outlinedText(text, rgb, alpha, scale, y)
    local size = ImGui.GetFontSize() * scale
    local width = ImGui.GetWindowWidth()
    ImGui.PushFont(ImGui.GetFont(), size)
    local measured = ImGui.CalcTextSizeVec(text)
    if measured.x > width - 12 then
        -- long warnings shrink to fit instead of being cut off.
        ImGui.PopFont()
        ImGui.PushFont(ImGui.GetFont(), size * (width - 12) / measured.x)
        measured = ImGui.CalcTextSizeVec(text)
    end

    local x = (width - measured.x) / 2
    for _, offset in ipairs({ { -2, 0, }, { 2, 0, }, { 0, -2, }, { 0, 2, }, }) do
        ImGui.SetCursorPos(ImVec2(x + offset[1], y + offset[2]))
        ImGui.TextColored(ImVec4(0, 0, 0, alpha * 0.85), text)
    end
    ImGui.SetCursorPos(ImVec2(x, y))
    ImGui.TextColored(rgba(rgb, alpha), text)
    ImGui.PopFont()
    return y + measured.y + 6
end

function View:RenderMessages(id, now, moving)
    local messages = self.engine.messages
    if #messages == 0 and not moving then return end

    local display = ImGui.GetIO().DisplaySize
    if beginWindow("Raid Warnings##" .. id, ImVec2(display.x * 0.5 - 400, display.y * 0.16), ImVec2(800, 190), moving) then
        local y = 8
        for _, message in ipairs(messages) do
            local alpha = View.MessageAlpha(message, now, self.engine.FADE)
            if alpha > 0 then y = outlinedText(message.text, COLORS[message.level], alpha, SIZES[message.level] * self.get("scale") / 100, y) end
        end
        if #messages == 0 then outlinedText("Warnings appear here. Drag to move.", COLORS.info, 1, 1.4, 8) end
    end
    ImGui.End()
end

function View:RenderBars(id, now, moving)
    local bars = self.engine.bars
    if #bars == 0 and not moving then return end

    local display = ImGui.GetIO().DisplaySize
    if beginWindow("Raid Timers##" .. id, ImVec2(display.x * 0.5 + 260, display.y * 0.42), ImVec2(270, 230), moving) then
        local height = ImGui.GetFontSize() + 8
        for _, bar in ipairs(bars) do
            local left = bar.finish - now
            if left > 0 then
                local top = ImGui.GetCursorPosY()
                local label = string.format(left < 10 and "%.1f" or "%.0f", left)
                ImGui.PushStyleColor(ImGuiCol.PlotHistogram, rgba(BARS[bar.level], 0.95))
                ImGui.PushStyleColor(ImGuiCol.FrameBg, ImVec4(0.05, 0.06, 0.08, 0.75))
                ImGui.ProgressBar(math.min(1, left / (bar.finish - bar.start)), ImVec2(-1, height), "")
                ImGui.PopStyleColor(2)

                local after = ImGui.GetCursorPosY()
                local width = ImGui.GetWindowWidth()
                local timeWidth = ImGui.CalcTextSizeVec(label).x
                local text = bar.text
                while #text > 4 and ImGui.CalcTextSizeVec(text).x > width - timeWidth - 44 do text = text:sub(1, -5) .. "..." end
                ImGui.SetCursorPos(ImVec2(14, top + 4))
                ImGui.TextColored(ImVec4(1, 1, 1, 1), text)
                ImGui.SetCursorPos(ImVec2(width - timeWidth - 16, top + 4))
                ImGui.TextColored(ImVec4(1, 1, 1, 1), label)
                ImGui.SetCursorPos(ImVec2(ImGui.GetStyle().WindowPadding.x, after))
            end
        end
        if #bars == 0 then ImGui.Text("Timers appear here. Drag to move.") end
        -- the last item must be real, because ImGui does not allow a window to end on a moved cursor.
        ImGui.Dummy(ImVec2(0, 0))
    end
    ImGui.End()
end

function View:Render(id, now)
    local moving = self.get("moving")
    self:RenderMessages(id, now, moving)
    self:RenderBars(id, now, moving)
end

return View
