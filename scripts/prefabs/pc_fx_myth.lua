-- Native replicated presentation. Render setup belongs before SetPristine.
local assets = {}
local budget = require("palcraft/fx_budget")
for _, path in ipairs(require("palcraft/fx_assets")) do
    assets[#assets + 1] = Asset("ANIM", path)
end

local colours = {
    { 1.0, .55, .18 }, { .45, .82, 1.0 }, { 1.0, .90, .35 },
    { .62, .32, .85 }, { .70, .92, 1.0 }, { .55, .95, .55 },
}
local tint_ids = { fire = 1, ember = 1, ice = 2, frost = 2, bolt = 3, lightning = 3, spark = 3,
    thunder = 3, electric = 3, shadow = 4, dark = 4, shadow_wisp = 4, lunar = 5, heal = 6, nature = 6, grass = 6 }
local ground_builds, glow_builds = { pc_fx_ground = true }, { pc_fx_burst = true }
for _, name in ipairs({ "fire", "ice", "bolt", "shadow", "lunar", "heal" }) do
    ground_builds["pc_fx_ground_" .. name] = true
    glow_builds["pc_fx_" .. name] = true
end
local slash_builds = { pc_fx_slash = true, pc_fx_slash_shadow = true, pc_fx_slash_lunar = true }
local scatter_builds = {}
for _, name in ipairs({ "chips", "shards", "shards_lunar", "petal", "ember", "frost", "splash", "shadow_wisp", "spark" }) do
    scatter_builds["pc_fx_" .. name] = true
end
local ground_clips = { shock = true, rune_pre = true, rune_loop = true, rune_pst = true, crack = true, ripple = true }
local scatter_clips = { burst1 = true, burst2 = true, fall = true, fountain = true, vortex = true,
    orbit_pre = true, orbit_loop = true, orbit_pst = true, work_chips = true, work_chips_light = true,
    work_shards = true, soil_clods = true, water_drop = true, watering = true, side_sparks = true,
    handoff = true, trail = true, smoke_drift = true, steam_drift = true, snow_fall = true, pollen = true }
local directional_clips = { work_chips = true, work_chips_light = true, work_shards = true,
    side_sparks = true, burst2 = true, trail = true }
local ritual_clips = { burst = true, capture = true, release = true, evolve = true, rift = true }
local glow_lengths = { pc_fx_slash = .6, pc_fx_burst = 1, pc_fx_fire = 1.6, pc_fx_ice = 1.6,
    pc_fx_bolt = 1, pc_fx_shadow = 1.6, pc_fx_lunar = 1.8, pc_fx_heal = 2 }
local ritual_lengths = { burst = 2, capture = 2, release = 2, evolve = 3.2, rift = 2.4 }
local owner_events = { "onremove", "death", "entitysleep" }

local function bounded(value, default, low, high)
    value = tonumber(value)
    if not value or value ~= value then return default end
    return math.max(low, math.min(high, value))
end

local function cancel(inst, key)
    local task = inst[key]
    inst[key] = nil
    if task then task:Cancel() end
end

local function detach(inst)
    if inst._pc_owner then
        for _, event in ipairs(owner_events) do
            inst:RemoveEventCallback(event, inst._pc_owner_cleanup, inst._pc_owner)
        end
    end
    inst._pc_owner = nil
end

local function bindOwner(inst, owner)
    detach(inst)
    if owner and ((owner.IsValid and not owner:IsValid()) or (owner.IsAsleep and owner:IsAsleep())
        or (owner.components and owner.components.health and owner.components.health:IsDead())) then
        inst:Remove()
        return false
    end
    if owner then
        inst._pc_owner = owner
        inst._pc_owner_cleanup = function() inst:Remove() end
        for _, event in ipairs(owner_events) do
            inst:ListenForEvent(event, inst._pc_owner_cleanup, owner)
        end
    end
    return true
end

local function bloom(anim, light)
    if anim.SetBloomEffectHandle then anim:SetBloomEffectHandle("shaders/anim.ksh") end
    if anim.SetLightOverride then anim:SetLightOverride(light) end
end

local function renders()
    return not (TheNet and TheNet.IsDedicated and TheNet:IsDedicated())
end

local pool, poolworld = {}, nil
local function recycle(visual)
    if not visual or not visual:IsValid() or visual._pc_pooled then return end
    cancel(visual, "_pc_recycle_task")
    cancel(visual, "_pc_orbit_fade_task")
    visual._pc_orbit_fading = nil
    visual._pc_done = nil
    visual._pc_selected = nil
    if visual._pc_release then visual._pc_release() visual._pc_release = nil end
    if visual._pc_proxy and visual._pc_proxy._pc_visual == visual then
        visual._pc_proxy._pc_visual = nil
    end
    visual._pc_proxy = nil
    visual.entity:SetParent(nil)
    visual:Hide()
    visual._pc_pooled = true
    if poolworld == TheWorld and #pool < 32 then pool[#pool + 1] = visual
    else visual:Remove() end
end

local function localVisual(bank, build, clip, opts)
    if not renders() then return end
    opts = opts or {}
    local release = budget.Acquire("visual", opts.lifetime or 6)
    if not release then return end
    if poolworld ~= TheWorld then
        for _, old in ipairs(pool) do if old:IsValid() then old:Remove() end end
        pool, poolworld = {}, TheWorld
    end
    local visual
    while #pool > 0 and not visual do
        local candidate = table.remove(pool)
        if candidate:IsValid() then visual = candidate end
    end
    if not visual then
        visual = CreateEntity()
        visual.entity:AddTransform()
        visual.entity:AddAnimState()
        visual.entity:SetCanSleep(false)
        visual:AddTag("FX")
        visual:AddTag("NOCLICK")
        visual.persists = false
        visual:ListenForEvent("animover", function(self)
            if self._pc_pooled then return end
            if self._pc_done then self._pc_done(self) else recycle(self) end
        end)
        visual:ListenForEvent("onremove", function(self)
            cancel(self, "_pc_recycle_task")
            cancel(self, "_pc_orbit_fade_task")
            if self._pc_release then self._pc_release() self._pc_release = nil end
        end)
    end
    visual._pc_pooled, visual._pc_release = nil, release
    visual:Show()
    visual.entity:SetParent(opts.parent and opts.parent.entity or nil)
    visual.Transform:SetTwoFaced()
    visual.Transform:SetPosition(opts.x or 0, opts.y or 0, opts.z or 0)
    local scale = opts.scale or 1
    visual.Transform:SetScale(scale, scale, scale)
    visual.Transform:SetRotation(opts.rotation or 0)
    local anim = visual.AnimState
    if anim.Resume then anim:Resume() end
    anim:SetDeltaTimeMultiplier(1)
    anim:SetScale(1, 1)
    anim:SetMultColour(1, 1, 1, opts.alpha or 1)
    anim:SetAddColour(0, 0, 0, 0)
    anim:ClearBloomEffectHandle()
    anim:SetLightOverride(0)
    anim:SetOrientation(opts.ground and ANIM_ORIENTATION.OnGround or ANIM_ORIENTATION.Default)
    anim:SetLayer(opts.ground and LAYER_BACKGROUND or LAYER_WORLD)
    anim:SetSortOrder(opts.ground and 3 or 0)
    anim:SetFinalOffset(opts.ground and 0 or 2)
    anim:SetBuild(build)
    if opts.bloom then bloom(anim, .45) end
    -- Local client state must switch bank and clip atomically, including reuse.
    anim:SetBankAndPlayAnimation(bank, clip, opts.loop == true)
    visual._pc_recycle_task = visual:DoTaskInTime(opts.lifetime or 6, recycle)
    return visual
end

local function parentScale(inst, owner, scale)
    local sx, sy, sz = 1, 1, 1
    if owner and owner.Transform and owner.Transform.GetScale then sx, sy, sz = owner.Transform:GetScale() end
    inst.Transform:SetScale(scale / math.max(.01, math.abs(sx)),
        scale / math.max(.01, math.abs(sy)), scale / math.max(.01, math.abs(sz)))
end

local function ghostFacing(inst, facings)
    if facings == 6 and inst.Transform.SetSixFaced then inst.Transform:SetSixFaced()
    elseif facings == 4 then inst.Transform:SetFourFaced()
    else inst.Transform:SetTwoFaced() end
end

local function smooth(t)
    t = math.max(0, math.min(1, t))
    return t*t*(3-2*t)
end

local function softAlpha(inst, opacity)
    inst._pc_render_alpha = opacity
    if not inst._pc_soft_duration then
        inst.AnimState:SetMultColour(1, 1, 1, opacity)
        return
    end
    local duration = inst._pc_soft_duration:value()
    if duration <= 0 then inst.AnimState:SetMultColour(1, 1, 1, 0) return end
    if inst._pc_alpha_started then return end
    inst._pc_alpha_started = GetTime()
    local rise = inst._pc_kind == "slash" and .025 or inst._pc_kind == "ritual" and .2 or .08
    local fade = inst._pc_kind == "slash" and .18 or inst._pc_kind == "ritual" and .4 or .22
    local function update()
        local age = inst.AnimState.GetCurrentAnimationTime and inst.AnimState:GetCurrentAnimationTime()
            or GetTime() - inst._pc_alpha_started
        local alpha = smooth(age/rise)*(1-smooth((age-duration+fade)/fade))
        inst.AnimState:SetMultColour(1, 1, 1, inst._pc_render_alpha*alpha)
        if age >= duration then cancel(inst, "_pc_alpha_task") end
    end
    update()
    inst._pc_alpha_task = inst:DoPeriodicTask(FRAMES or 1/30, update)
end

local function pulseLight(inst, duration, intensity, radius, rise)
    if not renders() then return end
    local colour = colours[inst._pc_tint:value()] or { 1, .9, .65 }
    inst.Light:SetColour(unpack(colour))
    if inst._pc_light_started then return end
    inst._pc_light_release = budget.Acquire("light", duration)
    if not inst._pc_light_release then inst.Light:Enable(false) return end
    inst._pc_light_started = GetTime()
    rise = rise or .12
    local function update()
        local age = math.max(0, GetTime() - inst._pc_light_started)
        local energy = smooth(age/rise)*(1-smooth((age-rise)/(duration-rise)))
        inst.Light:SetIntensity(intensity * energy)
        inst.Light:SetRadius(radius * energy)
        inst.Light:Enable(energy > 0)
        if age >= duration then
            cancel(inst, "_pc_light_task")
            inst._pc_light_release()
            inst._pc_light_release = nil
        end
    end
    update()
    inst._pc_light_task = inst:DoPeriodicTask(FRAMES or 1/30, update)
end

local function fadeLight(inst)
    if inst._pc_lit and not inst._pc_lit:value() then return end
    local length = inst._pc_soft_duration:value()
    if length <= 0 then return end
    pulseLight(inst, math.min(length, 1.17), .52, 2.6)
end

local function depthLight(inst)
    if not renders() then return end
    if inst._pc_lit and not inst._pc_lit:value() then return end
    if inst._pc_link and inst._pc_link:value() then inst.Light:Enable(false) return end
    if inst._pc_kind == "ritual" then
        local length = inst._pc_soft_duration:value()
        if length <= 0 then return end
        local duration = math.min(length, 2.8)
        pulseLight(inst, duration, .55, length > 3 and 2.6 or 3, duration*.43)
    else pulseLight(inst, .95, .48, 2.2) end
end

local function renderDirty(inst)
    if not renders() then return end
    local anim = inst.AnimState
    if inst._pc_bloom:value() then bloom(anim, inst._pc_kind == "ritual" and .50 or .52)
    else anim:ClearBloomEffectHandle() anim:SetLightOverride(0) end
    local alpha = inst._pc_opacity:value()
    softAlpha(inst, alpha * (inst._pc_preview and inst._pc_preview:value() and .24 or 1))
    if inst._pc_kind ~= "ground" then
        anim:SetOrientation(inst._pc_plane:value() and ANIM_ORIENTATION.OnGround or ANIM_ORIENTATION.Default)
    end
    if inst.Light then
        if not inst._pc_lit:value() then
            cancel(inst, "_pc_light_task")
            inst.Light:Enable(false)
            if inst._pc_light_release then inst._pc_light_release() inst._pc_light_release = nil end
            inst._pc_light_started = nil
        elseif inst._pc_kind == "glow" then fadeLight(inst)
        else depthLight(inst) end
    end
end

local function ghostDirty(inst)
    if not renders() or inst._pc_ghost_frame:value() == 0 then return end
    local clip = inst._pc_ghost_clip:value()
    if clip == "" then return end
    if not inst.AnimState:IsCurrentAnimation(clip) then
        -- Net fields can arrive before the native bank/build/animation snapshot.
        cancel(inst, "_pc_initial_task")
        inst._pc_initial_task = inst:DoTaskInTime(0, ghostDirty)
        return
    end
    ghostFacing(inst, inst._pc_ghost_facings:value())
    inst.AnimState:SetFrame(inst._pc_ghost_frame:value() - 1)
    if inst.AnimState.Pause then inst.AnimState:Pause() end
    if inst._pc_ghost_started then return end
    inst._pc_ghost_started = GetTime()
    local function update()
        local colour = colours[inst._pc_tint:value()] or { .75, .82, .95 }
        local remaining = math.max(0, 1 - (GetTime() - inst._pc_ghost_started) / .22)
        inst.AnimState:SetMultColour(colour[1], colour[2], colour[3], .42 * remaining)
        if remaining == 0 then cancel(inst, "_pc_ghost_task") end
    end
    update()
    inst._pc_ghost_task = inst:DoPeriodicTask(FRAMES or 1/30, update)
end

local function cleanup(inst)
    detach(inst)
    if inst._pc_visual then recycle(inst._pc_visual) end
    inst._pc_visual = nil
    for _, release in ipairs({ inst._pc_scatter_release or false, inst._pc_light_release or false,
        inst._pc_connector_release or false }) do if release then release() end end
    if inst._pc_target then
        for _, event in ipairs(owner_events) do
            inst:RemoveEventCallback(event, inst._pc_target_cleanup, inst._pc_target)
        end
    end
    if inst._pc_status_target and inst._pc_status_target._pc_status_fx then
        local active = inst._pc_status_target._pc_status_fx
        if active[inst._pc_status_key] == inst then active[inst._pc_status_key] = nil end
    end
    for _, key in ipairs({ "_pc_timeout", "_pc_autofinish", "_pc_pst_timeout", "_pc_light_task",
        "_pc_ghost_task", "_pc_initial_task", "_pc_flight_task", "_pc_alpha_task", "_pc_visual_task",
        "_pc_trail_task", "_pc_link_task", "_pc_status_task" }) do cancel(inst, key) end
end

local function placeFX(inst, opts)
    if not bindOwner(inst, opts.attach or opts.owner) then return false end
    local x, y, z = inst.Transform:GetWorldPosition()
    if opts.attach then
        if not opts.attach.entity then return false end
        inst.entity:SetParent(opts.attach.entity)
        inst.Transform:SetPosition(0, 0, 0)
        inst._pc_attached, inst._pc_y_offset = true, 0
    else
        if inst._pc_attached then
            inst.entity:SetParent(nil)
            inst._pc_attached = nil
        end
        local offset = bounded(opts.y_offset, 0, -2, 4)
        inst.Transform:SetPosition(x, inst._pc_kind == "ground" and 0 or y - (inst._pc_y_offset or 0) + offset, z)
        inst._pc_y_offset = offset
    end
    local scale = bounded(opts.scale, 1, .1, opts.telegraph and 8 or 3)
    parentScale(inst, opts.attach, scale)
    inst.Transform:SetRotation(bounded(opts.rotation, 0, -36000, 36000))
    if inst.AnimState then inst.AnimState:SetScale(opts.flip and -1 or 1, 1) end
    return true
end

local function serverLifecycle(inst)
    inst:ListenForEvent("animover", function(self)
        if self._pc_phase == "pre" then
            self._pc_phase = "loop"
            self.AnimState:PlayAnimation(self._pc_loop_clip, true)
        elseif self._pc_phase ~= "loop" and self._pc_phase ~= "ghost" then self:Remove() end
    end)
    inst._pc_timeout = inst:DoTaskInTime(2.5, inst.Remove)
    function inst:FinishFX(pst_clip)
        if not self._pc_loop or self._pc_phase == "pst" or (pst_clip and pst_clip ~= self._pc_pst) then
            return false
        end
        cancel(self, "_pc_autofinish")
        self._pc_phase = "pst"
        self.AnimState:PlayAnimation(self._pc_pst, false)
        self._pc_pst_timeout = self:DoTaskInTime(.7, self.Remove)
        return true
    end
end

local function configure(inst, bank, build, clip, opts, prefix)
    opts = opts or {}
    local looping = opts.loop == true
    if looping and (not prefix or (clip ~= prefix .. "_pre" and clip ~= prefix .. "_loop")) then
        return false
    end
    for _, key in ipairs({ "_pc_timeout", "_pc_autofinish", "_pc_pst_timeout" }) do cancel(inst, key) end
    inst._pc_loop = looping
    inst._pc_phase = looping and (clip == prefix .. "_pre" and "pre" or "loop") or "one"
    inst._pc_loop_clip, inst._pc_pst = prefix and prefix .. "_loop", prefix and prefix .. "_pst"
    inst.AnimState:SetBank(bank)
    inst.AnimState:SetBuild(build)
    inst.AnimState:PlayAnimation(clip, inst._pc_phase == "loop")
    if not placeFX(inst, opts) then return false end
    local length = bank == "pc_fx_ritual" and ritual_lengths[clip] or glow_lengths[bank]
    if inst._pc_soft_duration then
        cancel(inst, "_pc_alpha_task")
        inst._pc_alpha_started = nil
        inst._pc_soft_duration:set(length)
    end
    inst._pc_bloom:set(opts.bloom == true)
    inst._pc_lit:set(opts.light ~= false and opts.bloom == true)
    inst._pc_plane:set(opts.directional == true)
    inst._pc_opacity:set(bounded(opts.alpha, 1, 0, 1))
    renderDirty(inst)
    inst._pc_timeout = inst:DoTaskInTime(looping and 6 or (length or 2.4)+.1, inst.Remove)
    if looping then
        inst._pc_autofinish = inst:DoTaskInTime(bounded(opts.duration, 5.4, .3, 5.4),
            function() inst:FinishFX() end)
    end
    return true
end

local projectileDirty
local function base(kind)
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst._pc_kind = kind
    local anim = inst.AnimState
    -- All render controls exist before pristine and apply on remote clients too.
    inst._pc_bloom = net_bool(inst.GUID, "pc_fx.bloom", "_pc_render_dirty")
    inst._pc_lit = net_bool(inst.GUID, "pc_fx.lit", "_pc_render_dirty")
    inst._pc_plane = net_bool(inst.GUID, "pc_fx.plane", "_pc_render_dirty")
    inst._pc_opacity = net_float(inst.GUID, "pc_fx.opacity", "_pc_render_dirty")
    if kind == "glow" or kind == "slash" or kind == "ritual" then
        inst._pc_soft_duration = net_float(inst.GUID, "pc_fx.soft_duration", "_pc_render_dirty")
        anim:SetMultColour(1, 1, 1, 0)
    end
    inst:ListenForEvent("_pc_render_dirty", renderDirty)
    anim:ClearBloomEffectHandle()
    anim:SetLightOverride(0)
    if kind == "ground" then
        inst._pc_preview = net_bool(inst.GUID, "pc_fx_ground.preview", "_pc_render_dirty")
        anim:SetOrientation(ANIM_ORIENTATION.OnGround)
        anim:SetLayer(LAYER_BACKGROUND)
        anim:SetSortOrder(3)
        anim:SetBank("pc_fx_ground")
        anim:SetBuild("pc_fx_ground")
        anim:PlayAnimation("shock", false)
    elseif kind == "glow" then
        inst.entity:AddLight()
        inst.Light:SetRadius(0)
        inst.Light:SetIntensity(0)
        inst.Light:SetFalloff(.65)
        inst.Light:SetColour(unpack(colours[1]))
        inst.Light:Enable(false)
        if inst.Light.EnableClientModulation then inst.Light:EnableClientModulation(true) end
        anim:SetFinalOffset(2)
        anim:SetBank("pc_fx_fire")
        anim:SetBuild("pc_fx_fire")
        anim:PlayAnimation("burst", false)
        inst._pc_tint = net_tinybyte(inst.GUID, "pc_fx_glow.tint", "_pc_tint_dirty")
        inst:ListenForEvent("_pc_tint_dirty", renderDirty)
    elseif kind == "projectile" or kind == "ritual" then
        local projectile = kind == "projectile"
        inst.Transform:SetTwoFaced()
        inst.entity:AddSoundEmitter()
        inst.entity:AddLight()
        inst.Light:SetRadius(projectile and 2.2 or 0)
        inst.Light:SetIntensity(0)
        inst.Light:SetFalloff(.65)
        inst.Light:SetColour(1, .9, .65)
        inst.Light:Enable(false)
        if inst.Light.EnableClientModulation then inst.Light:EnableClientModulation(true) end
        anim:SetFinalOffset(3)
        local bank = projectile and "pc_fx_proj" or "pc_fx_ritual"
        anim:SetBank(bank)
        anim:SetBuild(bank)
        anim:PlayAnimation(projectile and "flight" or "burst", projectile)
        inst._pc_tint = net_tinybyte(inst.GUID, "pc_fx_depth.tint", "_pc_tint_dirty")
        if projectile then
            inst._pc_link = net_bool(inst.GUID, "pc_fx_proj.link", "_pc_projectile_dirty")
            inst._pc_endx = net_float(inst.GUID, "pc_fx_proj.endx", "_pc_projectile_dirty")
            inst._pc_endy = net_float(inst.GUID, "pc_fx_proj.endy", "_pc_projectile_dirty")
            inst._pc_endz = net_float(inst.GUID, "pc_fx_proj.endz", "_pc_projectile_dirty")
            inst:ListenForEvent("_pc_projectile_dirty", projectileDirty)
            if renders() then inst._pc_trail_task = inst:DoPeriodicTask(FRAMES or 1/30, projectileDirty) end
        end
        inst:ListenForEvent("_pc_tint_dirty", renderDirty)
    else
        inst.Transform:SetTwoFaced()
        if kind == "ghost" then bloom(anim, .60) end
        anim:SetFinalOffset(3)
        if kind ~= "ghost" then
            anim:SetBank("pc_fx_slash")
            anim:SetBuild("pc_fx_slash")
            anim:PlayAnimation("burst", false)
        end
        if kind == "ghost" then
            anim:SetMultColour(.75, .82, .95, .42)
            inst._pc_tint = net_tinybyte(inst.GUID, "pc_fx_ghost.tint", "_pc_ghost_dirty")
            inst._pc_ghost_facings = net_tinybyte(inst.GUID, "pc_fx_ghost.facings", "_pc_ghost_dirty")
            inst._pc_ghost_clip = net_string(inst.GUID, "pc_fx_ghost.clip", "_pc_ghost_dirty")
            -- Zero is unconfigured; frame zero is transmitted as one.
            inst._pc_ghost_frame = net_ushortint(inst.GUID, "pc_fx_ghost.frame", "_pc_ghost_dirty")
            inst:ListenForEvent("_pc_ghost_dirty", ghostDirty)
            if renders() then inst._pc_initial_task = inst:DoTaskInTime(0, ghostDirty) end
        end
    end
    inst:ListenForEvent("onremove", cleanup)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end
    serverLifecycle(inst)
    return inst
end

local function groundFn()
    local inst = base("ground")
    if not TheWorld.ismastersim then return inst end
    function inst:ConfigureFX(build, clip, opts)
        if not ground_builds[build] or not ground_clips[clip] then return false end
        self._pc_preview:set(opts and opts.telegraph == true or false)
        return configure(self, "pc_fx_ground", build, clip, opts, "rune")
    end
    return inst
end

local function glowFn()
    local inst = base("glow")
    if not TheWorld.ismastersim then return inst end
    function inst:ConfigureFX(bank, build, clip, opts)
        if not glow_builds[build] or bank ~= build or clip ~= "burst" then return false end
        if not configure(self, bank, build, clip, opts) then return false end
        local element = opts and (opts.element or opts.faction) or build:sub(7)
        self._pc_tint:set(tint_ids[element] or 1)
        fadeLight(self)
        return true
    end
    return inst
end

local function slashFn()
    local inst = base("slash")
    if not TheWorld.ismastersim then return inst end
    function inst:ConfigureFX(build, clip, opts)
        if not slash_builds[build] or clip ~= "burst" then return false end
        return configure(self, "pc_fx_slash", build, clip, opts)
    end
    return inst
end

local scatter_lengths = { burst1 = 1.1, burst2 = .95, fall = 2, fountain = .9, vortex = 1.5,
    orbit_pre = .4, orbit_loop = 2, orbit_pst = .6, work_chips = .7, work_chips_light = .7,
    work_shards = .8, soil_clods = .7, water_drop = .7, watering = .7, side_sparks = .3,
    handoff = .3, trail = .4, smoke_drift = 2.8, steam_drift = 2.4, snow_fall = 2, pollen = 2 }

local function scatterClip(clip, heading, directional)
    if not directional or not directional_clips[clip] then return clip end
    local a = math.rad(heading)
    local dx, dz = math.cos(a), -math.sin(a)
    local rx, rz, vx, vz = 1, 0, 0, 1
    if TheCamera and TheCamera.GetRightVec and TheCamera.GetDownVec then
        local right, down = TheCamera:GetRightVec(), TheCamera:GetDownVec()
        rx, rz, vx, vz = right.x, right.z, down.x, down.z
    end
    local pitch = (clip == "side_sparks" or clip == "trail") and .45 or 1
    local projected = math.atan2((dx*vx+dz*vz)*pitch, dx*rx+dz*rz)
    return clip .. "_d" .. tostring(math.floor(projected/(math.pi/4)+.5)%8)
end

local function scatterDirty(proxy)
    if not renders() or proxy._pc_visual_task then return end
    -- Coalesce the configuration snapshot before constructing one local visual.
    proxy._pc_visual_task = proxy:DoTaskInTime(0, function()
        proxy._pc_visual_task = nil
        local build, clip = proxy._pc_build:value(), proxy._pc_clip:value()
        if not scatter_builds[build] or not scatter_clips[clip] then return end
        local selected = scatterClip(clip, proxy._pc_heading:value(), proxy._pc_directional:value())
        local visual = proxy._pc_visual
        if clip == "orbit_pst" and visual and visual:IsValid()
            and visual.AnimState:IsCurrentAnimation("orbit_loop") then
            if visual._pc_orbit_fading then return end
            -- Keep the live orbit phase while exiting; restarting the authored
            -- pst from angle zero makes all motes teleport on cancellation.
            visual._pc_orbit_fading = GetTime()
            visual._pc_orbit_fade_task = visual:DoPeriodicTask(FRAMES or 1/30, function()
                local t = math.min(1, (GetTime()-visual._pc_orbit_fading)/.6)
                local a = (1-t*t*(3-2*t))*proxy._pc_opacity:value()
                visual.AnimState:SetMultColour(1, 1, 1, a)
                if t >= 1 then recycle(visual) end
            end)
            return
        end
        if not visual or not visual:IsValid() then
            visual = localVisual("pc_fx_scatter", build, selected, { parent = proxy })
            if not visual then return end
            visual._pc_proxy = proxy
            visual._pc_done = function()
                if proxy:IsValid() and proxy._pc_looping:value()
                    and visual.AnimState:IsCurrentAnimation("orbit_pre") then
                    visual.AnimState:SetBankAndPlayAnimation("pc_fx_scatter", "orbit_loop", true)
                else recycle(visual) end
            end
            proxy._pc_visual = visual
        end
        local anim = visual.AnimState
        -- The child uses camera-projected directional tracks; TwoFaced alone
        -- would silently reduce all eight attack bearings to a left/right flip.
        visual.Transform:SetRotation(0)
        anim:SetBuild(build)
        anim:SetScale(proxy._pc_flip:value() and -1 or 1, 1)
        if proxy._pc_bloom:value() then bloom(anim, .45)
        else
            anim:ClearBloomEffectHandle()
            anim:SetLightOverride(0)
        end
        local style = proxy._pc_style:value()
        anim:SetMultColour(style == 1 and .5 or style == 2 and .6 or 1,
            style == 1 and .38 or style == 2 and .8 or 1, style == 1 and .25 or style == 2 and .35 or 1,
            (style == 1 and .7 or style == 2 and .6 or 1)*proxy._pc_opacity:value())
        anim:SetAddColour(style == 3 and .08 or 0, style == 3 and .15 or 0, style == 3 and .2 or 0, 0)
        if selected ~= visual._pc_selected or not proxy._pc_looping:value() then
            anim:SetBankAndPlayAnimation("pc_fx_scatter", selected, proxy._pc_looping:value() and clip == "orbit_loop")
            visual._pc_selected = selected
        end
    end)
end

local function scatterFn()
    -- Only this small carrier replicates; its visible child has no Network.
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst.Transform:SetTwoFaced()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst._pc_kind = "scatter"
    local dirty = "_pc_scatter_dirty"
    inst._pc_build = net_string(inst.GUID, "pc_fx_scatter.build", dirty)
    inst._pc_clip = net_string(inst.GUID, "pc_fx_scatter.clip", dirty)
    inst._pc_looping = net_bool(inst.GUID, "pc_fx_scatter.looping", dirty)
    inst._pc_flip = net_bool(inst.GUID, "pc_fx_scatter.flip", dirty)
    inst._pc_bloom = net_bool(inst.GUID, "pc_fx_scatter.bloom", dirty)
    inst._pc_style = net_tinybyte(inst.GUID, "pc_fx_scatter.style", dirty)
    inst._pc_heading = net_float(inst.GUID, "pc_fx_scatter.heading", dirty)
    inst._pc_directional = net_bool(inst.GUID, "pc_fx_scatter.directional", dirty)
    inst._pc_opacity = net_float(inst.GUID, "pc_fx_scatter.opacity", dirty)
    if renders() then
        inst:ListenForEvent(dirty, scatterDirty)
        scatterDirty(inst)
    end
    inst:ListenForEvent("onremove", cleanup)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end
    inst._pc_timeout = inst:DoTaskInTime(2.5, inst.Remove)
    function inst:FinishFX(pst_clip)
        if not self._pc_loop or self._pc_phase == "pst" or (pst_clip and pst_clip ~= "orbit_pst") then
            return false
        end
        cancel(self, "_pc_autofinish")
        self._pc_phase = "pst"
        self._pc_clip:set("orbit_pst")
        scatterDirty(self)
        self._pc_pst_timeout = self:DoTaskInTime(.7, self.Remove)
        return true
    end
    function inst:ConfigureFX(build, clip, opts)
        opts = opts or {}
        local looping = opts.loop == true
        if not scatter_builds[build] or not scatter_clips[clip]
            or (looping and clip ~= "orbit_pre" and clip ~= "orbit_loop") then return false end
        if not self._pc_scatter_release then
            self._pc_scatter_release = budget.Acquire("scatter", looping and 6 or scatter_lengths[clip] + .25)
            if not self._pc_scatter_release then return false end
        end
        if not placeFX(self, opts) then return false end
        for _, key in ipairs({ "_pc_timeout", "_pc_autofinish", "_pc_pst_timeout" }) do cancel(self, key) end
        self._pc_loop, self._pc_phase = looping, looping and "loop" or "one"
        self._pc_build:set(build)
        self._pc_looping:set(looping)
        self._pc_flip:set(opts.flip == true)
        self._pc_bloom:set(opts.bloom == true)
        self._pc_heading:set(bounded(opts.rotation, 0, -36000, 36000))
        self._pc_directional:set(opts.directional == true)
        self._pc_opacity:set(bounded(opts.alpha, 1, 0, 1))
        -- Keep the proxy neutral so the local bearing does not get mirrored twice.
        self.Transform:SetRotation(0)
        self._pc_style:set(opts.style == "soil" and 1 or opts.style == "leaf" and 2 or opts.style == "lunar" and 3 or 0)
        self._pc_clip:set(clip)
        scatterDirty(self)
        self._pc_timeout = self:DoTaskInTime(looping and 6 or scatter_lengths[clip] + .25, self.Remove)
        if looping then
            self._pc_autofinish = self:DoTaskInTime(bounded(opts.duration, 5.4, .3, 5.4),
                function() self:FinishFX() end)
        end
        return true
    end
    return inst
end

local projectile_elements = { fire = true, ice = true, bolt = true, shadow = true, lunar = true }
local projectile_particles = { fire = "ember", ice = "frost", bolt = "spark",
    shadow = "shadow_wisp", lunar = "frost" }
local projectile_scatter = { fire = "trail", ice = "snow_fall", bolt = "side_sparks", shadow = "vortex", lunar = "pollen" }
local function validPosition(entity)
    return entity and entity.Transform and (not entity.IsValid or entity:IsValid())
end

local function awake(entity)
    return validPosition(entity) and not (entity.IsAsleep and entity:IsAsleep())
        and not (entity.IsInLimbo and entity:IsInLimbo())
        and not (entity.components and entity.components.health and entity.components.health:IsDead())
end

projectileDirty = function(inst)
    if not renders() then return end
    if inst._pc_link:value() then
        cancel(inst, "_pc_trail_task")
        inst.Light:Enable(false)
        if inst._pc_link_task or inst._pc_link_drawn then return end
        inst._pc_link_task = inst:DoTaskInTime(0, function()
            inst._pc_link_task = nil
            inst._pc_link_drawn = true
            local sx, sy, sz = inst.Transform:GetWorldPosition()
            local tx, ty, tz = inst._pc_endx:value(), inst._pc_endy:value(), inst._pc_endz:value()
            local dx, dz = tx-sx, tz-sz
            local distance = math.sqrt(dx*dx + dz*dz)
            local steps = math.max(2, math.min(10, math.ceil(distance/.6)))
            local element = ({ [1] = "fire", [2] = "ice", [3] = "bolt", [4] = "shadow", [5] = "lunar" })[inst._pc_tint:value()] or "bolt"
            local rotation = math.deg(math.atan2(-dz, dx))
            local cursor = 0
            inst._pc_link_task = inst:DoPeriodicTask(.02, function()
                cursor = cursor + 1
                local t = cursor/(steps+1)
                local bend = element == "bolt" and (cursor % 2 == 0 and .12 or -.12) or 0
                local x, z = sx+dx*t, sz+dz*t
                if distance > .01 then x, z = x-dz/distance*bend, z+dx/distance*bend end
                local visual = localVisual("pc_fx_scatter", "pc_fx_" .. (projectile_particles[element] or "spark"),
                    scatterClip("side_sparks", rotation, true), {
                    x = x, y = sy+(ty-sy)*t, z = z, scale = .2,
                    bloom = false, lifetime = .35, alpha = .5 })
                if cursor >= steps then cancel(inst, "_pc_link_task") end
            end, 0)
        end)
        return
    end
    local x, y, z = inst.Transform:GetWorldPosition()
    local last = inst._pc_trail_last
    inst._pc_trail_last = { x, y, z }
    if not last then return end
    local dx, dy, dz = x-last[1], y-last[2], z-last[3]
    local distance = math.sqrt(dx*dx + dy*dy + dz*dz)
    if distance < .04 or distance > 4 then return end
    local particle = ({ [1] = "ember", [2] = "frost", [3] = "spark", [4] = "shadow_wisp", [5] = "frost" })[inst._pc_tint:value()] or "spark"
    if inst._pc_trail_time and GetTime()-inst._pc_trail_time < .1 then return end
    inst._pc_trail_time = GetTime()
    local steps = 1
    for i = 1, steps do
        local t = i/steps
        localVisual("pc_fx_scatter", "pc_fx_" .. particle,
            scatterClip("trail", inst.Transform:GetRotation()+180, true), {
            x = last[1]+dx*t, y = last[2]+dy*t, z = last[3]+dz*t,
            scale = .45, bloom = false, lifetime = .42, alpha = .4 })
    end
end

local function projectileFn()
    local inst = base("projectile")
    if not TheWorld.ismastersim then return inst end
    cancel(inst, "_pc_timeout")
    inst._pc_timeout = inst:DoTaskInTime(.6, inst.Remove)
    function inst:ConfigureConnector(source, target, element, owner)
        if self._pc_launched or not validPosition(source) or not validPosition(target) then return false end
        self._pc_connector_release = budget.Acquire("connector", .4)
        if not self._pc_connector_release or not bindOwner(self, owner or source) then return false end
        self._pc_launched = true
        self._pc_opacity:set(0)
        self._pc_lit:set(false)
        self._pc_bloom:set(false)
        local x, y, z = source.Transform:GetWorldPosition()
        local tx, ty, tz = target.Transform:GetWorldPosition()
        self.Transform:SetPosition(x, y+.7, z)
        self.AnimState:SetMultColour(1, 1, 1, 0)
        self.Light:Enable(false)
        cancel(self, "_pc_light_task")
        if self._pc_light_release then self._pc_light_release() self._pc_light_release = nil end
        self._pc_tint:set(tint_ids[element] or 3)
        self._pc_endx:set(tx)
        self._pc_endy:set(ty+.55)
        self._pc_endz:set(tz)
        self._pc_link:set(true)
        projectileDirty(self)
        cancel(self, "_pc_timeout")
        self._pc_timeout = self:DoTaskInTime(.4, self.Remove)
        return true
    end
    function inst:Launch(attacker, target, opts)
        if self._pc_launched or not awake(attacker) or not awake(target) then return false end
        opts = opts or {}
        if not bindOwner(self, attacker) then return false end
        self._pc_launched = true
        self._pc_opacity:set(1)
        -- The short flight ends on contact; its impact owns the full light tail.
        self._pc_lit:set(false)
        self._pc_bloom:set(true)
        renderDirty(self)
        local element = projectile_elements[opts.element] and opts.element or nil
        local scale = bounded(opts.scale, .8, .2, 2)
        self._pc_tint:set(tint_ids[element] or 0)
        self.AnimState:SetBuild("pc_fx_proj" .. (element and "_" .. element or ""))
        self.Transform:SetScale(scale, scale, scale)
        depthLight(self)
        local sx, sy, sz = attacker.Transform:GetWorldPosition()
        local tx, ty, tz = target.Transform:GetWorldPosition()
        sy, ty = sy + 1, ty + .35
        local distance = math.sqrt((tx-sx)^2 + (tz-sz)^2)
        local duration = bounded(opts.duration, .18 + distance*.014, .18, .32)
        local start = GetTime()
        self._pc_target, self._pc_target_cleanup = target, function()
            if not self._pc_arrived then self:Remove() end
        end
        for _, event in ipairs(owner_events) do self:ListenForEvent(event, self._pc_target_cleanup, target) end
        self.Transform:SetPosition(sx, sy, sz)
        self.Transform:SetRotation(math.deg(math.atan2(sz-tz, tx-sx)))
        local function effect(prefab, build, clip, x, y, z, size)
            local fx = SpawnPrefab(prefab)
            if not fx then return end
            fx.Transform:SetPosition(x, y, z)
            local lit = prefab == "pc_fx_glow_fx" and element ~= nil
            local config = { scale = size, element = element, bloom = lit, light = lit,
                directional = prefab == "pc_fx_scatter_fx", rotation = self.Transform:GetRotation() }
            local ok
            if prefab == "pc_fx_glow_fx" then ok = fx:ConfigureFX(build, build, clip, config)
            else ok = fx:ConfigureFX(build, clip, config) end
            if not ok then fx:Remove() end
        end
        local function arrive()
            if self._pc_arrived then return end
            self._pc_arrived = true
            cancel(self, "_pc_flight_task")
            cancel(self, "_pc_timeout")
            if not awake(attacker) or not awake(target) then self:Remove() return end
            -- The callback settles damage once, before any successful-hit FX.
            if type(opts.on_arrive) == "function" and opts.on_arrive(self, target) == false then
                self:Remove()
                return
            end
            if not self:IsValid() then return end
            self.Transform:SetPosition(tx, ty, tz)
            local x, y, z = tx, ty, tz
            if validPosition(target) and type(opts.contact_position) == "function" then
                x, y, z = opts.contact_position(target)
            end
            effect("pc_fx_ground_fx", "pc_fx_ground" .. (element and "_" .. element or ""),
                "shock", tx, 0, tz, scale*.8)
            effect("pc_fx_glow_fx", element and "pc_fx_" .. element or "pc_fx_burst",
                "burst", x, y, z, scale)
            effect("pc_fx_scatter_fx", "pc_fx_" .. (projectile_particles[element] or "chips"),
                projectile_scatter[element] or "burst1", x, y, z, scale*.5)
            self:Remove()
        end
        local function advance()
            if not awake(target) then self:Remove() return end
            local t = math.min(1, math.max(0, (GetTime()-start)/duration))
            if validPosition(target) then
                tx, ty, tz = target.Transform:GetWorldPosition()
                ty = ty+.35
            end
            self.Transform:SetRotation(math.deg(math.atan2(sz-tz, tx-sx)))
            local x, y, z = sx+(tx-sx)*t, sy+(ty-sy)*t+.35*math.sin(math.pi*t), sz+(tz-sz)*t
            self.Transform:SetPosition(x, y, z)
            if t >= 1 then arrive() end
        end
        cancel(self, "_pc_timeout")
        self._pc_timeout = self:DoTaskInTime(duration+.2, arrive)
        self._pc_flight_task = self:DoPeriodicTask(FRAMES or 1/30, advance)
        return true
    end
    return inst
end

local function ritualFn()
    local inst = base("ritual")
    if not TheWorld.ismastersim then return inst end
    function inst:ConfigureFX(element, opts)
        opts = opts or {}
        local reskin = element == "shadow" or element == "lunar"
        local clip = opts.clip or "burst"
        if not ritual_clips[clip] then return false end
        self._pc_tint:set((clip == "evolve" or clip == "burst") and 0 or tint_ids[element] or 0)
        if not configure(self, "pc_fx_ritual", "pc_fx_ritual" .. (reskin and "_" .. element or ""),
            clip, opts) then return false end
        depthLight(self)
        return true
    end
    return inst
end

local function ghostFn()
    local inst = base("ghost")
    if not TheWorld.ismastersim then return inst end
    function inst:ConfigureGhost(source, opts)
        opts = opts or {}
        if not source or (source.IsValid and not source:IsValid()) or not source.Transform or not source.AnimState then
            return false
        end
        local anim = source.AnimState
        local appearance = source._pc_appearance or {}
        local bank = opts.bank or (anim.GetBankHash and anim:GetBankHash())
            or (anim.GetBank and anim:GetBank()) or appearance.build
        local build = opts.build or (anim.GetBuild and anim:GetBuild()) or appearance.build
        local clip = anim.GetCurrentAnimationName and anim:GetCurrentAnimationName()
        if type(clip) ~= "string" then
            clip = opts.clip or (source.sg and source.sg.statemem and source.sg.statemem.clip)
                or (source.sg and source.sg.currentstate and source.sg.currentstate.name)
        end
        if not bank or not build or type(clip) ~= "string" or clip == ""
            or (anim.IsCurrentAnimation and not anim:IsCurrentAnimation(clip)) then return false end
        local frame = anim.GetCurrentAnimationFrame and anim:GetCurrentAnimationFrame() or 0
        self.Transform:SetPosition(source.Transform:GetWorldPosition())
        self.Transform:SetRotation(source.Transform:GetRotation())
        local sx, sy, sz = source.Transform:GetScale()
        self.Transform:SetScale(math.abs(sx), math.abs(sy), math.abs(sz))
        if anim.GetScale and self.AnimState.SetScale then self.AnimState:SetScale(anim:GetScale()) end
        self.AnimState:SetBank(bank)
        self.AnimState:SetBuild(build)
        self.AnimState:PlayAnimation(clip, false)
        self.AnimState:SetFrame(frame)
        if self.AnimState.Pause then self.AnimState:Pause() end
        self._pc_phase = "ghost"
        local facings = opts.facings or (opts.fourfaced and 4) or 2
        facings = (facings == 4 or facings == 6) and facings or 2
        ghostFacing(self, facings)
        self._pc_ghost_facings:set(facings)
        self._pc_tint:set(tint_ids[opts.element or opts.faction or appearance.faction] or 0)
        self._pc_ghost_clip:set(clip)
        self._pc_ghost_frame:set(math.floor(bounded(frame, 0, 0, 65534)) + 1)
        ghostDirty(self)
        cancel(self, "_pc_timeout")
        self._pc_timeout = self:DoTaskInTime(.22, self.Remove)
        return bindOwner(self, opts.owner or source)
    end
    return inst
end

local status_ids = { slow = 1, shred = 2, armor_shred = 2, mark = 3, regen = 4, heal_hot = 4 }
local status_keys = { "slow", "shred", "mark", "regen" }
local function statusDirty(inst)
    if not renders() then return end
    local kind = inst._pc_status_kind:value()
    if kind == 0 then return end
    local visual = inst._pc_visual
    if visual and inst._pc_visual_kind == kind then return end
    if visual then recycle(visual) end
    local ground = kind == 2 or kind == 3
    local build = kind == 1 and "pc_fx_frost" or kind == 2 and "pc_fx_ground_shadow"
        or kind == 3 and "pc_fx_ground_lunar" or "pc_fx_petal"
    visual = localVisual(ground and "pc_fx_ground" or "pc_fx_scatter", build,
        ground and "rune_loop" or kind == 1 and "snow_fall" or "pollen", {
            parent = inst, scale = ground and .65 or .35, ground = ground,
            loop = true, bloom = false, lifetime = 3600 })
    if not visual then return end
    visual._pc_proxy = inst
    inst._pc_visual, inst._pc_visual_kind = visual, kind
    if kind == 2 then
        visual.AnimState:SetMultColour(1, .65, .3, .48)
        visual.AnimState:SetAddColour(.15, .08, 0, 0)
    else visual.AnimState:SetMultColour(1, 1, 1, kind == 4 and .3 or .4) end
end

local function statusFn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst._pc_status_kind = net_tinybyte(inst.GUID, "pc_fx_status.kind", "_pc_status_dirty")
    if renders() then
        inst:ListenForEvent("_pc_status_dirty", statusDirty)
        -- Also retries if the local visual allowance was full on arrival.
        inst._pc_status_task = inst:DoPeriodicTask(.25, statusDirty)
    end
    inst:ListenForEvent("onremove", cleanup)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end
    inst._pc_timeout = inst:DoTaskInTime(.5, inst.Remove)
    function inst:Refresh(duration)
        if not awake(self._pc_status_target) or type(duration) ~= "number" or duration <= 0 then return false end
        cancel(self, "_pc_timeout")
        self._pc_timeout = self:DoTaskInTime(duration, self.Remove)
        parentScale(self, self._pc_status_target, 1)
        return true
    end
    function inst:Attach(target, kind, duration)
        local id = status_ids[kind]
        if not id or not awake(target) or type(duration) ~= "number" or duration <= 0 then return false end
        local key = status_keys[id]
        if self._pc_status_target then
            return self._pc_status_target == target and self._pc_status_key == key and self:Refresh(duration)
        end
        target._pc_status_fx = target._pc_status_fx or {}
        local old = target._pc_status_fx[key]
        if old and old:IsValid() and old ~= self then
            old:Refresh(duration)
            self:Remove()
            return true
        end
        if not bindOwner(self, target) then return false end
        self._pc_status_target, self._pc_status_key = target, key
        target._pc_status_fx[key] = self
        self.entity:SetParent(target.entity)
        self.Transform:SetPosition(0, 0, 0)
        self._pc_status_kind:set(id)
        statusDirty(self)
        if not self:Refresh(duration) then return false end
        self._pc_scale_task = self:DoPeriodicTask(.25, function()
            if awake(target) then parentScale(self, target, 1) else self:Remove() end
        end)
        return true
    end
    inst:ListenForEvent("onremove", function() cancel(inst, "_pc_scale_task") end)
    return inst
end

return Prefab("pc_fx_ground_fx", groundFn, assets),
    Prefab("pc_fx_glow_fx", glowFn, assets),
    Prefab("pc_fx_slash_fx", slashFn, assets),
    Prefab("pc_fx_scatter_fx", scatterFn, assets),
    Prefab("pc_fx_afterimage", ghostFn, assets),
    Prefab("pc_fx_projectile", projectileFn, assets,
        { "pc_fx_ground_fx", "pc_fx_glow_fx", "pc_fx_scatter_fx" }),
    Prefab("pc_fx_ritual", ritualFn, assets),
    Prefab("pc_fx_status", statusFn, assets)
