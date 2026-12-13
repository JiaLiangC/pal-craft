local M = { atlas = "images/pc_forge.xml" }
M.colors = {
    gold = { 1, .8, .44, 1 }, cream = { 1, .94, .79, 1 },
    teal = { .45, .93, .83, 1 }, muted = { .78, .75, .67, 1 },
    red = { 1, .49, .38, 1 }, ink = { .08, .07, .08, 1 },
}

function M.tex(key) return "pc_" .. key .. ".tex" end

-- Gameplay hover text is hidden when a modal screen is open.
local function showReason(button)
    if not button.focus or not button.pc_reason then
        if button.pc_hint then button.pc_hint:Hide() end
        return
    end
    local hint = button.pc_hint
    if not hint then
        hint = button:AddChild(require("widgets/widget")("OrderHint"))
        hint:SetClickable(false)
        hint.background = M.Image(hint, "panel", 0, 0, 410, 100)
        hint.message = M.Label(hint, "", 18, 0, 0, 370, 80, M.colors.gold)
        hint.message:EnableWordWrap(true)
        button.pc_hint = hint
    end
    if hint.value ~= button.pc_reason then
        hint.value = button.pc_reason
        local _, lines = hint.value:gsub("\n", "")
        hint.h = 96 + 23 * lines
        hint.background:SetSize(410, hint.h)
        hint.message:SetRegionSize(370, hint.h - 20)
        hint.message:SetString(hint.value)
    end
    local pos = button:GetWorldPosition()
    local width, height = TheSim:GetScreenSize()
    local scale = math.max(.01, math.min(width / 1280, height / 720))
    local dx = math.max(212 - pos.x / scale, math.min(0, (width - pos.x) / scale - 212))
    hint:SetPosition(dx, (pos.y > height / 2 and -1 or 1) * (hint.h / 2 + 30))
    hint:Show()
    hint:MoveToFront()
end

-- DST's selected state keeps mouse focus for tips, but ignores clicks.
function M.Available(button, enabled, tip)
    if button.SetTooltip then button:SetTooltip(tip) end
    if button.SetOnGainFocus and button.SetOnLoseFocus then
        button.pc_reason = not enabled and tip or nil
        if not button.pc_bound then
            button.pc_bound = true
            local gain, lose = button.ongainfocusfn, button.onlosefocusfn
            button:SetOnGainFocus(function()
                if gain then gain() end
                showReason(button)
            end)
            button:SetOnLoseFocus(function()
                if lose then lose() end
                if button.pc_hint then button.pc_hint:Hide() end
            end)
        end
        showReason(button)
    end
    if button.Select and button.Unselect and button.IsSelected then
        if button.enabled == false then button:Enable() end
        if enabled then
            if button:IsSelected() then button:Unselect() end
        elseif not button:IsSelected() then
            if button.SetImageSelectedColour then button:SetImageSelectedColour(.48, .50, .55, .8) end
            button:Select()
        end
    elseif enabled then
        if button.Enable then button:Enable() end
    elseif button.Disable then button:Disable() end
end

function M.Image(parent, key, x, y, w, h)
    local Image = require("widgets/image")
    local image = parent:AddChild(Image(M.atlas, M.tex(key)))
    image:SetPosition(x, y)
    if w ~= nil then image:SetSize(w, h or w) end
    image:SetClickable(false)
    return image
end

function M.Label(parent, str, size, x, y, width, height, color)
    local Text = require("widgets/text")
    local label = parent:AddChild(Text(BODYTEXTFONT, size, str or ""))
    label:SetPosition(x, y)
    if width ~= nil then label:SetRegionSize(width, height or size * 1.4) end
    label:SetColour(unpack(color or M.colors.cream))
    label:SetClickable(false)
    return label
end

return M
