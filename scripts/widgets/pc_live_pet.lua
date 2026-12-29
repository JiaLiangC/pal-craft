local Widget = require("widgets/widget")
local UI = require("palcraft/forgeui")
local Motion = require("palcraft/ui_motion")
local Species = require("palcraft/species")
local appearance = require("palcraft/appearance")
local outfit = require("palcraft/companion_outfit")
local animations = require("palcraft/animations")
local router = require("palcraft/motion_router")
local slots = require("palcraft/motion_slots")
local skills = require("palcraft/pal_skills").Skills
local has_uianim, UIAnim = pcall(require, "widgets/uianim")
local rigs = require("palcraft/native_rig")
local native_height = rigs.PaintHeight
-- Demonstration envelopes across base, evolved and shiny archives:
-- width, height, bottom, horizontal centre. Include horns, ears and skill windup.
local preview_bounds = {
    bee = { 158.5, 163.75, 5.875, 13.875 }, beefalo = { 743, 489.375, .75, 0 },
    bunnyman = { 323.25, 379.125, 29.625, 50.375 }, butterfly = { 139.375, 122.125, 5.125, -7.6875 },
    catcoon = { 319.25, 241.875, 9.625, 19.625 }, cave_bat = { 191.25, 163.875, -8.125, -2.25 },
    crow = { 200.25, 192.375, 11, 18.25 }, grassgekko = { 252, 125, 7.25, 15.25 },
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
local hound_bounds = {
    idle = { 431.718, 391.216, 33.349, -27.803 }, run_loop = { 531.647, 482.432, 60.753, -51.638 },
    atk = { 611.847, 706.591, 85.997, 116.823 }, jump = { 453.744, 486.549, 32.647, -14.499 },
    howl = { 419.051, 514.878, 30.001, -13.111 }, eat_loop = { 496.757, 389.507, 31.640, -.932 },
    taunt = { 605.009, 590.330, 34.716, 15.513 },
}
hound_bounds.jump_pst, hound_bounds.atk_pre, hound_bounds.eat_pre = hound_bounds.jump, hound_bounds.atk, hound_bounds.eat_loop
beefalo_bounds.atk_pre, beefalo_bounds.alert_idle = beefalo_bounds.atk, beefalo_bounds.idle_loop
local evolution = require("palcraft/evolution_scene")

local LivePet = Class(Widget, function(self, data, width, height, embedded)
    Widget._ctor(self, "LiveCompanionPreview")
    self.width, self.height = width or 185, height or 159
    self.embedded = embedded
    self:SetClickable(false)
    if not embedded then
        UI.Card(self, 0, 0, self.width, self.height, "specimen")
        UI.CornerFlourishes(self, self.width, self.height)
    end
    self.baseline = -self.height/2 + (embedded and 15 or 66)
    self.preview_height = self.height/2 - (embedded and 3 or 14) - self.baseline
    self.demo_y = -self.height/2 + 6 + 27/2
    UI.Image(self, "journal_pedestal", 0, self.baseline-4, self.width-22, 32)
    self.fallback_size = math.min(self.width-52, self.preview_height)
    self.fallback = UI.Image(self, "paw", 0, self.baseline+self.preview_height/2, self.fallback_size)
    self.crest = UI.Crest(self, data, self.width/2-23, self.height/2-23, 28)
    self.accent_root = self:AddChild(Widget("PreviewElementalAccent"))
    self.accent_root:SetClickable(false)
    self:SetSpecies(data)
end)

function LivePet:SetSpecies(data, keep_effect)
    local def = Species.Get(data and (data.species_id or data.species))
    local build, key, tint, painted
    if def then build, key, tint, painted = appearance.Resolve(def, data) end
    if self.live and self.anim and def and def.id == "pigman" and self.species == def.id
        and self.regular_build == build and self.skin_override == build and not keep_effect then
        self.data, self.tint, self.custom_build = data, tint, painted
        self.actor._pc_appearance = data
        self.crest:SetElement(data)
        self._pc_outfit = outfit.Apply(self.anim, def.id, build, data.shiny, self._pc_outfit, false, tint, true)
        return
    end
    if not keep_effect then self:StopPreview() end
    self.data = data or {}
    self.preview_index, self.preview_clips = 0, {}
    self.crest:SetElement(self.data)
    self.bank, self.build, self.anim, self.skin_override, self._pc_outfit = nil, nil, nil, nil, nil
    if self.live then self.live:Kill() self.live = nil end
    self.fallback:Show()
    self.species, self.custom_build, self.tint = def and def.id, painted or build, tint
    self.rig, self.regular_build = rigs.Data[self.species], build
    self.actor = def and { pal_species = def, _pc_appearance = self.data }
    self.fallback:SetTexture(UI.Resolve(key or "paw"))
    self.fallback:SetSize(self.fallback_size, self.fallback_size)
    self.fallback:SetTint(unpack(tint or { 1, 1, 1, 1 }))
    if not has_uianim or not build or build == "" then return end
    local ok = pcall(function()
        self.live = self:AddChild(UIAnim())
        self.live:SetClickable(false)
        local anim = self.live:GetAnimState()
        self.anim = anim
        self:LockIdle()
        if anim.GetCurrentAnimationLength and anim:GetCurrentAnimationLength() <= 0 then error("Missing preview bank") end
        if anim.SetLightOverride then anim:SetLightOverride(1) end
        if self.live.inst.Transform then
            self.live.inst.Transform:SetRotation(0)
        end
        self:CollectClips(def)
        self.live.inst:ListenForEvent("animover", function() self:EndStep() end)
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

local function nativeBounds(rig, insert, logical, clip)
    local form = rig.form_bounds and (rig.form_bounds[logical] or rig.form_bounds[rig.skin])
    local stem = clip and clip:gsub("_pre$",""):gsub("_pst$","")
    rig = form and (form[clip] or form[stem] or form[stem.."_loop"] or form.default) or rig
    if not insert or not insert.width then return {rig.width,rig.height,rig.bottom,rig.center} end
    -- Use one camera for the stock stance, the full axe arc and recovery.
    local l = math.min(rig.center-rig.width/2, insert.center-insert.width/2)
    local r = math.max(rig.center+rig.width/2, insert.center+insert.width/2)
    local top = math.min(rig.bottom-rig.height, insert.bottom-insert.height)
    local bottom = math.max(rig.bottom, insert.bottom)
    return {r-l, bottom-top, bottom, (r+l)/2}
end

function LivePet:SetPreviewBank(clip, action, route, core)
    local anim, beefalo = self.anim, self.species == "beefalo"
    local hound = appearance.IsHound(self.species)
    local bank, build, tint = self.custom_build, self.custom_build, self.tint
    local skin
    local body = native_height[self.species] or 280
    local bounds = preview_bounds[self.species] or { body*1.35, body*1.2, 0, 0 }
    local rig = self.rig
    route = route or animations.Route(self.actor, action)
    local standard = rig and not route.painted
    self.idle_clip = beefalo and "idle_loop"
        or standard and animations.Route(self.actor,"idle").name or rig and rig.clips.idle.name or "idle"
    clip = clip or self.idle_clip
    if beefalo then
        bank, build = appearance.Beefalo.bank, appearance.Beefalo.build
        bounds = beefalo_bounds[clip] or beefalo_bounds.idle_loop
        tint = nil
    elseif hound then
        bank, build = appearance.Hound.bank, appearance.Hound.builds[self.species]
        tint, skin = appearance.HoundStyle(self.species, self.data)
        bounds = hound_bounds[clip] or hound_bounds.idle
    elseif standard then
        bank, build = route.bank, outfit.Base(self.species, route.build)
        if outfit.Base(self.species) then skin = route.build end
        body = rig.height
        bounds = nativeBounds(rig, route.insert, route.build, clip)
        if self.species == "pigman" then body = bounds[2] end
    end
    local changed = self.bank ~= bank or self.build ~= build
    if changed then
        outfit.Clear(anim,self._pc_outfit)
        self._pc_outfit = nil
        if rig and self.bank == rig.bank then rigs.Layers(anim,rig,true) end
        anim:SetBuild(build)
    end
    local override = skin
    if changed then
        anim:SetBankAndPlayAnimation(bank,clip,action=="idle")
        if standard then rigs.Layers(anim,rig,false) end
    end
    if beefalo then
        override = appearance.BeefaloParts(anim, self.data, self.skin_override, changed)
        local cargo = slots.CargoSymbol(self.data.cargo_count, override)
        slots.BindSaddle(anim,cargo)
    end
    if not beefalo and skin then
        self._pc_outfit = outfit.Apply(anim,self.species,skin,self.data and self.data.shiny,
            self._pc_outfit,changed,tint,true)
    elseif route.painted and not beefalo and anim.SetSymbolMultColour then
        anim:SetMultColour(1, 1, 1, 1)
        anim:SetSymbolMultColour("body", unpack(tint or {1,1,1,1}))
    else
        anim:SetMultColour(unpack(tint or {1,1,1,1}))
        if rig and anim.SetSymbolMultColour then anim:SetSymbolMultColour("body",1,1,1,1) end
    end
    if self.species == "pigman" and standard then
        outfit.PigHeadpiece(anim,clip)
        outfit.PigDepth(anim, outfit.PigOverlap(anim, clip, FACING_RIGHT))
    end
    self.bank, self.build = bank, build
    self.skin_override = override
    if self.live.inst.Transform then
        if beefalo then self.live.inst.Transform:SetSixFaced()
        elseif hound then self.live.inst.Transform:SetFourFaced()
        elseif standard then rigs.Facing(self.live.inst.Transform, core and route.facings or rig.facings)
        else rigs.Facing(self.live.inst.Transform, 2) end
    end
    if self.live.SetFacing then self.live:SetFacing(FACING_RIGHT or 0) end
    local scale = math.min((self.width-42)/(bounds[1]*1.10),
        self.preview_height/(math.max(body, bounds[2])*1.10))
    if self.embedded and self.species=="hound" and clip==self.idle_clip and skin=="pc_hound_tusk_skin" then
        -- Preserve the leader-to-tusk size step without enlarging the action preview.
        local training = require("palcraft/pack_training")
        scale = scale * training.TUSK_SCALE / training.LEADER_SCALE
    end
    if self.embedded and self.species == "pigman" and not standard and clip == self.idle_clip then
        -- No swinging weapon in the evolution tile. Keep both generations
        -- on the same hoof line rather than centring on the cleave envelope.
        scale = self.preview_height/(body*1.025)
        self.live:SetScale(scale)
        self.live:SetPosition(0, self.baseline)
        return
    end
    self.live:SetScale(scale)
    self.live:SetPosition(-bounds[4]*scale, self.baseline+bounds[3]*scale)
end

function LivePet:CanPreview()
    return self.anim ~= nil and #self.preview_clips > 0
end

function LivePet:LockIdle()
    if not self.anim then return end
    self:SetPreviewBank(nil, "idle")
    self.anim:PlayAnimation(self.idle_clip, true)
    self.anim:SetFrame(0)
    local moving = self.species == "beefalo" or appearance.IsHound(self.species) or self.rig
    self.anim:SetDeltaTimeMultiplier(moving and 1 or 0)
end

local function actionEntry(actor, name, skill)
    local def = actor.pal_species
    if def.can_fight == false and (name=="attack" or name=="cast" or name=="guard") then return end
    local route = animations.Route(actor, name, skill)
    if not route.clip or route.target == "ally" then return end
    return { action = route.action, clip = route.name, pre = route.pre, route = route }
end

function LivePet:CollectClips(def)
    local function add(entry)
        if entry then self.preview_clips[#self.preview_clips+1] = entry end
    end
    local signature = animations.Signature(def, self.data)
    if signature then add(actionEntry(self.actor,signature.clip)) end
    for _, name in ipairs(router.PreviewActions(def)) do add(actionEntry(self.actor, name)) end
    if self.rig and self.rig.clips.eat then add(actionEntry(self.actor,"eat")) end
end

-- Only show the matching work action, never the next available combat clip.
local jobs = {
    work_chant="伐木", timber_combo="伐木", replant="补种", rock_smash="采矿",
    ore_scent="采矿", bulk_haul="搬运", rush_delivery="赶路", tidy_pickup="拾取",
    honey_tend="照料", sample_sort="收集", flower_sow="播种", flower_design="栽种",
    flower_maintain="养护", farm_care="照料",
}
local common = { jump="原生扑跃", attack="原生攻击", cast="施法", guard="守护" }

function LivePet:ResolveSkill(id)
    local def, skill = Species.Get(self.species), skills[id]
    if not skill or not def then return nil, "无独立动作" end
    if skill.trigger == "passive" then return nil, "被动 · 无独立动作" end
    if not self.anim then return nil, "静态画像 · 暂无动作" end
    if skill.category == "life" then
        local action = router.TradeAction(def,id)
        local entry = action and actionEntry(self.actor, action, id)
        if entry then return entry, "生活演示 · "..(jobs[id] or skill.name) end
        return nil, "生活加成 · 无独立动作"
    end
    if not def.can_fight then return nil, "无战斗动作" end
    local name = animations.CastAction(def,self.data,id,skill.power and "cast" or "guard")
    if skill.heal and skill.friendly then return nil, "治疗需实际受益者" end
    local entry = name and actionEntry(self.actor, name, id)
    if not entry then return nil, "无独立动作" end
    if name and name:sub(1,4) == "sig_" then
        return entry, "招牌动作"
    end
    local kind = appearance.IsHound(def.id) and name=="cast" and "原生嚎叫"
        or def.id=="beefalo" and name=="cast" and "原生吼叫" or common[name]
    return entry, "共用动作 · "..kind
end

function LivePet:ClearAccent()
    local accent = self.accent
    self.accent, self.accent_remaining, self.accent_phase, self.accent_due = nil, nil, nil, nil
    if accent then accent:Kill() end
    if self.stamp then self.stamp:Kill() self.stamp = nil end
end

function LivePet:StartAccent(clip, celebration, id)
    self:ClearAccent()
    local skill = id and skills[id]
    if not celebration and (not skill or skill.category=="life" or skill.trigger=="passive") then return end
    local ok, why = pcall(function()
        local bank, build, effect_clip
        if celebration == "evolve" or celebration == "rift" then
            bank, build, effect_clip = "pc_fx_ritual", "pc_fx_ritual", celebration
            if celebration == "rift" then
                local data = self.reveal_data or self.data
                local affinity = data.rift_affinity or data.faction
                if affinity == "lunar" or affinity == "shadow" then build = bank .. "_" .. affinity end
            end
        elseif celebration then
            bank = celebration == "unlock" and "pc_fx_lunar" or "pc_fx_heal"
            build, effect_clip = bank, "burst"
        else
            -- Resolve only the requested ID. Do not invoke world FX, target
            -- selection, inventory checks or any server-side skill methods.
            local cue = { id="impact", clip=clip, skill=id }
            for _, effect in ipairs(require("palcraft/motion_effects").Resolve(cue)) do
                if effect.clip=="burst" or effect.clip=="rune_pre" then
                    bank, build, effect_clip = effect.bank, effect.build, effect.clip
                    break
                end
            end
        end
        if not bank then return end
        local accent = self.accent_root:AddChild(UIAnim())
        self.accent = accent
        accent:SetClickable(false)
        accent.inst:AddTag("NOCLICK")
        local anim = accent:GetAnimState()
        anim:SetBuild(build)
        anim:SetBankAndPlayAnimation(bank, effect_clip, false)
        if anim:GetCurrentAnimationLength() <= 0 then error("Missing preview accent") end
        local gentle = bank == "pc_fx_heal" or skill and skill.heal
        local alpha = gentle and .30 or celebration and .88 or .91
        anim:SetMultColour(1, 1, 1, alpha)
        if anim.SetLightOverride then anim:SetLightOverride(.52) end
        -- The stage is pale parchment, not dark terrain. Let casts reach past
        -- the silhouette instead of hiding the entire effect behind its chest.
        local cast = not celebration and not gentle and effect_clip ~= "rune_pre"
        if cast then self.accent_root:MoveToFront()
        elseif self.live then self.live:MoveToFront() end
        self.crest:MoveToFront()
        if bank == "pc_fx_ritual" then
            accent:SetScale(math.min((self.width-12)/322, self.preview_height/259))
            accent:SetPosition(0,self.baseline)
        else
            accent:SetScale(math.min((self.width-18)/213, self.preview_height/121))
            accent:SetPosition(cast and self.width*.14 or 0, self.baseline+self.preview_height*.24)
        end
        if skill and not celebration then
            self.stamp = UI.Image(self, "skill_"..id, 23-self.width/2, self.height/2-23, 31)
            local seal = self.stamp
            Motion.Tween(seal, math.max(.55,anim:GetCurrentAnimationLength()), function(t)
                seal:SetFadeAlpha(Motion.Ease(math.min(1,t*6))*Motion.Ease(math.min(1,(1-t)*3.4)))
            end)
        end
        self.accent_remaining = anim:GetCurrentAnimationLength()+.15
        self.accent_phase = effect_clip
        accent.inst:ListenForEvent("animover", function()
            if self.accent ~= accent then return end
            if self.accent_phase == "rune_pre" then
                self.accent_phase = "rune_loop"
                anim:PlayAnimation("rune_loop", true)
                self.accent_remaining = .75
            elseif self.accent_phase ~= "rune_loop" then self:ClearAccent() end
        end)
    end)
    if not ok then
        print("[Pal-Craft] Preview accent unavailable: "..tostring(why))
        self:ClearAccent()
    end
end

function LivePet:StopPreview()
    self.preview, self.preview_remaining = nil, nil
    self.preview_skill, self.preview_action, self.preview_plan = nil, nil, nil
    self.celebrating, self.celebration_remaining, self.celebration_done = nil, nil, nil
    local committed = self.reveal_data
    self.reveal_data, self.reveal_at, self.on_reveal = nil, nil, nil
    if self.gather then self.gather:Kill() self.gather = nil end
    Motion.CancelTree(self, true)
    self:ClearAccent()
    self:StopUpdating()
    if committed then self:SetSpecies(committed, true) else self:LockIdle() end
end

function LivePet:PlayStep()
    local anim, plan = self.anim, self.preview_plan
    plan.index = plan.index + 1
    local entry, step = plan.entry, plan.steps[plan.index]
    local route, clip = entry.route, step.clip
    local ok, length = pcall(function()
        self:SetPreviewBank(clip, entry.action, route, step.core)
        anim:SetDeltaTimeMultiplier(1)
        anim:PlayAnimation(clip, step.hold ~= nil)
        return anim:GetCurrentAnimationLength()
    end)
    if not ok or not length or length <= 0 then
        self:StopPreview()
        return false
    end
    self.preview, self.preview_remaining = clip, step.hold or math.min(5, length)+.1
    if self.preview_skill and step.core then
        local motion = route.clip
        if motion and motion.impact then
            self.accent_due = math.max(0, (motion.impact-(motion.preframes or 0))/(motion.fps or 30))
        end
    end
    self:StartUpdating()
    return true
end

function LivePet:EndStep()
    if self.celebrating then self:LockIdle()
    elseif self.preview then
        local plan = self.preview_plan
        if plan and plan.steps[plan.index].hold and self.preview_remaining > 0 then return end
        if plan and plan.index < #plan.steps then
            self.preview = nil
            return self:PlayStep()
        end
        -- The actor can recover long before the separate 40 FPS tail ends.
        self.preview, self.preview_remaining, self.preview_plan = nil, nil, nil
        self:LockIdle()
        if not self.accent and not self.accent_due then self:StopUpdating() end
    end
end

function LivePet:PlayEntry(entry, id)
    self:StopPreview()
    if not entry or not self.anim or not self:IsVisible() then return false end
    self.preview_skill, self.preview_action = id, entry.action or entry.clip
    local route, steps = entry.route, {}
    if route.prepare then steps[#steps+1] = { clip=route.prepare, hold=route.stance_ticks/30 } end
    if route.pre then steps[#steps+1] = { clip=route.pre } end
    steps[#steps+1] = { clip=entry.clip, core=true }
    if route.post then steps[#steps+1] = { clip=route.post } end
    if route.recover then steps[#steps+1] = { clip=route.recover, hold=route.stance_ticks/30 } end
    self.preview_plan = { entry=entry, steps=steps, index=0 }
    if not self:PlayStep() then return false end
    UI.PlayUI("confirm")
    return true
end

function LivePet:PreviewSkill(id)
    local entry, label = self:ResolveSkill(id)
    local playing = self:PlayEntry(entry, id)
    if entry and not playing then label = "静态画像 · 动作不可用" end
    return playing, label
end

function LivePet:PreviewNext()
    if not self:CanPreview() or not self:IsVisible() then return false end
    self.preview_index = (self.preview_index or 0) % #self.preview_clips + 1
    return self:PlayEntry(self.preview_clips[self.preview_index])
end

local function glints(self, timing)
    local group = self:AddChild(Widget("GrowthGlints"))
    self.gather = group
    group:SetClickable(false)
    local stars = {}
    for i=1,6 do stars[i] = UI.Image(group,"star",0,0,i%3==0 and 14 or 10) end
    local reach = self.width*.42
    local crest = timing.reveal / timing.duration
    Motion.Tween(group, timing.duration, function(t)
        local into = Motion.Ease(math.min(t/crest,1))
        local out = Motion.Ease(math.max(0,(t-crest)/(1-crest)))
        for i,star in ipairs(stars) do
            local row = math.floor((i-1)/2)
            local x = reach*(1-.41*into+.38*out-.035*row)
            local y = self.baseline + self.preview_height*(.12+row*.21+.24*into+.12*out)
            local alpha = Motion.Ease(math.min(1,math.max(0,(t-.046*row)/(.85*crest))))*(1-out)
            star:SetPosition(i%2==0 and x or -x, y)
            star:SetRotation((i%2==0 and 1 or -1)*(12-34*into+18*out))
            star:SetFadeAlpha(alpha*.93)
        end
    end)
end

function LivePet:Celebrate(kind, done, before, on_reveal)
    if not self:IsVisible() then return false end
    self:StopPreview()
    local ceremony = router.Ceremony(kind)
    local timing = ceremony and evolution[ceremony.action]
    if timing and before then
        local after = self.data
        self:SetSpecies(before, true)
        self.reveal_data, self.reveal_at, self.on_reveal = after, timing.reveal, on_reveal
    end
    self.celebrating, self.celebration_done = kind, done
    if has_uianim then self:StartAccent(nil, kind) end
    if timing then glints(self, timing) end
    self.celebration_remaining = timing and timing.duration or self.accent_remaining or 1.4
    if not self.reveal_at then UI.PlayUI(timing and "evolve" or "unlock") end
    self:StartUpdating()
    return true
end

function LivePet:OnUpdate(dt)
    if not self:IsVisible() then self:StopPreview() return end
    dt = math.max(0, dt or 0)
    if self.accent_remaining then
        self.accent_remaining = self.accent_remaining-dt
        if self.accent_remaining <= 0 then
            if self.accent_phase == "rune_loop" then
                local anim = self.accent:GetAnimState()
                self.accent_phase = "rune_pst"
                anim:PlayAnimation("rune_pst", false)
                self.accent_remaining = anim:GetCurrentAnimationLength()+.15
            else self:ClearAccent() end
        end
    end
    if self.celebrating then
        if self.reveal_at then
            self.reveal_at = self.reveal_at - dt
            if self.reveal_at <= 0 then
                local after, notify = self.reveal_data, self.on_reveal
                self.reveal_data, self.reveal_at, self.on_reveal = nil, nil, nil
                self:SetSpecies(after, true)
                if self.gather then self.gather:MoveToFront() end
                UI.PlayUI("evolve")
                if notify then notify() end
            end
        end
        self.celebration_remaining = self.celebration_remaining-dt
        if self.celebration_remaining <= 0 then
            local done = self.celebration_done
            self:StopPreview()
            if done then done() end
        end
        return
    end
    if self.accent_due then
        self.accent_due = self.accent_due-dt
        if self.accent_due <= 0 then self:StartAccent(self.preview_action, false, self.preview_skill) end
    end
    if self.preview then
        self.preview_remaining = self.preview_remaining-dt
        if self.preview_remaining <= 0 or not self.anim or self.anim:AnimDone() then self:EndStep() end
    elseif not self.accent and not self.accent_due then self:StopUpdating() end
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
