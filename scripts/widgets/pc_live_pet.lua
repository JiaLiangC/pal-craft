local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Motion = require("palcraft/ui_motion")
local Species = require("palcraft/species")
local appearance = require("palcraft/appearance")
local catalog = require("palcraft/motion_catalog")
local skills = require("palcraft/pal_skills").Skills
local has_uianim, UIAnim = pcall(require, "widgets/uianim")
-- Exact idle ANIM bounds from all 27 compiled base archives (not mark_height).
local native_height = {
    bee = 108.25, beefalo = 680.5, bunnyman = 287.5, butterfly = 89.625,
    catcoon = 144.125, cave_bat = 109.125, crow = 112.5, firehound = 387.867004,
    frostfirehound = 387.867004, grassgekko = 87.625, hound = 387.867004, icehound = 387.867004,
    lavae = 84.75, leif = 488, lightninggoat = 294.125, mole = 46.875, moonmoth = 97.25,
    otter = 159.625, penguin = 203.375, pigman = 280.375, rabbit = 120, rocky = 334.5,
    rook = 364.875, saladmander = 181.625, shadow_monkey = 197.5,
    spider_warrior = 139.375, tallbird = 299.375,
}
-- Demonstration envelopes across base, evolved and shiny archives:
-- width, height, bottom, horizontal centre. Include horns, ears and skill windup.
local preview_bounds = {
    bee = { 158.5, 163.75, 5.875, 13.875 }, beefalo = { 743, 489.375, .75, 0 },
    bunnyman = { 323.25, 379.125, 29.625, 50.375 }, butterfly = { 139.375, 122.125, 5.125, -7.6875 },
    catcoon = { 319.25, 241.875, 9.625, 19.625 }, cave_bat = { 191.25, 163.875, -8.125, -2.25 },
    crow = { 200.25, 192.375, 11, 18.25 }, firehound = { 495.75, 340.625, 6.5, 28.875 },
    frostfirehound = { 516.625, 355.75, 1.75, 25.1875 }, grassgekko = { 252, 125, 7.25, 15.25 },
    hound = { 499, 328.5, 6, 23.25 }, icehound = { 480, 304.125, 5.875, 26.875 },
    lavae = { 215.25, 142.25, 15.125, 9.375 }, leif = { 630.25, 525.25, 8.25, 35.75 },
    lightninggoat = { 423.125, 376.625, 16.25, 6.8125 }, mole = { 156.125, 86.625, 4.75, 6.5625 },
    moonmoth = { 155.25, 132.5, -3.875, 4.5 }, otter = { 320.375, 242.5, 10.625, 22.8125 },
    penguin = { 265.875, 251, 21.75, 18.5625 }, pigman = { 436.625, 368.375, 19.125, 47.0625 },
    rabbit = { 149, 147.5, 2.75, 14 }, rocky = { 534.25, 375.125, 15.125, -.625 },
    rook = { 597.375, 430.5, 13.625, 62.5625 }, saladmander = { 368.25, 228.875, 4.75, 7.75 },
    shadow_monkey = { 336, 247.25, 8.375, 9.25 }, spider_warrior = { 271.5, 186.875, 16.625, 11.75 },
    tallbird = { 395.875, 359.75, 18.375, 32.0625 },
}
local beefalo_bounds = {
    idle_loop = { 782.178, 694.3, 53.65, 68.211 }, walk_loop = { 818.667, 690.961, 64.49, 88.138 },
    run_loop = { 1179.489, 633.208, 67.295, 204.973 }, atk = { 978.05, 952.61, 95.125, 166.979 },
    graze_loop = { 796.246, 768.782, 117.282, 73.777 }, bellow = { 870.942, 804.668, 45.242, 112.593 },
}
local demo_clips = { "attack", "work", "chop", "mine", "fish", "pick", "tend", "dig", "haul", "walk", "run", "cast" }
local hound_bounds = {
    idle = { 431.718, 391.216, 33.349, -27.803 }, run_loop = { 531.647, 482.432, 60.753, -51.638 },
    atk = { 611.847, 706.591, 85.997, 116.823 }, jump = { 453.744, 486.549, 32.647, -14.499 },
    howl = { 419.051, 514.878, 30.001, -13.111 }, eat_loop = { 496.757, 389.507, 31.640, -.932 },
    taunt = { 605.009, 590.330, 34.716, 15.513 },
}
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
    self.species, self.custom_build, self.tint = def and def.id, build, tint
    self.fallback:SetTexture(UI.Resolve(key or "paw"))
    self.fallback:SetSize(self.fallback_size, self.fallback_size)
    self.fallback:SetTint(unpack(tint or { 1, 1, 1, 1 }))
    if not has_uianim or not build or build == "" then return end
    local ok = pcall(function()
        self.live = self:AddChild(UIAnim())
        self.live:SetClickable(false)
        local anim = self.live:GetAnimState()
        self.anim = anim
        self:SetPreviewBank(false, def.id == "beefalo" and "idle_loop" or "idle")
        anim:PlayAnimation(self.idle_clip, true)
        if anim.GetCurrentAnimationLength and anim:GetCurrentAnimationLength() <= 0 then error("Missing preview bank") end
        if anim.SetLightOverride then anim:SetLightOverride(1) end
        if self.live.inst.Transform then
            self.live.inst.Transform:SetRotation(0)
        end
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

function LivePet:SetPreviewBank(signature, clip)
    local anim, beefalo = self.anim, self.species == "beefalo"
    local hound = appearance.IsHound(self.species)
    local bank, build, tint = self.custom_build, self.custom_build, self.tint
    local skin, horns
    local body = native_height[self.species] or 280
    local bounds = preview_bounds[self.species] or { body*1.35, body*1.2, 0, 0 }
    self.idle_clip = beefalo and "idle_loop" or "idle"
    if beefalo then
        tint, skin, horns = appearance.BeefaloStyle(self.data)
        if signature then
            bank = appearance.BeefaloSignatureBuild(self.data)
            build = bank
            tint = appearance.BeefaloSignatureTint(self.data)
            body = 516.125
        else
            bank, build = appearance.Beefalo.bank, appearance.Beefalo.build
            bounds = beefalo_bounds[clip] or beefalo_bounds.idle_loop
        end
    elseif hound then
        bank, build = appearance.Hound.bank, appearance.Hound.builds[self.species]
        tint, skin = appearance.HoundStyle(self.species, self.data)
        bounds = hound_bounds[clip] or hound_bounds.idle
    end
    if self.bank ~= bank or self.build ~= build then
        anim:SetBuild(build)
        anim:SetBankAndPlayAnimation(bank, clip or self.idle_clip, false)
    end
    if beefalo then
        for _, name in ipairs(appearance.Beefalo.skins) do anim:ClearOverrideBuild(name) end
        if not signature then
            anim:AddOverrideBuild(skin)
            anim:SetSymbolMultColour("beefalo_antler", unpack(horns))
            anim:Hide("HEAT")
        end
    elseif hound then
        for _, name in ipairs(appearance.Hound.skins) do anim:ClearOverrideBuild(name) end
        anim:AddOverrideBuild(skin)
    end
    anim:SetMultColour(unpack(tint or { 1, 1, 1, 1 }))
    self.bank, self.build = bank, build
    self.skin_override = not signature and skin or nil
    if self.live.inst.Transform then
        if beefalo and not signature then self.live.inst.Transform:SetSixFaced()
        elseif hound then self.live.inst.Transform:SetFourFaced()
        else self.live.inst.Transform:SetTwoFaced() end
    end
    if self.live.SetFacing then self.live:SetFacing(FACING_RIGHT or 0) end
    local scale = math.min((self.width-42)/(bounds[1]*1.10),
        self.preview_height/(math.max(body, bounds[2])*1.10))
    self.live:SetScale(scale)
    self.live:SetPosition(-bounds[4]*scale, self.baseline+bounds[3]*scale)
end

function LivePet:CanPreview()
    return self.anim ~= nil and #self.preview_clips > 0
end

function LivePet:LockIdle()
    if not self.anim then return end
    self:SetPreviewBank(false, self.idle_clip)
    self.anim:PlayAnimation(self.idle_clip, true)
    self.anim:SetFrame(0)
    self.anim:SetDeltaTimeMultiplier((self.species == "beefalo" or appearance.IsHound(self.species)) and 1 or 0)
end

function LivePet:CollectClips(def)
    local motion = def and catalog[def.id] or {}
    local signature = motion.signature
    local candidates = {}
    if signature and not appearance.IsHound(def.id)
        and (def.id ~= "beefalo" or appearance.BeefaloSignatureBuild(self.data))
        and (def.id == "beefalo" or signature.bank == self.bank or signature.banks and signature.banks[self.bank]) then
        candidates[#candidates+1] = signature.clip
    end
    if def.id == "beefalo" then
        for _, clip in ipairs({ "walk_loop", "run_loop", "atk", "graze_loop", "bellow" }) do candidates[#candidates+1] = clip end
    elseif appearance.IsHound(def.id) then
        for _, clip in ipairs({ "run_loop", "atk", "eat_loop", "jump", "howl", "taunt" }) do candidates[#candidates+1] = clip end
    else
        for _, clip in ipairs(demo_clips) do if motion[clip] then candidates[#candidates+1] = clip end end
    end
    for _, clip in ipairs(candidates) do
        -- Native DST lacks HasAnimation: probe before displaying, then restore idle.
        local ok, length = pcall(function()
            self:SetPreviewBank(clip == "sig_charge", clip)
            if self.anim.HasAnimation and not self.anim:HasAnimation(clip) then return 0 end
            self.anim:PlayAnimation(clip, false)
            return self.anim:GetCurrentAnimationLength()
        end)
        if ok and length and length > 0 then
            self.preview_clips[#self.preview_clips+1] = { clip = clip, length = length,
                signature = def.id == "beefalo" and clip == "sig_charge",
                accent = clip == "attack" or clip == "atk" or clip == "cast" or clip == "bellow" or clip == "howl" or clip == "jump" or signature and clip == signature.clip }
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
    self:SetPreviewBank(entry.signature, entry.clip)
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
            if entry.clip == "cast" or entry.clip == "bellow" or not chosen and (entry.clip == "tend" or entry.clip == "pick" or entry.clip == "work") then
                chosen = entry
            end
        end
        self:SetPreviewBank(chosen and chosen.signature, chosen and chosen.clip or self.idle_clip)
        self.anim:SetDeltaTimeMultiplier(1)
        self.anim:PlayAnimation(chosen and chosen.clip or self.idle_clip, false)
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
