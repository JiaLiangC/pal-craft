local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Species = require("palcraft/species")
local appearance = require("palcraft/appearance")
local outfit = require("palcraft/companion_outfit")
local hasAnim, UIAnim = pcall(require, "widgets/uianim")
local Portrait = Class(Widget, function(self, data, width, height)
    Widget._ctor(self, "WoodcutCompanionPortrait")
    self.width, self.height = width or 128, height or width or 128
    self:SetClickable(false)
    self.image = UI.Image(self, "paw", 0, 0, self.width, self.height)
    self.star = UI.Label(self, "★", 21, self.width * .34, self.height * .34, 29, 30, UI.colors.gold)
    self:SetSpecies(data)
end)

-- The archived portrait artwork predates the hounds' eye correction. Share
-- the world's visible outfit, paused on one native frame, without an update loop.
local function showHound(self, id, data)
    local tint, skin = appearance.HoundStyle(id, data)
    local shiny = data.shiny == true
    if self.hound and self.houndSkin == skin and self.houndShiny == shiny then return true end
    if not self.hound then
        self.hound = self:AddChild(UIAnim())
        self.hound:SetClickable(false)
        self.hound:SetFacing(FACING_RIGHT)
        self.star:MoveToFront()
    end
    local anim = self.hound:GetAnimState()
    if self.houndSkin ~= skin then
        outfit.Clear(anim, self.houndOutfit)
        self.houndOutfit = nil
        anim:SetBuild(appearance.Hound.builds[id])
        anim:SetBankAndPlayAnimation(appearance.Hound.bank, "idle", true)
        anim:SetFrame(0)
        anim:SetDeltaTimeMultiplier(0)
    end
    self.houndOutfit = outfit.Apply(anim, id, skin, shiny, self.houndOutfit, false, tint, true)
    local x1, y1, x2, y2 = anim:GetVisualBB()
    if not y2 or x2 <= x1 or y2 <= y1 then return false end
    local scale = .95 * math.min(self.width / (x2-x1), self.height / (y2-y1))
    self.hound:SetScale(scale)
    -- AnimState reports Y down, but widget coordinates grow upwards.
    self.hound:SetPosition(-(x1+x2)*scale*.5, (y1+y2)*scale*.5)
    self.houndSkin, self.houndShiny = skin, shiny
    return true
end

function Portrait:SetSpecies(data)
    data = data or {}
    local id = data.species_id or data.species or data.id
    local def = Species.Get(id)
    local key, tint = "paw", { 1, 1, 1, 1 }
    if def then
        local _, portrait, body = appearance.Resolve(def, data)
        key, tint = portrait, body
    end
    self.image:SetTexture(UI.Resolve(key))
    self.image:SetSize(self.width, self.height)
    self.image:SetTint(unpack(tint))
    local shown = false
    if hasAnim and def and appearance.IsHound(id) then
        local ok, ready = pcall(showHound, self, id, data)
        shown = ok and ready
    end
    if shown then
        self.image:Hide()
    else
        if self.hound then
            self.hound:Kill()
            self.hound, self.houndSkin, self.houndShiny, self.houndOutfit = nil, nil, nil, nil
        end
        self.image:Show()
    end
    if data.shiny then self.star:Show() else self.star:Hide() end
    self.data = data
end
return Portrait
