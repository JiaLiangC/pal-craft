local M = { atlas = "images/pc_forge.xml", texture = "images/pc_forge.tex" }
local Motion = require("palcraft/ui_motion")
local sound_serial = 0
-- Official references: scrapbookscreen:365, widgetutil:147,
-- animspinner:95, skilltreebuilder:737/912 (paths relative to scripts/).
local ui_sounds = {
    tab = "dontstarve/HUD/scrapbook_pageflip",
    confirm = "dontstarve/HUD/research_unlock",
    deny = "dontstarve/HUD/click_negative",
    unlock = "wilson_rework/ui/unlock_gatedskill",
    evolve = "wilson_rework/ui/skill_mastered",
}
function M.PlayUI(kind)
    if not ui_sounds[kind] then return end
    sound_serial = sound_serial+1
    local ok, audio = pcall(require, "palcraft/audio")
    if ok and type(audio) == "table" and type(audio.PlayUI) == "function" then
        local played, result = pcall(audio.PlayUI, kind)
        if played and result ~= false then return end
    end
    local sound = TheFrontEnd and TheFrontEnd.GetSound and TheFrontEnd:GetSound()
    if sound then sound:PlaySound(ui_sounds[kind]) end
end
local function rgb(r, g, b) return { r/255, g/255, b/255, 1 } end
local C = {
    ink = rgb(48,43,35), muted = rgb(91,78,62), wood = rgb(37,51,46), paper = rgb(243,231,206),
    paper_deep = rgb(229,210,176), gold = rgb(189,138,54), green = rgb(79,114,84), teal = rgb(63,125,117),
    red = rgb(194,75,64), food = rgb(217,155,60), cream_light = {1, .968, .902, 1},
    blue = rgb(77,126,157), purple = rgb(134,95,151), white = rgb(161,150,127),
}
C.cream = C.ink
M.colors = C
M.fonts = { body = CHATFONT or NEWFONT or UIFONT, heading = HEADERFONT or TITLEFONT or BODYTEXTFONT }
M.atlases = { ui = M.atlas, portrait = "images/ui/pc_portraits.xml", boss = "images/ui/pc_bosses.xml", inventory = "images/inventoryimages/pc_items.xml" }
M.atlases.myth = "images/ui/pc_myth_ui.xml"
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
for _, id in ipairs(S.BookOrder) do
    M.assets["skillbook_" .. id] = { atlas = M.atlases.inventory, texture = M.tex("skillbook_" .. S.SkillArt[id]) }
end
for _, id in ipairs(S.SkillOrder) do
    M.assets["skill_" .. id] = { atlas = M.atlas, texture = M.tex("skill_" .. S.SkillArt[id]) }
end
for id in pairs(S.Bosses) do
    for _, suffix in ipairs({ "", "_silhouette", "_cleared" }) do
        M.assets["boss_" .. id .. suffix] = { atlas = M.atlases.boss, texture = M.tex("boss_" .. S.BossArt[id] .. suffix) }
    end
    M.assets["medal_" .. id] = { atlas = M.atlas, texture = M.tex("medal_" .. S.BossArt[id]) }
end
M.inventoryItems = { "ley_essence", "season_core_spring", "season_core_summer", "season_core_autumn",
    "season_core_winter", "pal_ration", "sphere_bag", "skillbook", "pal_supply_crate", "prop_pigking_crate" }
for _, key in ipairs(M.inventoryItems) do index(key, M.atlases.inventory) end
for _, flower in ipairs(require("palcraft/flowers").Pool) do index("flower_" .. flower.id, M.atlases.inventory) end
local Species, appearance = require("palcraft/species"), require("palcraft/appearance")
local function portrait(def, state)
    local _, key = appearance.Resolve(def, state)
    index(key, M.atlases.portrait)
end
for _, id in ipairs(Species.Ordered) do
    local def = Species.Get(id)
    portrait(def, {})
    portrait(def, { stage = "evolved", shiny = true })
    for _, form in ipairs(def.forms) do portrait(def, { stage = "evolved", form = form.id }) end
end
local crest_alias = { thunder = "bolt", lightning = "bolt", dark = "shadow", rock = "earth", grass = "heal" }
local crest_fallback = { fire = "fire", ice = "ice", bolt = "thunder", shadow = "shadow", lunar = "lunar", heal = "grass", earth = "rock" }
for element, fallback in pairs(crest_fallback) do
    M.assets["crest_" .. element] = { atlas = M.atlases.myth, texture = M.tex("crest_" .. element), fallback = "attribute_" .. fallback }
end
M.assets.scroll_corner = { atlas = M.atlases.myth, texture = M.tex("scroll_corner") }
local function myth_available(texture)
    if not TheSim or not TheSim.AtlasContains then return false end
    local ok, exists = pcall(function()
        local atlas = resolvefilepath_soft and resolvefilepath_soft(M.atlases.myth) or M.atlases.myth
        return atlas and TheSim:AtlasContains(atlas, texture)
    end)
    return ok and exists == true
end
function M.Element(data)
    if type(data) == "table" then
        local def = Species.Get(data.species_id or data.species)
        local faction = data.rift_affinity
        if faction ~= "shadow" and faction ~= "lunar" then faction = data.faction end
        if faction ~= "shadow" and faction ~= "lunar" then faction = def and def.faction end
        data = (faction == "shadow" or faction == "lunar") and faction or data.attribute or data.element or def and def.element
    end
    return crest_alias[data] or data or "earth"
end
function M.Resolve(key)
    local asset = M.assets[key]
    if asset then
        if asset.fallback and not myth_available(asset.texture) then return M.Resolve(asset.fallback) end
        return asset.atlas, asset.texture
    end
    local atlas = key:sub(1, 4) == "pet_" and M.atlases.portrait or key:sub(1, 5) == "boss_" and M.atlases.boss or M.atlas
    return atlas, M.tex(key)
end
function M.Crest(parent, element, x, y, size)
    local image = M.Image(parent, "paw", x, y, size or 28)
    function image:SetElement(value)
        local id = M.Element(value)
        local key = crest_fallback[id] and "crest_" .. id or "paw"
        if self.pc_crest_key ~= key then
            self:SetTexture(M.Resolve(key))
            self:SetSize(size or 28, size or 28)
            self.pc_crest_key = key
        end
    end
    image:SetElement(element)
    return image
end
function M.CornerFlourishes(parent, w, h)
    local root = parent:AddChild(require("widgets/widget")("ScrollCornerFlourishes"))
    root:SetClickable(false)
    if not myth_available(M.tex("scroll_corner")) then return root end
    local size = math.min(64, w * .11, h * .16)
    for _, corner in ipairs({ { -1, 1 }, { 1, 1 }, { -1, -1 }, { 1, -1 } }) do
        local image = M.Image(root, "scroll_corner", corner[1] * (w/2-size/2-12), corner[2] * (h/2-size/2-12), size)
        image:SetScale(-corner[1], corner[2], 1)
        image:SetTint(.72, .65, .52, .8)
    end
    return root
end
function M.Image(parent, key, x, y, w, h)
    local atlas, texture = M.Resolve(key)
    local image = parent:AddChild(require("widgets/image")(atlas, texture))
    image:SetPosition(x or 0, y or 0)
    if w then image:SetSize(w, h or w) end
    image:SetClickable(false)
    return image
end
function M.SetLabel(text, value, width, multiline)
    value = tostring(value or "")
    -- Keep maxwidth at least as large as the fixed region. Bound glyph
    -- count as well, since a fixed region can mask overflow in native Text.
    if width and not (multiline or text.pc_wrap) and text.pc_truncate ~= false then
        local size = text.pc_size
        local available = width - (text.pc_padding or 0)
        local used, count = 0, 0
        for glyph in value:gmatch("[^\128-\191][\128-\191]*") do
            used = used + size * (#glyph > 1 and 1 or .56)
            if used > available then break end
            count = count + 1
        end
        -- The native fixed region is rounded to pixels. Its truncation loop
        -- never shrinks that region, even after the string becomes empty.
        text:SetTruncatedString(value, math.ceil(width), used > available and math.max(1, count-1) or nil, true)
    else text:SetString(value) end
end
function M.Label(parent, value, size, x, y, width, height, color, opts)
    opts = opts or {}
    size = math.max(16, size or 18)
    local text = parent:AddChild(require("widgets/text")(opts.font or (size >= 21 and M.fonts.heading or M.fonts.body), size, ""))
    text.pc_size = size
    text.pc_truncate = opts.truncate ~= false
    text:SetPosition(x or 0, y or 0)
    if width then text:SetRegionSize(width, math.max(height or 0, math.ceil(size * 1.65))) end
    text:SetHAlign(opts.align or ANCHOR_MIDDLE)
    text:SetColour(unpack(color or C.ink))
    text:SetClickable(false)
    local wrap = opts.wrap == true or opts.wrap ~= false and height ~= nil and height >= size * 2
    text.pc_wrap = wrap
    text:EnableWordWrap(wrap)
    M.SetLabel(text, value, width, wrap)
    return text
end
function M.NineSlice(parent, prefix, x, y, w, h, edge)
    local root = parent:AddChild(require("widgets/widget")("NineSlice"))
    root:SetPosition(x, y)
    root.tiles = {}
    function root:Resize(width,height)
        if self.pc_width == width and self.pc_height == height then return end
        self.pc_width,self.pc_height = width,height
        local rim = math.min(edge or 20,(width-1)/2,(height-1)/2)
        -- A one-pixel overlap at each internal seam prevents the paper from
        -- showing through when DST rounds scaled tile positions independently.
        local bleed = edge and 0 or 2
        for row = 1, 3 do
            for col = 1, 3 do
                local id = row*10+col
                local tile = self.tiles[id] or M.Image(self, prefix .. "_" .. id, 0, 0)
                self.tiles[id] = tile
                tile:SetSize(col == 2 and width-2*rim+bleed or rim,row == 2 and height-2*rim+bleed or rim)
                tile:SetPosition((col-2)*(width-rim)/2,(2-row)*(height-rim)/2)
            end
        end
    end
    root:Resize(w,h)
    function root:Skin(name)
        if self.prefix ~= name then
            for id, tile in pairs(self.tiles) do tile:SetTexture(M.Resolve(name .. "_" .. id)) end
            self.prefix = name
            -- DST resets Image dimensions to the native texture size on a swap.
            local width, height = self.pc_width, self.pc_height
            self.pc_width, self.pc_height = nil, nil
            if width and height then self:Resize(width, height) end
        end
    end
    root.prefix = prefix
    return root
end
local skins = { parchment="card", inset="inset", dark="btnd", active="btna", strip="strip", specimen="specimen",
    primary="btnp", secondary="btns", tab="btns", card="card", panel="card", danger="btng",
    banner="btns", button="btns", log_strip="strip", bubble="strip" }
function M.CardSkin(style) return skins[style or "parchment"] or "card" end
function M.Card(parent, x, y, w, h, style)
    return M.NineSlice(parent, M.CardSkin(style), x, y, w, h)
end
local function refresh(button)
    local bright = button.pc_focus and button.pc_enabled
    if button.pc_plank then
        if bright then button.pc_plank:SetTint(1.28,1.21,1,1)
        else button.pc_plank:SetTint(1,1,1,1) end
    end
    for _, tile in pairs(button.pc_skin.tiles) do
        if not button.pc_enabled then tile:SetTint(.88,.87,.83,.94)
        elseif bright then tile:SetTint(1.22,1.10,.84,1)
        elseif button.pc_selected then tile:SetTint(1.10,.96,.74,1)
        else tile:SetTint(1,1,1,1) end
    end
    local color = button.pc_light and (button.pc_enabled and C.cream_light or {.94,.90,.82,1}) or C.ink
    button.pc_label:SetColour(unpack(color))
    Motion.Button(button)
    if button.pc_bookmark then
        if button.pc_selected then button.pc_bookmark:Show() else button.pc_bookmark:Hide() end
        button.pc_label:SetPosition(button.pc_selected and 8 or 0, 1)
    end
end
function M.Available(button, enabled, tip)
    button:SetTooltip(tip)
    button:SetClickable(true)
    button:SetOnClick(button.pc_click)
    button.pc_enabled = enabled
    if not enabled then button.pc_pressed = false end
    if button.pc_skin then refresh(button) end
end
function M.Style(button, caption, selected, style)
    local prefix = skins[style or "secondary"] or "btns"
    if selected and (prefix == "card" or prefix == "btns") then prefix = "btna" end
    button.pc_skin:Skin(prefix)
    button.pc_selected = selected == true
    button.pc_light = prefix == "btnp" or prefix == "btnd" or prefix == "btng"
    if button.pc_plank then
        local use = style == "primary" and button.pc_action ~= nil
        if use then
            button.pc_skin:Hide()
            button.pc_plank:Show()
            button.pc_light = true
        else
            button.pc_plank:Hide()
            button.pc_skin:Show()
        end
    end
    button.pc_caption = caption
    button.pc_sound = style == "tab" and "tab" or "confirm"
    M.SetLabel(button.pc_label, caption, button.pc_width)
    refresh(button)
end
function M.Button(parent, caption, x, y, w, h, action, selected, tip, style)
    local atlas, texture = M.Resolve("hitbox")
    local button = parent:AddChild(require("widgets/imagebutton")(atlas, texture, texture, texture, texture, texture))
    button:SetPosition(x, y)
    button.scale_on_focus = false
    button.move_on_click, button.stopclicksound = false, true
    button.pc_visual = button:AddChild(require("widgets/widget")("ButtonVisual"))
    button.pc_skin = M.Card(button.pc_visual, 0, 0, w, h, style or "secondary")
    if style == "primary" then
        button.pc_plank = M.Image(button.pc_visual, "camp_sign", 0, 0, w, h)
    end
    button.pc_label = M.Label(button.pc_visual, "", 18, 0, 1, nil, nil, nil, { font = M.fonts.body })
    if style == "tab" then
        button.pc_bookmark = M.Image(button.pc_visual, "journal_knot", -w/2+17, 1, 24)
        button.pc_bookmark:SetTint(1, .78, .4, 1)
    end
    function button:Resize(width,height)
        if self.pc_width == width and self.pc_height == height then return end
        self.pc_width,self.pc_height = width,height
        self.pc_label.pc_padding = width < 50 and 6 or 12
        self:ForceImageSize(width,height)
        self.pc_skin:Resize(width,height)
        if self.pc_plank then self.pc_plank:SetSize(width,height) end
        self.pc_label.pc_size = 18
        self.pc_label:SetSize(self.pc_label.pc_size)
        self.pc_label:SetRegionSize(width, math.max(height, math.ceil(18 * 1.65)))
        M.SetLabel(self.pc_label,self.pc_caption,width)
    end
    button:Resize(w,h)
    local gain, lose = button.OnGainFocus, button.OnLoseFocus
    function button:OnGainFocus(...)
        if gain then gain(self, ...) end
        self.pc_focus = true
        refresh(self)
    end
    function button:OnLoseFocus(...)
        if lose then lose(self, ...) end
        self.pc_focus = false
        self.pc_pressed = false
        refresh(self)
    end
    local control = button.OnControl
    function button:OnControl(key, down, ...)
        if key == TheInput:ResolveVirtualControls(self.control) and self.focus and self:IsEnabled()
            and (not self.mouseonly or TheFrontEnd.isprimary) then
            local pressed = down and self.pc_enabled == true
            local released = not down and self.down == true and self.pc_enabled
            self.pc_pressed = pressed
            Motion.Button(self, released)
        end
        return control(self, key, down, ...)
    end
    local hide = button.OnHide
    function button:OnHide(...)
        self.pc_pressed, self.pc_focus = false, false
        Motion.CancelTree(self, true)
        self.pc_motion_scale, self.pc_motion_y = nil, nil
        self.pc_visual:SetScale(1)
        self.pc_visual:SetPosition(0, 0)
        if hide then return hide(self, ...) end
    end
    button.pc_action = action
    button.pc_click = function()
        if not button.pc_enabled or not button.pc_action then M.PlayUI("deny") return false end
        local silent, sound, serial = button.pc_silent_click, button.pc_sound, sound_serial
        local result = button.pc_action()
        if not silent and serial == sound_serial then M.PlayUI(result == false and "deny" or sound) end
        return result
    end
    M.Style(button, caption, selected, style)
    M.Available(button, action ~= nil, tip)
    return button
end
function M.Seal(parent, x, y, size)
    local disc = M.NineSlice(parent, "btnd", x, y, size, size, size/2)
    disc.rim = M.Image(disc, "ui_radial_ring", 0, 0, size+6)
    return disc
end

function M.UnknownForm(parent, x, y, size)
    local seal = M.Card(parent, x, y, size, size, "secondary")
    local inner = size - math.max(4, math.floor(size*.10))
    M.Card(seal, 0, 0, inner, inner, "dark")
    M.Label(seal, "?", math.floor(size*.82), 0, 1, size, size, C.paper_deep, { font=HEADERFONT })
    return seal
end

function M.Medallion(parent, icon, x, y, label, action)
    local node
    if action then
        node = M.Button(parent, "", x, y, 56, 56, action)
        node.pc_skin:Hide()
    else
        node = parent:AddChild(require("widgets/widget")("CommandSeal"))
        node:SetPosition(x,y)
    end
    node.seal = M.Seal(node, 0, 0, 54)
    node.icon = M.Image(node, icon, 0, 0, 34)
    if label then
        M.Card(node, 0, -38, 78, 23, "dark")
        M.Label(node, label, 15, 0, -38, 74, 22, C.cream_light)
    end
    function node:Highlight(active, dt)
        local goal = active and 1.22 or .95
        self.zoom = (self.zoom or .95) + (goal - (self.zoom or .95)) * math.min(1, (dt or .033)*16)
        self:SetScale(self.zoom)
        if active then
            self.seal.rim:SetTint(.91,.776,.467,1)
            self.icon:SetTint(1,1,1,1)
        else
            self.seal.rim:SetTint(.68,.54,.34,.9)
            self.icon:SetTint(.86,.82,.74,1)
        end
    end
    node:Highlight(false)
    return node
end

function M.Rect(parent, x, y, width, height, color)
    local image = parent:AddChild(require("widgets/image")("images/global.xml", "square.tex"))
    image:SetSize(math.max(.01, width), height)
    image:SetPosition(x, y)
    image:SetTint(unpack(color))
    image:SetClickable(false)
    return image
end
function M.Bar(parent, x, y, width, value, maximum, color, height)
    height = height or 8
    local border = rgb(154,133,96)
    for _, side in ipairs({ -1, 1 }) do
        M.Rect(parent, x, y + side*(height+1)/2, width+2, 1, border)
        M.Rect(parent, x + side*(width+1)/2, y, 1, height, border)
    end
    M.Rect(parent, x, y, width, height, { .26, .22, .16, .28 })
    local ratio = math.max(0, math.min(1, (value or 0) / math.max(1, maximum or 100)))
    return M.Rect(parent, x + width*(ratio-1)/2, y, width*ratio, height, color or C.green)
end
function M.Frame(parent, x, y, width, height, header)
    local frame = M.NineSlice(parent, "paper", x, y, width, height, 24)
    if header then M.Card(frame, 0, height/2-43, width-44, 54, "dark") end
    return frame
end
return M
