local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local evolved = { pigman = "foreman", beefalo = "caravan", hound = "alpha", firehound = "chef", icehound = "warden", bee = "medic" }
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
    local key
    local stage = data.stage or "stage1"
    local grown = not data.everstone and (stage == "evolved" or stage == "ascended")
    if evolved[id] then
        key = "pet_" .. id .. (data.shiny and grown and "_shiny" or grown and "_" .. evolved[id] or "_base")
    elseif require("palcraft/strings").Species[id] then key = "pet_" .. (id == "frostfirehound" and "frostfire_hound" or id) end
    local atlas, texture = UI.Resolve(key or "paw")
    self.image:SetTexture(atlas, texture)
    local size = data.preview and not evolved[id] and (appearance.Scales[stage] or 1) / 1.15 or 1
    self.image:SetSize(self.width * size, self.height * size)
    local tint = data.shiny and not (grown and evolved[id]) and appearance.Shiny[id]
    if tint then self.image:SetTint(unpack(tint)) else self.image:SetTint(1, 1, 1, 1) end
    if data.shiny then self.star:Show() else self.star:Hide() end
    self.data = data
end
return Portrait
