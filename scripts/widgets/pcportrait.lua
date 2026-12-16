local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Species = require("palcraft/species")
local appearance = require("palcraft/appearance")
local Portrait = Class(Widget, function(self, data, width, height)
    Widget._ctor(self, "WoodcutCompanionPortrait")
    self.width, self.height = width or 128, height or width or 128
    self:SetClickable(false)
    self.image = UI.Image(self, "paw", 0, 0, self.width, self.height)
    self.star = UI.Label(self, "★", 21, self.width * .34, self.height * .34, 29, 30, UI.colors.gold)
    self:SetSpecies(data)
end)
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
    if data.shiny then self.star:Show() else self.star:Hide() end
    self.data = data
end
return Portrait
