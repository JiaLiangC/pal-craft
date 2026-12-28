local S = require("support")
return function()
    CreateEntity = function()
        local inst = S.entity("prefab")
        inst.Transform.SetTwoFaced = function() inst.facings = 2 end
        inst.entity.AddFollower = function()
            inst.Follower = { FollowSymbol = function(_, guid, symbol, x, y)
                inst.follow = { guid = guid, symbol = symbol, x = x, y = y }
            end }
        end
        return inst
    end
    HEADERFONT, BODYTEXTFONT, UIFONT = "header", "body", "ui"
    local Widget = Class(function(self, name)
        self.name, self.children, self.inst, self.enabled = name, {}, S.entity("widget"), true
    end)
    function Widget:AddChild(child) child.parent = self self.children[child] = true return child end
    function Widget:KillAllChildren() self.children = {} end
    function Widget:Kill() self.inst.valid = false end
    function Widget:SetPosition(x, y, z) self.position = Vector3(x, y, z) end
    function Widget:GetPosition() return self.position or Vector3(0, 0, 0) end
    function Widget:SetText(value)
        self.text = value
        local parent = self.parent
        while parent do if parent.pc_label == self then parent.text = value break end parent = parent.parent end
    end
    Widget.SetString = Widget.SetText
    function Widget:GetString() return self.text or "" end
    function Widget:SetHAlign(align) self.align = align end
    function Widget:SetRegionSize(width, height) self.region = { width, height } end
    function Widget:SetTruncatedString(value, maxwidth)
        assert(not self.region or not maxwidth or math.ceil(self.region[1]) <= maxwidth,
            "Native SetTruncatedString loops forever when a fixed region exceeds maxwidth")
        self.text = value
        local parent = self.parent
        while parent do if parent.pc_label == self then parent.text = value break end parent = parent.parent end
    end
    function Widget:SetOnClick(fn) self.onclick = fn end
    function Widget:SetOnGainFocus(fn) self.ongainfocus = fn end
    function Widget:SetOnLoseFocus(fn) self.onlosefocus = fn end
    function Widget:Enable() self.enabled = true end
    function Widget:Disable() self.enabled = false end
    function Widget:Show() self.shown = true end
    function Widget:Hide() self.shown = false if self.OnHide then self:OnHide() end end
    function Widget:IsVisible() return self.shown ~= false and (not self.parent or self.parent:IsVisible()) end
    function Widget:SetScale(x, y, z) self.scale = type(x) == "table" and x or Vector3(x, y or x, z or x) end
    function Widget:GetScale() return self.scale or Vector3(1, 1, 1) end
    function Widget:SetFadeAlpha(alpha) self.fade_alpha = alpha end
    function Widget:StartUpdating() self.updating = true end
    function Widget:StopUpdating() self.updating = false end
    function Widget:SetFocus() TheFrontEnd.focus = self end
    function Widget:SetTooltip(text) self.tooltip = text end
    function Widget:OnControl() return false end
    function Widget:OnUpdate() end
    function Widget:OnDestroy() end
    local atlases = {}
    function Widget:SetTexture(atlas, texture)
        if atlas:find("pc_", 1, true) then
            if not atlases[atlas] then local file = assert(io.open(atlas)) atlases[atlas] = file:read("*a") file:close() end
            assert(atlases[atlas]:find('name="' .. texture .. '"', 1, true), "Missing UI texture " .. atlas .. ": " .. texture)
        end
        self.atlas, self.texture = atlas, texture
    end
    for _, name in ipairs({ "SetHAnchor", "SetVAnchor", "SetScaleMode", "SetClickable", "SetColour",
        "EnableWordWrap", "ForceImageSize", "SetFont", "SetTextSize", "SetTextColour", "SetTextFocusColour", "SetImageNormalColour", "SetImageFocusColour",
        "SetIdleTextColour", "SetEditTextColour", "SetTextLengthLimit", "SetEditing", "SetFn", "MoveToBack", "MoveToFront" }) do Widget[name] = function() end end
    function Widget:SetSize(w, h) self.width, self.height = w, h end
    function Widget:SetClickable(value) self.clickable = value end
    function Widget:SetTint(...) self.tint = { ... } end
    local Image = Class(Widget, function(self, atlas, texture) Widget._ctor(self, "image") self:SetTexture(atlas, texture) end)
    local Text = Class(Widget, function(self, font, size, text) Widget._ctor(self, "text") self.font, self.size, self.text = font, size, text end)
    package.loaded["widgets/widget"], package.loaded["widgets/screen"] = Widget, Widget
    package.loaded["widgets/image"], package.loaded["widgets/imagebutton"] = Image, Image
    package.loaded["widgets/text"], package.loaded["widgets/textedit"] = Text, Text
    local card = require("palcraft/forgeui").NineSlice(Widget("parent"), "btns", 0, 0, 152, 32, 12)
    for _, skin in ipairs({ "btna", "btns" }) do
        for _, tile in pairs(card.tiles) do
            tile:SetSize(31, 31)
            tile:SetPosition(0, 0)
        end
        card:Skin(skin)
        for id, tile in pairs(card.tiles) do
            local col, row = id % 10, math.floor(id / 10)
            assert(tile.texture == "pc_" .. skin .. "_" .. id .. ".tex")
            assert(tile.width == (col == 2 and 128 or 12) and tile.height == (row == 2 and 8 or 12))
            assert(tile.position.x == (col - 2) * 70 and tile.position.y == (2 - row) * 10)
        end
    end
    TheFrontEnd = { GetFocusWidget = function(self) return self.focus end, GetActiveScreen = function(self) return self.active or ThePlayer.HUD end,
        PushScreen = function(self, screen) self.active = screen end, PopScreen = function(self) self.active = nil end }
    TheInput = { position = Vector3(640, 360, 0), GetScreenPosition = function(self) return self.position end,
        GetWorldPosition = function() return Vector3(0, 0, 0) end, GetWorldEntityUnderMouse = function(self) return self.target end }
    for _, name in ipairs({ "AddKeyDownHandler", "AddKeyUpHandler", "AddMouseButtonHandler" }) do
        TheInput[name] = function(_, key, fn) return { key = key, fn = fn, Remove = function(self) self.removed = true end } end
    end
    TheSim.GetScreenSize = function() return 1280, 720 end
    TheSim.GetScreenPos = function() return 640, 360 end
    ANCHOR_MIDDLE, ANCHOR_LEFT, ANCHOR_RIGHT, ANCHOR_TOP, ANCHOR_BOTTOM = 0, 1, 2, 3, 4
    SCALEMODE_PROPORTIONAL, KEY_ESCAPE, MOUSEBUTTON_LEFT = 1, 27, 1
    ThePlayer = S.player() ThePlayer.HUD = Widget("hud") ThePlayer.HUD.controls = Widget("controls")
    ThePlayer.replica.inventory = ThePlayer.components.inventory
    return Widget
end
