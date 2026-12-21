local camp = require("palcraft/camp_state")
local K, S, E = camp.KIND, camp.MODE, camp.EVENT
local M = {}
local function remove(layers)
    for _, layer in ipairs(layers or {}) do if layer:IsValid() then layer:Remove() end end
end
local function layer(inst, bank, build, clip, scale, alpha, x, y, ground, world)
    local fx = CreateEntity()
    fx.entity:AddTransform() fx.entity:AddAnimState()
    fx:AddTag("FX") fx:AddTag("NOCLICK") fx.persists = false
    if not world then fx.entity:SetParent(inst.entity) end
    fx.Transform:SetPosition(x or 0, y or 0, 0)
    fx.Transform:SetScale(scale, scale, scale)
    fx.AnimState:SetBuild(build)
    fx.AnimState:SetBankAndPlayAnimation(bank, clip, true)
    fx.AnimState:SetDeltaTimeMultiplier(.55)
    fx.AnimState:SetMultColour(1, 1, 1, alpha)
    fx.AnimState:SetLightOverride(.35)
    fx.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
    if ground then
        fx.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
        fx.AnimState:SetLayer(LAYER_BACKGROUND) fx.AnimState:SetSortOrder(2)
    end
    return fx
end
local function add(inst, bank, build, clip, scale, alpha, x, y, ground)
    local fx = layer(inst, bank, build, clip, scale, alpha, x, y, ground)
    inst._pc_camp_layers[#inst._pc_camp_layers + 1] = fx
    return fx
end
local function scatter(inst, build, clip, scale, alpha, x, y)
    return add(inst, "pc_fx_scatter", "pc_fx_" .. build, clip, scale, alpha, x, y)
end
local function resetPop(inst)
    if inst._pc_camp_pop then
        inst.AnimState:SetScale(1, 1)
        inst._pc_camp_pop = nil
    end
end
function M.Stop(inst)
    if inst._pc_camp_tick then inst._pc_camp_tick:Cancel() inst._pc_camp_tick = nil end
    remove(inst._pc_camp_layers) inst._pc_camp_layers = {}
    for _, burst in ipairs(inst._pc_camp_bursts or {}) do remove(burst.layers) end
    inst._pc_camp_bursts = {}
    inst._pc_camp_signature = nil
    if inst.SoundEmitter then inst.SoundEmitter:KillSound("pc_camp_loop") inst.SoundEmitter:KillSound("pc_camp_pulse_sound") end
    inst._pc_camp_sound = nil
    inst._pc_camp_animated, inst._pc_camp_zzz = nil, nil
    inst.Light:Enable(false)
    resetPop(inst)
    if inst.AnimState then inst.AnimState:SetAddColour(0, 0, 0, 0) inst.AnimState:SetLightOverride(0) end
end
local function lighting(inst, wave)
    local kind, mode = inst._pc_camp_kind:value(), inst._pc_camp_mode:value()
    local tier, night = inst._pc_camp_tier:value(), inst._pc_camp_night:value()
    local power, radius, r, g, b = 0, .65, 1, .72, .4
    if kind == K.terminal then power, radius, r, g, b = .12 + tier * .045, .55 + tier * .13, .55, .85, 1
    elseif kind == K.furnace and mode == S.active then power, radius = .38 + wave * .035, 1.15
    elseif kind == K.nursery and mode == S.active then power, radius = .26 + wave * .05, 1.05
    elseif kind == K.spa then
        power, radius, r, g, b = (mode == S.active and .22 or night and .10 or 0) + (mode == S.active and wave * .02 or 0), 1, .65, .78, 1
    elseif (kind == K.bed or kind == K.improved) and mode == S.active then
        power, radius = kind == K.improved and .24 or .14, .8
        if kind == K.improved then r, g, b = 1, .82, .44 end
    elseif kind == K.workpost then
        power = mode == S.active and .2 + wave * .04 or mode == S.blocked and .2 + wave * .09 or .07
        if mode == S.blocked then r, g, b = 1, .51, .18 end
    elseif kind == K.vein then
        power, radius, r, g, b = mode == S.spent and .025 or mode == S.low and .08 or .12 + tier * .025, .8, .53, .78, 1
    elseif kind == K.archive then power, r, g, b = mode == S.active and .16 or night and .06 or 0, .55, .8, 1 end
    if inst._pc_camp_ready:value() then power, radius = math.max(power, .3 + wave * .06), 1.2 end
    if (inst._pc_camp_flash_until or 0) > GetTime() then power, radius = .55, 1.35 end
    if mode == S.off then power = 0 end
    inst.Light:SetColour(r, g, b) inst.Light:SetRadius(radius)
    inst.Light:SetIntensity(math.max(.05, math.min(.6, power))) inst.Light:Enable(power > 0)
    if inst.AnimState then
        inst.AnimState:SetLightOverride(math.min(.22, power * .4))
        if kind == K.feeder then
            if tier == 0 then inst.AnimState:SetAddColour(.025, 0, 0, 0)
            elseif tier == 1 then inst.AnimState:SetAddColour(.09, .045, 0, 0)
            else inst.AnimState:SetAddColour(.025, .065, .015, 0) end
        else inst.AnimState:SetAddColour(power * r * .12, power * g * .12, power * b * .12, 0) end
    end
end
local function tick(inst)
    local now = GetTime()
    lighting(inst, math.sin(now * (inst._pc_camp_kind:value() == K.furnace and 7 or 2.5)))
    if inst._pc_camp_zzz then inst._pc_camp_zzz.Transform:SetPosition(0, .04 * math.sin(now * 1.6), 0) end
    for i = #inst._pc_camp_bursts, 1, -1 do
        local burst = inst._pc_camp_bursts[i]
        local t = (now - burst.start) / burst.duration
        if t >= 1 then remove(burst.layers) table.remove(inst._pc_camp_bursts, i)
        else
            for _, fx in ipairs(burst.layers) do fx.AnimState:SetMultColour(1, 1, 1, burst.alpha * math.min(1, (1 - t) * 3)) end
            if burst.arc then
                local a, b = burst.from, burst.to
                burst.arc.Transform:SetPosition(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t + .35 + math.sin(t * math.pi) * .7, a.z + (b.z - a.z) * t)
            end
            if burst.ring then burst.ring.Transform:SetPosition(0, .02 + t * .22, 0) end
        end
    end
    local pop = inst._pc_camp_pop
    if pop then
        local t = (now - pop.start) / pop.duration
        if t >= 1 then resetPop(inst)
        else
            local x = pop.hit and math.sin(t * math.pi * 6) * (1 - t) * .025 or math.sin(t * math.pi) * .055
            inst.AnimState:SetScale(1 + x, 1 - x * .6)
        end
    end
    if #inst._pc_camp_bursts == 0 and not inst._pc_camp_animated then
        inst._pc_camp_tick:Cancel() inst._pc_camp_tick = nil
    end
end
local function start(inst)
    if not inst._pc_camp_tick then inst._pc_camp_tick = inst:DoPeriodicTask(FRAMES, tick) end
end
function M.Refresh(inst)
    if TheNet:IsDedicated() then return end
    if inst._pc_camp_sleeping or inst:IsAsleep() or inst._pc_camp_mode:value() == S.off then M.Stop(inst) return end
    local kind, mode, tier = inst._pc_camp_kind:value(), inst._pc_camp_mode:value(), inst._pc_camp_tier:value()
    local ready, night = inst._pc_camp_ready:value(), inst._pc_camp_night:value()
    local signature = table.concat({ kind, mode, tier, ready and 1 or 0, night and 1 or 0 }, ":")
    if inst._pc_camp_signature ~= signature then
        remove(inst._pc_camp_layers) inst._pc_camp_layers = {}
        inst._pc_camp_zzz = nil
        inst._pc_camp_signature = signature
        if kind == K.furnace and mode == S.active then
            add(inst, "pc_fx_fire", "pc_fx_fire", "burst", .32, .25, 0, .22)
            scatter(inst, "spark", "fountain", .3, .3, 0, .6)
            local smoke = scatter(inst, "shadow_wisp", "fountain", .45, .12, 0, 1)
            smoke.AnimState:SetAddColour(.22, .2, .17, 0)
        elseif kind == K.nursery and mode == S.active then
            add(inst, "pc_fx_heal", "pc_fx_heal", "burst", .28, .2, -.38, .4)
            add(inst, "pc_fx_heal", "pc_fx_heal", "burst", .28, .2, .38, .4)
            scatter(inst, "petal", "orbit_loop", .55, .27, 0, .5)
        elseif kind == K.spa and (mode == S.active or night) then
            add(inst, "pc_fx_ground", "pc_fx_ground", "rune_loop", .8, .14, 0, .02, true)
            if mode == S.active then
                local steam = scatter(inst, "shadow_wisp", "fountain", .6 + tier * .06, .18, 0, .45)
                steam.AnimState:SetAddColour(.4, .43, .45, 0)
            else add(inst, "pc_fx_shadow", "pc_fx_shadow", "burst", .38, .09, 0, .2) end
        elseif (kind == K.bed or kind == K.improved) and mode == S.active then
            local zz = CreateEntity()
            zz.entity:AddTransform() zz.entity:AddLabel() zz.entity:SetParent(inst.entity)
            zz.persists = false zz:AddTag("FX") zz:AddTag("NOCLICK")
            zz.Label:SetFont(DEFAULTFONT) zz.Label:SetFontSize(17) zz.Label:SetText("Z z z")
            zz.Label:SetColour(.9, .8, .55) zz.Label:SetWorldOffset(0, 1, 0)
            zz.Label:Enable(true)
            inst._pc_camp_zzz = zz
            inst._pc_camp_layers[#inst._pc_camp_layers + 1] = zz
            scatter(inst, "petal", "fountain", .3, kind == K.improved and .22 or .12, 0, .2)
        elseif kind == K.cooling and mode == S.active then
            add(inst, "pc_fx_ice", "pc_fx_ice", "burst", .4, .13, 0, .2)
            local mist = scatter(inst, "shadow_wisp", "fountain", .38, .13, 0, .3)
            mist.AnimState:SetAddColour(.2, .35, .45, 0)
        elseif kind == K.workpost and mode ~= S.idle then
            scatter(inst, "spark", "orbit_loop", .32, mode == S.blocked and .3 or .18, 0, .65)
        elseif kind == K.terminal and night then
            scatter(inst, "petal", "orbit_loop", .3 + tier * .045, .08 + tier * .018, 0, .7)
        elseif kind == K.vein and mode ~= S.spent then
            scatter(inst, "spark", "orbit_loop", .4, mode == S.low and .08 or .17, 0, .35)
        elseif kind == K.feeder and tier > 0 then
            scatter(inst, "petal", "orbit_loop", .32, tier == 1 and .08 or .14, 0, .24)
        end
        if ready then
            add(inst, "pc_fx_ground", "pc_fx_ground", "rune_loop", .65, .2, 0, .02, true)
            add(inst, "pc_fx_lunar", "pc_fx_lunar", "burst", .32, .3, 0, .95)
        end
        local sound = mode == S.active and (kind == K.furnace and camp.SOUND.hearth or kind == K.spa and camp.SOUND.water) or nil
        if sound ~= inst._pc_camp_sound then
            inst.SoundEmitter:KillSound("pc_camp_loop") inst._pc_camp_sound = sound
            if sound then inst.SoundEmitter:PlaySound(sound, "pc_camp_loop", kind == K.spa and .08 or .12) end
        end
        inst._pc_camp_animated = mode == S.active or mode == S.blocked or ready
    end
    lighting(inst, 0)
    if inst._pc_camp_animated or #inst._pc_camp_bursts > 0 then start(inst) end
end
function M.Pulse(inst)
    if TheNet:IsDedicated() then return end
    local seq = inst._pc_camp_seq:value()
    if seq == 0 or seq == inst._pc_camp_seen then return end
    inst._pc_camp_seen = seq
    local age = camp.Clock() - inst._pc_camp_stamp:value()
    if age < -.1 or age > .8 or inst._pc_camp_sleeping or inst:IsAsleep() or inst._pc_camp_mode:value() == S.off then return end
    local event, kind = inst._pc_camp_event:value(), inst._pc_camp_kind:value()
    local stone = kind == K.furnace or kind == K.nursery or kind == K.terminal or kind == K.spa or kind == K.vein
    local sounds = { [E.built] = stone and camp.SOUND.stoneplace or camp.SOUND.woodplace,
        [E.hit] = camp.SOUND.hit, [E.collapse] = stone and camp.SOUND.stonebreak or camp.SOUND.woodbreak,
        [E.complete] = camp.SOUND.complete, [E.hatch] = camp.SOUND.chime, [E.upgrade] = camp.SOUND.chime,
        [E.transfer] = camp.SOUND.open, [E.meal] = camp.SOUND.meal, [E.splash] = camp.SOUND.splash,
        [E.archive] = camp.SOUND.archive, [E.restore] = camp.SOUND.chime, [E.close] = camp.SOUND.close, [E.open] = camp.SOUND.open }
    if sounds[event] then
        inst.SoundEmitter:KillSound("pc_camp_pulse_sound")
        inst.SoundEmitter:PlaySound(sounds[event], "pc_camp_pulse_sound", .35)
    end
    if event == E.close or event == E.open then return end
    local transfer = event == E.transfer or event == E.meal or event == E.archive or event == E.connect
    local burst = { start = GetTime(), duration = transfer and .35 or event == E.hit and .25 or .9, alpha = .5, layers = {} }
    local function burstLayer(bank, build, clip, scale, ground, y)
        local fx = layer(inst, bank, build, clip, scale, burst.alpha, 0, y or .02, ground, transfer)
        fx.AnimState:SetDeltaTimeMultiplier(1) fx.AnimState:SetBankAndPlayAnimation(bank, clip, false)
        burst.layers[#burst.layers + 1] = fx
        return fx
    end
    if transfer then
        burst.from = { x = inst._pc_camp_from_x:value(), y = inst._pc_camp_from_y:value(), z = inst._pc_camp_from_z:value() }
        burst.to = { x = inst._pc_camp_to_x:value(), y = inst._pc_camp_to_y:value(), z = inst._pc_camp_to_z:value() }
        burst.arc = burstLayer("pc_fx_scatter", event == E.meal and "pc_fx_petal" or "pc_fx_spark", "burst1", .32)
        burst.arc.Transform:SetPosition(burst.from.x, burst.from.y + .35, burst.from.z)
    elseif event == E.hit then
        burstLayer("pc_fx_scatter", stone and "pc_fx_spark" or "pc_fx_chips", "burst2", .45, false, .3)
    elseif event == E.built or event == E.collapse or event == E.splash then
        burstLayer("pc_fx_ground", "pc_fx_ground", "shock", event == E.collapse and 1.1 or .8, true)
        burstLayer("pc_fx_scatter", event == E.splash and "pc_fx_splash" or "pc_fx_chips", "fountain", .65, false, .15)
    else
        burstLayer("pc_fx_ritual", "pc_fx_ritual", "burst", event == E.upgrade and 1.1 or .7, false, .45)
        burstLayer("pc_fx_scatter", "pc_fx_petal", "fountain", .65, false, .65)
        if event == E.upgrade then
            burstLayer("pc_fx_lunar", "pc_fx_lunar", "burst", .7, false, 1.25)
            burst.ring = burstLayer("pc_fx_ground", "pc_fx_ground", "rune_pre", 1.1, true)
        end
        inst._pc_camp_flash_until = GetTime() + .3
    end
    if inst.AnimState and (event == E.built or event == E.hit or event == E.archive or event == E.transfer) then
        resetPop(inst)
        inst._pc_camp_pop = { start = GetTime(), duration = .3, hit = event == E.hit }
    end
    while #inst._pc_camp_bursts >= 3 do remove(table.remove(inst._pc_camp_bursts, 1).layers) end
    inst._pc_camp_bursts[#inst._pc_camp_bursts + 1] = burst
    start(inst)
end
function M.Install(inst)
    if TheNet:IsDedicated() then return end
    inst._pc_camp_layers, inst._pc_camp_bursts = {}, {}
    inst._pc_camp_seen = 0
    inst:ListenForEvent("pc_camp_dirty", M.Refresh)
    inst:ListenForEvent("pc_camp_pulse", M.Pulse)
    inst:ListenForEvent("onremove", M.Stop)
    local sleep, wake = inst.OnEntitySleep, inst.OnEntityWake
    inst.OnEntitySleep = function(item)
        inst._pc_camp_sleeping = true M.Stop(item)
        inst._pc_camp_seen = inst._pc_camp_seq:value()
        if sleep then sleep(item) end
    end
    inst.OnEntityWake = function(item)
        if wake then wake(item) end
        inst._pc_camp_sleeping = nil inst._pc_camp_seen = inst._pc_camp_seq:value()
        M.Refresh(item)
    end
    inst:DoTaskInTime(0, function(item) M.Refresh(item) M.Pulse(item) end)
end
return M
