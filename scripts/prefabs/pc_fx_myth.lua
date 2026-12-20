-- Native replicated presentation. Render setup belongs before SetPristine.
local assets = {}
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
for _, name in ipairs({ "chips", "shards", "petal", "ember", "frost", "splash", "shadow_wisp", "spark" }) do
    scatter_builds["pc_fx_" .. name] = true
end
local ground_clips = { shock = true, rune_pre = true, rune_loop = true, rune_pst = true }
local scatter_clips = { burst1 = true, burst2 = true, fall = true, fountain = true, vortex = true,
    orbit_pre = true, orbit_loop = true, orbit_pst = true }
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

local function ghostFacing(inst, facings)
    if facings == 6 and inst.Transform.SetSixFaced then inst.Transform:SetSixFaced()
    elseif facings == 4 then inst.Transform:SetFourFaced()
    else inst.Transform:SetTwoFaced() end
end

local function pulseLight(inst, duration, intensity, radius)
    if not renders() then return end
    local colour = colours[inst._pc_tint:value()] or { 1, .9, .65 }
    inst.Light:SetColour(unpack(colour))
    if inst._pc_light_started then return end
    inst._pc_light_started = GetTime()
    local rise = 2 * (FRAMES or 1/30)
    local function update()
        local age = math.max(0, GetTime() - inst._pc_light_started)
        local energy
        if age < rise then
            energy = 1 - (1 - age/rise)^3
        else
            energy = math.max(0, 1 - (age-rise)/(duration-rise))^3
        end
        inst.Light:SetIntensity(intensity * energy)
        inst.Light:SetRadius(radius * math.sqrt(energy))
        inst.Light:Enable(energy > 0)
        if age >= duration then cancel(inst, "_pc_light_task") end
    end
    update()
    inst._pc_light_task = inst:DoPeriodicTask(FRAMES or 1/30, update)
end

local function fadeLight(inst)
    pulseLight(inst, .4, .82, 3.4)
end

local function depthLight(inst)
    if not renders() then return end
    if inst._pc_kind == "ritual" then pulseLight(inst, .55, .9, 4.2)
    else inst.Light:SetColour(unpack(colours[inst._pc_tint:value()] or { 1, .9, .65 })) end
end

local function tailFade(inst)
    if not renders() then return end
    local anim = inst.AnimState
    if not anim.GetCurrentAnimationTime or not anim.GetCurrentAnimationLength then return end
    local function update()
        -- Native clip time follows replicated pre/loop/pst changes on every client.
        local length = anim:GetCurrentAnimationLength()
        local alpha = 1
        if length > 0 and not anim:IsCurrentAnimation("rune_pre") and not anim:IsCurrentAnimation("rune_loop") then
            local duration = math.min(length, inst._pc_kind == "ritual" and .65 or 2.5)
            local tail = math.min(.22, duration*.45)
            local t = math.max(0, math.min(1, (anim:GetCurrentAnimationTime()-duration+tail)/tail))
            alpha = 1 - t*t*(3-2*t)
        end
        anim:SetMultColour(1, 1, 1, alpha)
    end
    update()
    inst._pc_alpha_task = inst:DoPeriodicTask(FRAMES or 1/30, update)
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
    if inst._pc_visual and inst._pc_visual:IsValid() then inst._pc_visual:Remove() end
    inst._pc_visual = nil
    for _, key in ipairs({ "_pc_timeout", "_pc_autofinish", "_pc_pst_timeout", "_pc_light_task",
        "_pc_ghost_task", "_pc_initial_task", "_pc_flight_task", "_pc_alpha_task", "_pc_visual_task" }) do cancel(inst, key) end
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
    local scale = bounded(opts.scale, 1, .1, 3)
    inst.Transform:SetScale(scale, scale, scale)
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
        self._pc_pst_timeout = self:DoTaskInTime(.5, self.Remove)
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
    inst._pc_timeout = inst:DoTaskInTime(looping and 6 or 2.5, inst.Remove)
    if looping then
        inst._pc_autofinish = inst:DoTaskInTime(bounded(opts.duration, 5.4, .3, 5.4),
            function() inst:FinishFX() end)
    end
    return true
end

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
    if kind == "ground" then
        anim:SetOrientation(ANIM_ORIENTATION.OnGround)
        anim:SetLayer(LAYER_BACKGROUND)
        anim:SetSortOrder(3)
        bloom(anim, .85)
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
        bloom(anim, .95)
        anim:SetFinalOffset(2)
        anim:SetBank("pc_fx_fire")
        anim:SetBuild("pc_fx_fire")
        anim:PlayAnimation("burst", false)
        inst._pc_tint = net_tinybyte(inst.GUID, "pc_fx_glow.tint", "_pc_tint_dirty")
        inst:ListenForEvent("_pc_tint_dirty", fadeLight)
        if renders() then inst._pc_initial_task = inst:DoTaskInTime(0, fadeLight) end
    elseif kind == "projectile" or kind == "ritual" then
        local projectile = kind == "projectile"
        inst.Transform:SetTwoFaced()
        inst.entity:AddSoundEmitter()
        inst.entity:AddLight()
        inst.Light:SetRadius(projectile and 2.2 or 0)
        inst.Light:SetIntensity(projectile and .72 or 0)
        inst.Light:SetFalloff(.65)
        inst.Light:SetColour(1, .9, .65)
        inst.Light:Enable(projectile)
        if inst.Light.EnableClientModulation then inst.Light:EnableClientModulation(true) end
        bloom(anim, projectile and .95 or 1)
        anim:SetFinalOffset(3)
        local bank = projectile and "pc_fx_proj" or "pc_fx_ritual"
        anim:SetBank(bank)
        anim:SetBuild(bank)
        anim:PlayAnimation(projectile and "flight" or "burst", projectile)
        inst._pc_tint = net_tinybyte(inst.GUID, "pc_fx_depth.tint", "_pc_tint_dirty")
        inst:ListenForEvent("_pc_tint_dirty", depthLight)
        if renders() then inst._pc_initial_task = inst:DoTaskInTime(0, depthLight) end
    else
        inst.Transform:SetTwoFaced()
        bloom(anim, kind == "ghost" and .60 or .75)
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
    if kind == "ground" or kind == "ritual" then tailFade(inst) end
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

local scatter_lengths = { burst1 = .6, burst2 = .6, fall = .7, fountain = .7, vortex = .8,
    orbit_pre = .3, orbit_loop = 1, orbit_pst = .3 }

local function scatterDirty(proxy)
    if not renders() or proxy._pc_visual_task then return end
    -- Coalesce the configuration snapshot before constructing one local visual.
    proxy._pc_visual_task = proxy:DoTaskInTime(0, function()
        proxy._pc_visual_task = nil
        local build, clip = proxy._pc_build:value(), proxy._pc_clip:value()
        if not scatter_builds[build] or not scatter_clips[clip] then return end
        local visual = proxy._pc_visual
        if not visual or not visual:IsValid() then
            visual = CreateEntity()
            visual.entity:AddTransform()
            visual.entity:AddAnimState()
            visual.entity:SetCanSleep(false)
            visual:AddTag("FX")
            visual:AddTag("NOCLICK")
            visual.persists = false
            visual.entity:SetParent(proxy.entity)
            visual.Transform:SetPosition(0, 0, 0)
            visual.Transform:SetTwoFaced()
            visual.AnimState:SetBank("pc_fx_scatter")
            visual.AnimState:SetFinalOffset(2)
            visual:ListenForEvent("animover", function()
                if proxy:IsValid() and proxy._pc_looping:value()
                    and visual.AnimState:IsCurrentAnimation("orbit_pre") then
                    visual.AnimState:PlayAnimation("orbit_loop", true)
                else visual:Remove() end
            end)
            visual:DoTaskInTime(6, visual.Remove)
            proxy._pc_visual = visual
        end
        local anim = visual.AnimState
        anim:SetBuild(build)
        anim:SetScale(proxy._pc_flip:value() and -1 or 1, 1)
        if proxy._pc_bloom:value() then bloom(anim, .65)
        else
            anim:ClearBloomEffectHandle()
            anim:SetLightOverride(.45)
        end
        anim:PlayAnimation(clip, proxy._pc_looping:value() and clip == "orbit_loop")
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
        self._pc_pst_timeout = self:DoTaskInTime(.5, self.Remove)
        return true
    end
    function inst:ConfigureFX(build, clip, opts)
        opts = opts or {}
        local looping = opts.loop == true
        if not scatter_builds[build] or not scatter_clips[clip]
            or (looping and clip ~= "orbit_pre" and clip ~= "orbit_loop") then return false end
        if not placeFX(self, opts) then return false end
        for _, key in ipairs({ "_pc_timeout", "_pc_autofinish", "_pc_pst_timeout" }) do cancel(self, key) end
        self._pc_loop, self._pc_phase = looping, looping and "loop" or "one"
        self._pc_build:set(build)
        self._pc_looping:set(looping)
        self._pc_flip:set(opts.flip == true)
        self._pc_bloom:set(opts.bloom == true)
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
local projectile_scatter = { fire = "fountain", ice = "burst2", bolt = "burst2", shadow = "vortex", lunar = "burst2" }
local function validPosition(entity)
    return entity and entity.Transform and (not entity.IsValid or entity:IsValid())
end

local function projectileFn()
    local inst = base("projectile")
    if not TheWorld.ismastersim then return inst end
    cancel(inst, "_pc_timeout")
    inst._pc_timeout = inst:DoTaskInTime(.6, inst.Remove)
    function inst:Launch(attacker, target, opts)
        if self._pc_launched or not validPosition(attacker) or not validPosition(target) then return false end
        opts = opts or {}
        if not bindOwner(self, attacker) then return false end
        self._pc_launched = true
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
        local start, trails = GetTime(), 0
        self.Transform:SetPosition(sx, sy, sz)
        self.Transform:SetRotation(math.deg(math.atan2(sz-tz, tx-sx)))
        local function effect(prefab, build, clip, x, y, z, size)
            local fx = SpawnPrefab(prefab)
            if not fx then return end
            fx.Transform:SetPosition(x, y, z)
            local config = { scale = size, element = element,
                rotation = prefab == "pc_fx_scatter_fx" and self.Transform:GetRotation() or 0 }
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
            if type(opts.on_arrive) == "function" then opts.on_arrive(self, target) end
            self:Remove()
        end
        local function advance()
            local t = math.min(1, math.max(0, (GetTime()-start)/duration))
            if validPosition(target) then
                tx, ty, tz = target.Transform:GetWorldPosition()
                ty = ty+.35
            end
            self.Transform:SetRotation(math.deg(math.atan2(sz-tz, tx-sx)))
            local x, y, z = sx+(tx-sx)*t, sy+(ty-sy)*t+.35*math.sin(math.pi*t), sz+(tz-sz)*t
            self.Transform:SetPosition(x, y, z)
            if trails < 2 and t >= (trails+1)/3 then
                trails = trails+1
                effect("pc_fx_scatter_fx", "pc_fx_" .. (projectile_particles[element] or "chips"),
                    "fountain", x, y, z, scale*.13)
            end
            if t >= 1 then arrive() end
        end
        cancel(self, "_pc_timeout")
        self._pc_timeout = self:DoTaskInTime(.6, arrive)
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
        if not configure(self, "pc_fx_ritual", "pc_fx_ritual" .. (reskin and "_" .. element or ""),
            "burst", opts) then return false end
        self._pc_tint:set(tint_ids[element] or 0)
        depthLight(self)
        cancel(self, "_pc_timeout")
        self._pc_timeout = self:DoTaskInTime(.65, self.Remove)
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

return Prefab("pc_fx_ground_fx", groundFn, assets),
    Prefab("pc_fx_glow_fx", glowFn, assets),
    Prefab("pc_fx_slash_fx", slashFn, assets),
    Prefab("pc_fx_scatter_fx", scatterFn, assets),
    Prefab("pc_fx_afterimage", ghostFn, assets),
    Prefab("pc_fx_projectile", projectileFn, assets,
        { "pc_fx_ground_fx", "pc_fx_glow_fx", "pc_fx_scatter_fx" }),
    Prefab("pc_fx_ritual", ritualFn, assets)
