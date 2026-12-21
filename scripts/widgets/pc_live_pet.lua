local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Motion = require("palcraft/ui_motion")
local Species = require("palcraft/species")
local appearance = require("palcraft/appearance")
local catalog = require("palcraft/motion_catalog")
local skills = require("palcraft/pal_skills").Skills
local has_uianim, UIAnim = pcall(require, "widgets/uianim")
local native_height = { pigman = 280, hound = 281.5, firehound = 288.25, icehound = 277.125, beefalo = 516.125 }
local demo_clips = { "attack", "work", "chop", "mine", "fish", "pick", "tend", "dig", "haul", "walk", "cast" }
local accent_builds = { fire = "fire", ice = "ice", thunder = "bolt", lightning = "bolt", electric = "bolt",
    dark = "shadow", shadow = "shadow", lunar = "lunar", nature = "heal", grass = "heal", heal = "heal" }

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
    self.accent_root = self:AddChild(Widget("PreviewElementalAccent"))
    self.accent_root:SetClickable(false)
    self:SetSpecies(data)
end)

function LivePet:SetSpecies(data)
    self:StopPreview()
    self.data = data or {}
    self.preview_index, self.preview_clips = 0, {}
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
        self:CollectClips(def)
        self:LockIdle()
        self.live.inst:ListenForEvent("animover", function()
            if self.celebrating then self:LockIdle()
            elseif self.preview then self:StopPreview() end
        end)
    end)
    if ok and self.anim then
        self.fallback:Hide()
        self.crest:MoveToFront()
    elseif self.live then
        self.live:Kill()
        self.live = nil
        self.bank, self.build, self.anim = nil, nil, nil
        self.preview_clips = {}
    end
end

function LivePet:CanPreview()
    return self.anim ~= nil and #self.preview_clips > 0
end

function LivePet:LockIdle()
    if not self.anim then return end
    self.anim:PlayAnimation("idle", true)
    self.anim:SetFrame(0)
    self.anim:SetDeltaTimeMultiplier(0)
end

function LivePet:CollectClips(def)
    local motion = def and catalog[def.id] or {}
    local signature = motion.signature
    local candidates = {}
    if signature and (signature.bank == self.bank or signature.banks and signature.banks[self.bank]) then
        candidates[#candidates+1] = signature.clip
    end
    for _, clip in ipairs(demo_clips) do if motion[clip] then candidates[#candidates+1] = clip end end
    for _, clip in ipairs(candidates) do
        -- Native DST lacks HasAnimation: probe before displaying, then restore idle.
        local ok, length = pcall(function()
            if self.anim.HasAnimation and not self.anim:HasAnimation(clip) then return 0 end
            self.anim:PlayAnimation(clip, false)
            return self.anim:GetCurrentAnimationLength()
        end)
        if ok and length and length > 0 then
            self.preview_clips[#self.preview_clips+1] = { clip = clip, length = length,
                accent = clip == "attack" or clip == "cast" or signature and clip == signature.clip }
        end
    end
end

function LivePet:ClearAccent()
    local accent = self.accent
    self.accent, self.accent_remaining = nil, nil
    if accent then accent:Kill() end
end

function LivePet:StartAccent(clip, celebration)
    self:ClearAccent()
    local element = UI.Element(self.data)
    local def = Species.Get(self.data.species_id or self.data.species)
    local signature = def and catalog[def.id] and catalog[def.id].signature
    for _, entry in ipairs(not celebration and self.data.skills or {}) do
        local id = type(entry) == "table" and entry.id or entry
        local skill = skills[id]
        if skill and skill.category ~= "life" and (clip == "cast" or signature and signature.clip == clip and signature.skills[id]) then
            element = skill.faction or (skill.heal and "heal") or skill.element or element
            break
        end
    end
    local build = accent_builds[element]
    local bank = build and "pc_fx_" .. build or "pc_fx_burst"
    local effect_clip = "burst"
    if element == "earth" or element == "rock" then bank, build, effect_clip = "pc_fx_scatter", "pc_fx_shards", "burst2"
    else build = bank end
    local ok = pcall(function()
        local accent = self.accent_root:AddChild(UIAnim())
        self.accent = accent
        accent:SetClickable(false)
        accent.inst:AddTag("NOCLICK")
        local anim = accent:GetAnimState()
        anim:SetBank(bank)
        anim:SetBuild(build)
        anim:PlayAnimation(effect_clip, false)
        if anim:GetCurrentAnimationLength() <= 0 then error("Missing preview accent") end
        if celebration then anim:SetMultColour(1, .86, .48, .82)
        else anim:SetMultColour(1, 1, 1, .62) end
        if anim.SetLightOverride then anim:SetLightOverride(1) end
        accent:SetScale(math.min((self.width-52)/280, self.preview_height/180))
        accent:SetPosition(0, self.baseline+self.preview_height*.24)
        self.accent_remaining = math.min(.65, anim:GetCurrentAnimationLength())
        accent.inst:ListenForEvent("animover", function() if self.accent == accent then self:ClearAccent() end end)
    end)
    if not ok then self:ClearAccent() end
end

function LivePet:StopPreview()
    self.preview, self.preview_remaining = nil, nil
    self.celebrating, self.celebration_remaining, self.celebration_done = nil, nil, nil
    Motion.CancelTree(self, true)
    self:ClearAccent()
    self:StopUpdating()
    self:LockIdle()
end

function LivePet:PreviewNext()
    if not self:CanPreview() or not self:IsVisible() then return false end
    self:StopPreview()
    self.preview_index = (self.preview_index or 0) % #self.preview_clips + 1
    local entry = self.preview_clips[self.preview_index]
    self.anim:SetDeltaTimeMultiplier(1)
    self.anim:PlayAnimation(entry.clip, false)
    self.preview, self.preview_remaining = entry.clip, math.min(5, entry.length)+.1
    if entry.accent then self:StartAccent(entry.clip) end
    self:StartUpdating()
    UI.PlayUI("confirm")
    return true
end

function LivePet:Celebrate(kind, done)
    if not self:IsVisible() then return false end
    self:StopPreview()
    self.celebrating, self.celebration_remaining, self.celebration_done = true, .85, done
    if self.anim then
        local chosen
        for _, entry in ipairs(self.preview_clips) do
            if entry.clip == "cast" or not chosen and (entry.clip == "tend" or entry.clip == "pick" or entry.clip == "work") then
                chosen = entry
            end
        end
        self.anim:SetDeltaTimeMultiplier(1)
        self.anim:PlayAnimation(chosen and chosen.clip or "idle", false)
    end
    local body = self.live or self.fallback
    local scale = body:GetScale()
    Motion.Tween(body, .36, function(t)
        local pop = 1+.10*math.sin(math.pi*t)
        body:SetScale(scale.x*pop, scale.y*pop, scale.z)
    end)
    if has_uianim then self:StartAccent(nil, true) end
    UI.PlayUI(kind == "unlock" and "unlock" or "evolve")
    self:StartUpdating()
    return true
end

-- Retain the original entry point for other callers.
function LivePet:PreviewSignature() return self:PreviewNext() end

function LivePet:OnUpdate(dt)
    if not self:IsVisible() then self:StopPreview() return end
    dt = math.max(0, dt or 0)
    self.preview_remaining = (self.preview_remaining or 0)-dt
    if self.accent_remaining then
        self.accent_remaining = self.accent_remaining-dt
        if self.accent_remaining <= 0 then self:ClearAccent() end
    end
    if self.celebrating then
        self.celebration_remaining = self.celebration_remaining-dt
        if self.celebration_remaining <= 0 then
            local done = self.celebration_done
            self:StopPreview()
            if done then done() end
        elseif self.anim and self.anim:AnimDone() then self:LockIdle() end
        return
    end
    if self.preview_remaining <= 0 or not self.anim or self.anim:AnimDone() then self:StopPreview() end
end

function LivePet:OnHide()
    self:StopPreview()
end

function LivePet:Kill()
    self:StopPreview()
    self.anim = nil
    LivePet._base.Kill(self)
end

return LivePet
