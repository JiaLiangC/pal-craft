local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Species = require("palcraft/species")
local appearance = require("palcraft/appearance")
local catalog = require("palcraft/motion_catalog")
local has_uianim, UIAnim = pcall(require, "widgets/uianim")
local native_height = { pigman = 280, hound = 281.5, firehound = 288.25, icehound = 277.125, beefalo = 516.125 }

local LivePet = Class(Widget, function(self, data, width, height)
    Widget._ctor(self, "LiveCompanionPreview")
    self.width, self.height = width or 185, height or 159
    self:SetClickable(false)
    UI.Card(self, 0, 0, self.width, self.height, "specimen")
    UI.CornerFlourishes(self, self.width, self.height)
    self.baseline = -self.height/2 + 66
    self.preview_height = self.height/2 - 14 - self.baseline
    self.demo_y = -self.height/2 + 6 + 27/2
    UI.Image(self, "journal_pedestal", 0, self.baseline-4, self.width-22, 32)
    self.fallback_size = math.min(self.width-52, self.preview_height)
    self.fallback = UI.Image(self, "paw", 0, self.baseline+self.preview_height/2, self.fallback_size)
    self.crest = UI.Crest(self, data, self.width/2-23, self.height/2-23, 28)
    self:SetSpecies(data)
end)

function LivePet:SetSpecies(data)
    self.data = data or {}
    local def = Species.Get(self.data.species_id or self.data.species)
    self.crest:SetElement(self.data)
    self.bank, self.build, self.anim = nil, nil, nil
    if self.live then self.live:Kill() self.live = nil end
    self.fallback:Show()
    local build, key, tint
    if def then build, key, tint = appearance.Resolve(def, self.data) end
    self.fallback:SetTexture(UI.Resolve(key or "paw"))
    self.fallback:SetSize(self.fallback_size, self.fallback_size)
    self.fallback:SetTint(unpack(tint or { 1, 1, 1, 1 }))
    if not has_uianim or not build or build == "" then return end
    local ok = pcall(function()
        self.live = self:AddChild(UIAnim())
        self.live:SetClickable(false)
        local anim = self.live:GetAnimState()
        anim:SetBank(build)
        anim:SetBuild(build)
        anim:PlayAnimation("idle", true)
        if anim.GetCurrentAnimationLength and anim:GetCurrentAnimationLength() <= 0 then error("Missing preview bank") end
        anim:SetMultColour(unpack(tint))
        if anim.SetLightOverride then anim:SetLightOverride(1) end
        if self.live.inst.Transform then
            self.live.inst.Transform:SetTwoFaced()
            self.live.inst.Transform:SetRotation(0)
        end
        -- Leave overhead and lateral room for the authored signature's windup.
        local body = native_height[def.id] or (def.mark_height or 2.8) * 100
        local scale = math.min((self.width-42)/(body*1.35), self.preview_height/(body*1.2))
        self.live:SetScale(scale)
        self.live:SetPosition(0, self.baseline)
        self.bank, self.build, self.anim = build, build, anim
    end)
    if ok and self.anim then
        self.fallback:Hide()
        self.crest:MoveToFront()
    elseif self.live then
        self.live:Kill()
        self.live = nil
    end
end

function LivePet:CanPreview()
    return self.anim ~= nil
end

function LivePet:PreviewSignature()
    if not self.anim then return false end
    local def = Species.Get(self.data.species_id or self.data.species)
    local motion = def and catalog[def.id] or {}
    local signature = motion.signature
    local candidates = {}
    if signature and (signature.bank == self.bank or signature.banks and signature.banks[self.bank]) then
        candidates[#candidates+1] = signature.clip
    end
    if motion.cast then candidates[#candidates+1] = "cast" end
    candidates[#candidates+1] = "attack"
    for _, clip in ipairs(candidates) do
        if not self.anim.HasAnimation or self.anim:HasAnimation(clip) then
            local ok = pcall(function()
                self.anim:PlayAnimation(clip, false)
                self.anim:PushAnimation("idle", true)
            end)
            if ok then
                if TheFrontEnd and TheFrontEnd.GetSound then TheFrontEnd:GetSound():PlaySound("dontstarve/HUD/click_move") end
                return true
            end
        end
    end
    return false
end

return LivePet
