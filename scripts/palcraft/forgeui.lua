local M = { atlas = "images/pc_forge.xml", texture = "images/pc_forge.tex" }
M.colors = { gold = { .73, .58, .35, 1 }, cream = { .14, .15, .14, 1 }, muted = { .39, .35, .29, 1 },
    teal = { .30, .56, .53, 1 }, red = { .71, .30, .26, 1 }, food = { .73, .52, .21, 1 },
    ink = { .11, .10, .09, 1 }, paper = { .92, .87, .75, 1 }, green = { .35, .64, .40, 1 } }
M.atlases = { ui = M.atlas, portrait = "images/ui/pc_portraits.xml", boss = "images/ui/pc_bosses.xml", inventory = "images/inventoryimages/pc_items.xml" }
function M.tex(key) return "pc_" .. key .. ".tex" end
M.assets = {}
local function index(key, atlas) M.assets[key] = { atlas = atlas, texture = M.tex(key) } end
local S = require("palcraft/strings")
for id in pairs(S.Spheres) do
    index("sphere_" .. id, M.atlases.inventory)
    index("sphere_" .. id .. "_full", M.atlases.inventory)
end
for _, id in ipairs(S.GearOrder) do
    M.assets["gear_" .. id] = { atlas = M.atlases.inventory, texture = M.tex("gear_" .. S.GearArt[id]) }
end
for _, id in ipairs(S.SkillOrder) do
    M.assets["skillbook_" .. id] = { atlas = M.atlases.inventory, texture = M.tex("skillbook_" .. S.SkillArt[id]) }
    M.assets["skill_" .. id] = { atlas = M.atlas, texture = M.tex("skill_" .. S.SkillArt[id]) }
end
index("prop_pigking_crate", M.atlases.inventory)
for id in pairs(S.Bosses) do
    for _, suffix in ipairs({ "", "_silhouette", "_cleared" }) do
        M.assets["boss_" .. id .. suffix] = { atlas = M.atlases.boss, texture = M.tex("boss_" .. S.BossArt[id] .. suffix) }
    end
    M.assets["medal_" .. id] = { atlas = M.atlas, texture = M.tex("medal_" .. S.BossArt[id]) }
end
local evolutions = { pigman = "foreman", beefalo = "caravan", hound = "alpha", firehound = "chef", icehound = "warden", bee = "medic" }
for _, id in ipairs(S.SpeciesOrder) do
    if evolutions[id] then
        for _, suffix in ipairs({ "_base", "_" .. evolutions[id], "_shiny" }) do index("pet_" .. id .. suffix, M.atlases.portrait) end
    else index("pet_" .. (id == "frostfirehound" and "frostfire_hound" or id), M.atlases.portrait) end
end
function M.Resolve(key)
    local asset = M.assets[key]
    if asset then return asset.atlas, asset.texture end
    local atlas = key:sub(1, 4) == "pet_" and M.atlases.portrait or key:sub(1, 5) == "boss_" and M.atlases.boss or M.atlas
    return atlas, M.tex(key)
end
function M.Image(parent, key, x, y, w, h)
    local atlas, texture = M.Resolve(key)
    local image = parent:AddChild(require("widgets/image")(atlas, texture))
    image:SetPosition(x or 0, y or 0)
    if w then image:SetSize(w, h or w) end
    image:SetClickable(false)
    return image
end
function M.Label(parent, value, size, x, y, width, height, color)
    local text = parent:AddChild(require("widgets/text")(BODYTEXTFONT, size, tostring(value or "")))
    text:SetPosition(x or 0, y or 0)
    if width then text:SetRegionSize(width, height or size * 1.5) end
    text:SetColour(unpack(color or M.colors.cream))
    text:SetClickable(false)
    if height and height > size * 2 then text:EnableWordWrap(true) end
    return text
end
function M.Available(button, enabled, tip)
    button:SetTooltip(tip)
    if enabled then button:Enable() else button:Disable() end
end
function M.Button(parent, caption, x, y, w, h, action, selected, tip, key)
    local atlas, texture = M.Resolve(key or "banner")
    local button = parent:AddChild(require("widgets/imagebutton")(atlas, texture, texture, texture, texture, texture))
    button:SetPosition(x, y)
    button:ForceImageSize(w, h)
    button.scale_on_focus = false
    button:SetFont(BODYTEXTFONT)
    button:SetTextSize(h < 34 and 16 or 18)
    button:SetText(caption or "")
    button:SetTextColour(unpack(selected and M.colors.teal or M.colors.cream))
    button:SetTextFocusColour(unpack(M.colors.red))
    button:SetImageNormalColour(1, 1, 1, 1)
    button:SetImageFocusColour(.94, .91, .83, 1)
    if action then button:SetOnClick(action) end
    M.Available(button, action ~= nil, tip)
    return button
end
function M.Bar(parent, x, y, width, value, maximum, color)
    local function strip(w, h, offset, tint)
        local image = parent:AddChild(require("widgets/image")("images/global.xml", "square.tex"))
        image:SetSize(math.max(.01, w), h)
        image:SetPosition(x + offset, y)
        image:SetTint(unpack(tint))
        image:SetClickable(false)
        return image
    end
    strip(width, 8, 0, M.colors.ink)
    local ratio = math.max(0, math.min(1, (value or 0) / math.max(1, maximum or 100)))
    return strip(width * ratio, 5, width * (ratio - 1) / 2, color)
end
function M.Frame(parent, x, y, width, height)
    local root = parent:AddChild(require("widgets/widget")("ParchmentFrame"))
    root:SetPosition(x, y)
    local edge = 24
    for row = 1, 3 do
        for col = 1, 3 do
            local w, h = col == 2 and width - 2 * edge or edge, row == 2 and height - 2 * edge or edge
            local px = col == 1 and (-width + edge) / 2 or col == 3 and (width - edge) / 2 or 0
            local py = row == 1 and (height - edge) / 2 or row == 3 and (-height + edge) / 2 or 0
            M.Image(root, "paper_" .. row .. col, px, py, w, h)
        end
    end
    return root
end
return M
