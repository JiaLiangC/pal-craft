local M = { atlas = "images/pc_forge.xml" }
M.colors = {
    gold = { 1, .8, .44, 1 }, cream = { 1, .94, .79, 1 },
    teal = { .45, .93, .83, 1 }, muted = { .78, .75, .67, 1 },
    red = { 1, .49, .38, 1 }, ink = { .08, .07, .08, 1 },
}

function M.tex(key) return "pc_" .. key .. ".tex" end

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
