local camp = require("palcraft/camp_state")
local audio_ok, audio = pcall(require, "palcraft/audio")
if not audio_ok then audio = nil end
local K, S, E = camp.KIND, camp.MODE, camp.EVENT
local M = {}
local BANK = "pc_camp_ambient"
local FADE = .30
local CLIPS = {
    chimney_smoke = { duration = 3.0, alpha = .18 },
    chimney_smoke_2 = { duration = 3.0, alpha = .16 },
    hearth_glow = { duration = 2.8, alpha = .18, glow = .10 },
    water_ripple = { duration = 1.8, alpha = .18, ground = true },
    spa_steam = { duration = 2.4, alpha = .18 },
    spa_steam_2 = { duration = 2.7, alpha = .16 },
    spa_steam_3 = { duration = 3.0, alpha = .18 },
    cool_mist = { duration = 2.6, alpha = .12 },
    rune_breath = { duration = 4.0, alpha = .14, glow = .08 },
    mineral_glint = { duration = .4, alpha = .32, glow = .12 },
    transfer_glint = { duration = .4, alpha = .38, glow = .10 },
    dust_settle = { duration = .8, alpha = .16, ground = true },
    water_splash = { duration = .6, alpha = .22 },
    work_debris = { duration = .6, alpha = .38 },
    sleep_zzz = { duration = 2.0, alpha = .22 },
}

-- Pixel centres in Wave 11A's registered 512px body, not its moving body_local.
-- Native body scale: .451171875; centre: (256,256); pivot: (256,450.56).
-- Ground/contact anchors and the native icebox seam use world units instead.
local ANCHORS = {
    [K.furnace] = { smoke = { 284, 88 }, hearth = { 302, 315 }, focus = { 302, 315 } },
    [K.nursery] = { hearth = { 256, 279 }, glint = { 268, 247 }, focus = { 256, 279 } },
    [K.spa] = { basin = { 253, 335 }, steam = { 264, 329 }, focus = { 253, 335 } },
    [K.terminal] = { rune = { 246, 259 }, glint = { 253, 246 }, focus = { 246, 259 } },
    [K.feeder] = { meal = { 246, 289 }, focus = { 246, 289 } },
    [K.bed] = { sleep = { 286, 292 }, focus = { 250, 320 } },
    [K.improved] = { sleep = { 293, 292 }, hearth = { 256, 318 }, focus = { 256, 318 } },
    [K.workpost] = { rune = { 383, 191 }, focus = { 383, 191 } },
    [K.archive] = { focus = { 260, 280 } },
    [K.vein] = { glint = { 281, 141 }, focus = { 279, 275 } },
    [K.storage] = { focus = { world = { 0, .42, 0 } } },
    [K.cooling] = { seam = { world = { .08, .49, .10 } }, focus = { world = { .08, .49, .10 } } },
}
local TERMINAL_ANCHORS = {
    [1] = { rune = { 246, 259 }, glint = { 253, 246 }, focus = { 246, 259 } },
    [2] = { rune = { 246, 259 }, glint = { 253, 246 }, focus = { 246, 259 } },
    [3] = { rune = { 245, 254 }, glint = { 255, 246 }, focus = { 245, 254 } },
    [4] = { rune = { 245, 254 }, glint = { 255, 246 }, focus = { 245, 254 } },
    [5] = { rune = { 262, 100 }, glint = { 262, 100 }, focus = { 262, 100 } },
}
local function valid(item) return item and item:IsValid() end
local function smooth(t)
    t = math.max(0, math.min(1, t))
    return t * t * (3 - 2 * t)
end
local function owner(inst)
    local item = inst._pc_camp_owner:value()
    return valid(item) and item or inst
end
local function scaleOf(inst)
    if inst.Transform.GetScale then return inst.Transform:GetScale() end
    local scale = inst._pc_camp_scale or 1
    return scale, scale, scale
end
local function parentScale(inst)
    local x, y, z = scaleOf(inst)
    local root = owner(inst)
    if root ~= inst then
        local a, b, c = scaleOf(root)
        x, y, z = x * a, y * b, z * c
    end
    return x, y, z
end
local function anchor(inst, name)
    local kind = inst._pc_camp_kind:value()
    local points = kind == K.terminal and TERMINAL_ANCHORS[math.max(1, inst._pc_camp_tier:value())] or ANCHORS[kind]
    local point = name == "ground" and { world = { 0, .02, 0 } }
        or points and (points[name] or points.focus) or { world = { 0, .3, 0 } }
    local root = owner(inst)
    local rx, ry, rz = root.Transform:GetWorldPosition()
    if not point.world and root.AnimState and root.AnimState.GetSymbolPosition then
        local x, y, z, found = root.AnimState:GetSymbolPosition("body",
            (point[1] - 256) * .451171875, (point[2] - 256) * .451171875, 0)
        if found ~= false and x and y and z then return x, y, z end
    end
    local sx, sy, sz = scaleOf(root)
    local p = point.world or { (point[1] - 256) * .451171875 / 150,
        (450.56 - point[2]) * .451171875 / 150, 0 }
    return rx + p[1] * sx, ry + p[2] * sy, rz + p[3] * sz
end
local function place(inst, record, drift)
    local x, y, z = anchor(inst, record.anchor)
    local a, b, c = inst.entity:WorldToLocalSpace(x + (drift or 0), y, z)
    record.fx.Transform:SetPosition(a, b, c)
    -- Include both the carrier and its owner. Scale never touches the building.
    local sx, sy, sz = parentScale(inst)
    record.fx.Transform:SetScale(record.scale / math.max(.01, math.abs(sx)),
        record.scale / math.max(.01, math.abs(sy)), record.scale / math.max(.01, math.abs(sz)))
end
local function random(record, low, high)
    record.seed = record.seed * 48271 % 2147483647
    return low + (high - low) * record.seed / 2147483647
end
local function newLayer(inst, spec, world)
    local clip = assert(CLIPS[spec.clip], "Unregistered camp ambient clip")
    local fx = CreateEntity()
    fx.entity:AddTransform() fx.entity:AddAnimState()
    fx:AddTag("FX") fx:AddTag("NOCLICK") fx.persists = false
    fx.entity:SetCanSleep(false)
    if not world then fx.entity:SetParent(inst.entity) end
    fx.AnimState:SetBuild(BANK)
    fx.AnimState:SetBankAndPlayAnimation(BANK, spec.clip, spec.loop == true)
    fx.AnimState:SetDeltaTimeMultiplier(1)
    fx.AnimState:SetMultColour(1, 1, 1, 0)
    fx.AnimState:ClearBloomEffectHandle()
    fx.AnimState:SetLightOverride(clip.glow or 0)
    if clip.glow then fx.AnimState:SetBloomEffectHandle("shaders/anim.ksh") end
    if clip.ground then
        fx.AnimState:SetOrientation(ANIM_ORIENTATION.OnGround)
        fx.AnimState:SetLayer(spec.anchor == "ground" and LAYER_BACKGROUND or LAYER_WORLD)
        fx.AnimState:SetSortOrder(2)
    else fx.AnimState:SetFinalOffset(2) end
    local record = { fx = fx, clip = spec.clip, anchor = spec.anchor or "focus", scale = spec.scale or 1,
        tint = spec.tint or { 1, 1, 1 }, alpha = math.min(clip.alpha, spec.alpha or clip.alpha),
        loop = spec.loop == true, interval = spec.interval, drift = spec.drift or 0,
        seed = (inst.GUID * 97 + #spec.clip * 811) % 2147483646 + 1, duration = clip.duration }
    if world then fx.Transform:SetScale(record.scale, record.scale, record.scale)
    else place(inst, record) end
    return record
end
local function colour(record, amount)
    local tint = record.tint
    record.fx.AnimState:SetMultColour(tint[1], tint[2], tint[3], record.alpha * amount)
end
local function remove(record)
    if valid(record.fx) then record.fx:Remove() end
end
local function fade(record, target, now)
    if record.target == target then return end
    record.fade_from, record.fade_start, record.target = record.weight or 0, now, target
end
local function weight(record, now)
    record.weight = record.fade_from + (record.target - record.fade_from) * smooth((now - record.fade_start) / FADE)
    return record.weight
end
local function lighting(inst, now)
    local kind, mode = inst._pc_camp_kind:value(), inst._pc_camp_mode:value()
    local tier, night = inst._pc_camp_tier:value(), inst._pc_camp_night:value()
    local wave = math.sin(now * 2 * math.pi / 3.8)
    local power, radius, r, g, b = 0, .65, 1, .72, .4
    if kind == K.furnace and mode == S.active then power, radius = .28 + wave * .018, 1.05
    elseif kind == K.nursery and (mode == S.active or inst._pc_camp_ready:value()) then power, radius = .17 + wave * .012, .65
    elseif kind == K.terminal then power, radius, r, g, b = .07 + tier * .015, .5 + tier * .05, .55, .8, 1
    elseif kind == K.improved and mode == S.active then power, radius = .09, .55
    elseif kind == K.spa and (mode == S.active or night) then
        power, radius, r, g, b = mode == S.active and .07 or .025, .7, .65, .78, 1
    end
    if mode == S.off or mode == S.spent then power = 0 end
    inst.Light:SetColour(r, g, b) inst.Light:SetRadius(radius)
    inst.Light:SetIntensity(math.max(.05, power)) inst.Light:Enable(power > 0)
end
local function allowVoice(inst, channel)
    return audio and audio.AllowCampVoice and audio.AllowCampVoice(inst, channel, 2, 18)
end
local function loopSound(inst)
    local kind, mode = inst._pc_camp_kind:value(), inst._pc_camp_mode:value()
    local desired = mode == S.active and (kind == K.furnace and camp.SOUND.hearth or kind == K.spa and camp.SOUND.water) or nil
    if inst._pc_camp_sound == desired then return end
    inst.SoundEmitter:KillSound("pc_camp_loop")
    inst._pc_camp_sound = nil
    if desired and allowVoice(inst, "pc_camp_loop") then
        inst.SoundEmitter:PlaySound(desired, "pc_camp_loop", kind == K.furnace and .08 or .035)
        inst._pc_camp_sound = desired
    end
end
local function desiredLayers(inst)
    local kind, mode, tier = inst._pc_camp_kind:value(), inst._pc_camp_mode:value(), inst._pc_camp_tier:value()
    local ready = inst._pc_camp_ready:value()
    local layers = {}
    if mode == S.spent then return layers end
    if kind == K.furnace and mode == S.active then
        layers.hearth = { clip = "hearth_glow", anchor = "hearth", scale = .65, alpha = .14, loop = true }
    elseif kind == K.nursery and (mode == S.active or ready or mode == S.ready) then
        layers.hearth = { clip = "hearth_glow", anchor = "hearth", scale = .65, alpha = ready and .18 or .14,
            tint = { 1, .87, .62 }, loop = true }
        if ready or mode == S.ready then
            layers.glint = { clip = "mineral_glint", anchor = "glint", scale = .42, alpha = .20, interval = { 2.4, 2.7 } }
        end
    elseif kind == K.spa then
        layers.ripple = { clip = "water_ripple", anchor = "basin", scale = 1.25,
            alpha = mode == S.active and .14 or .04, loop = true }
    elseif kind == K.terminal then
        layers.rune = { clip = "rune_breath", anchor = "rune", scale = tier >= 5 and .30 or .60,
            alpha = .08 + math.min(5, tier) * .012, loop = true }
        layers.glint = { clip = "mineral_glint", anchor = "glint", scale = .35, alpha = .16, interval = { 6, 10 } }
    elseif (kind == K.bed or kind == K.improved) and mode == S.active then
        layers.sleep = { clip = "sleep_zzz", anchor = "sleep", scale = .72, alpha = .20, loop = true }
        if kind == K.improved then
            layers.hearth = { clip = "hearth_glow", anchor = "hearth", scale = .55, alpha = .045, loop = true }
        end
    elseif kind == K.workpost and mode == S.blocked then
        layers.rune = { clip = "rune_breath", anchor = "rune", scale = .26, alpha = .10,
            tint = { 1, .65, .28 }, loop = true }
    elseif kind == K.vein and mode == S.active then
        layers.glint = { clip = "mineral_glint", anchor = "glint", scale = .40, alpha = .20, interval = { 5, 9 } }
    end
    return layers
end
local function desiredEmitter(inst)
    local kind, mode = inst._pc_camp_kind:value(), inst._pc_camp_mode:value()
    if mode == S.off or mode == S.spent then return nil end
    if kind == K.spa then
        local active = mode == S.active
        return { variants = { "spa_steam", "spa_steam_2", "spa_steam_3" },
            anchor = "steam", scale = .90, alpha = active and .18 or .075,
            interval = active and { .9, 1.25 } or { 1.45, 1.7 }, jitter = .21, cap = 3 }
    elseif kind == K.furnace and mode == S.active then
        return { variants = { "chimney_smoke", "chimney_smoke_2" },
            anchor = "smoke", scale = .85, alpha = .18, interval = { 1.2, 1.7 }, jitter = .025, cap = 3 }
    elseif kind == K.cooling and mode == S.active then
        return { variants = { "cool_mist" }, anchor = "seam", scale = .62,
            alpha = .10, interval = { 1.3, 1.7 }, jitter = .04, cap = 3 }
    end
end
local function reconcileEmitter(inst, now)
    local spec = desiredEmitter(inst)
    local emitter = inst._pc_camp_emitter
    if not spec then inst._pc_camp_emitter = nil return end
    if not emitter then
        emitter = { seed = (inst.GUID * 193 + inst._pc_camp_kind:value() * 811) % 2147483646 + 1 }
        emitter.next = now + random(emitter, .15, .65)
        inst._pc_camp_emitter = emitter
    end
    -- Dirty updates adjust density without restarting any living wisp or its clock.
    emitter.spec = spec
end
local function tickWisps(inst, now)
    local emitter = inst._pc_camp_emitter
    local wisps = inst._pc_camp_wisps
    for i = #wisps, 1, -1 do
        local record = wisps[i]
        if not valid(record.fx) or now - record.started >= record.duration + .1 then
            remove(record) table.remove(wisps, i)
        else
            if not emitter then fade(record, 0, now) end
            colour(record, weight(record, now))
            place(inst, record, record.offset)
            if record.target == 0 and now - record.fade_start >= FADE then
                remove(record) table.remove(wisps, i)
            end
        end
    end
    if not emitter or now < emitter.next then return end
    local spec = emitter.spec
    -- Never backfill missed emissions: one fresh entity per stagger, at most three.
    emitter.next = now + random(emitter, spec.interval[1], spec.interval[2])
    local capacity = 2
    for _ in pairs(inst._pc_camp_layers) do capacity = capacity - 1 end
    capacity = math.max(0, capacity)
    if #wisps >= math.min(spec.cap, capacity) then return end
    local index = math.min(#spec.variants, 1 + math.floor(random(emitter, 0, #spec.variants)))
    if index == emitter.last and #spec.variants > 1 then index = index % #spec.variants + 1 end
    emitter.last = index
    local record = newLayer(inst, { clip = spec.variants[index], anchor = spec.anchor,
        scale = spec.scale, alpha = spec.alpha * random(emitter, .88, 1) })
    record.offset = random(emitter, -spec.jitter, spec.jitter)
    record.started = now
    record.weight, record.fade_from, record.fade_start, record.target = 1, 1, now, 1
    if random(emitter, 0, 1) < .5 then record.fx.AnimState:SetScale(-1, 1) end
    record.fx:ListenForEvent("animover", function() remove(record) end)
    place(inst, record, record.offset)
    colour(record, 1)
    wisps[#wisps + 1] = record
end
local function reconcile(inst, now)
    local layers, desired = inst._pc_camp_layers, inst._pc_camp_desired
    local count = 0
    for key, record in pairs(layers) do
        count = count + 1
        local spec = desired[key]
        if not spec or spec.clip ~= record.clip then fade(record, 0, now)
        else
            -- Changing alpha/anchors preserves the native animation clock.
            record.anchor, record.scale = spec.anchor, spec.scale
            record.tint = spec.tint or { 1, 1, 1 }
            local alpha = math.min(CLIPS[record.clip].alpha, spec.alpha)
            if alpha ~= record.alpha_to then
                record.alpha_from, record.alpha_to, record.alpha_start = record.alpha, alpha, now
            end
            fade(record, 1, now)
        end
    end
    -- Retiring layers keep their slot until fully transparent, including swaps.
    for _, key in ipairs({ "hearth", "ripple", "rune", "glint", "sleep" }) do
        local spec = desired[key]
        if spec and not layers[key] and count < 2 then
            local record = newLayer(inst, spec)
            record.weight, record.fade_from, record.fade_start, record.target = 0, 0, now, 1
            record.alpha_from, record.alpha_to, record.alpha_start = record.alpha, record.alpha, now
            if record.loop then
                record.started = now - random(record, 0, record.duration)
                record.fx.AnimState:SetTime(now - record.started)
            else record.next = now + random(record, .25, math.min(1.5, spec.interval[1])) end
            layers[key], count = record, count + 1
        end
    end
end
local function tick(inst)
    if inst._pc_camp_sleeping or inst:IsAsleep() or inst._pc_camp_mode:value() == S.off
        or owner(inst):HasTag("burnt") then M.Stop(inst) return end
    local now = GetTime()
    lighting(inst, now)
    tickWisps(inst, now)
    for key, record in pairs(inst._pc_camp_layers) do
        local duration = record.duration
        local amount = weight(record, now)
        if record.target == 0 and now - record.fade_start >= FADE then
            remove(record) inst._pc_camp_layers[key] = nil
        else
            record.alpha = record.alpha_from + (record.alpha_to - record.alpha_from) * smooth((now - record.alpha_start) / FADE)
            if record.interval and record.target > 0 and now >= record.next
                and (not record.started or now - record.started >= duration) then
                record.fx.AnimState:SetBankAndPlayAnimation(BANK, record.clip, false)
                record.started = now
                record.next = now + math.max(duration, random(record, record.interval[1], record.interval[2]))
                record.emission = random(record, .85, 1)
            end
            local age = record.started and now - record.started or 0
            local phase = record.loop and age % duration / duration or math.min(1, age / duration)
            local visible = record.loop or record.started and age < duration
            colour(record, visible and amount * (record.emission or 1) or 0)
            place(inst, record, record.drift * phase)
        end
    end
    for i = #inst._pc_camp_bursts, 1, -1 do
        local pulse = inst._pc_camp_bursts[i]
        local age = now - pulse.start
        if age >= pulse.duration then
            for _, record in ipairs(pulse.layers) do remove(record) end
            table.remove(inst._pc_camp_bursts, i)
        else
            for _, record in ipairs(pulse.layers) do
                if valid(record.fx) then
                    if age >= record.duration then remove(record)
                    else
                        colour(record, 1)
                        if record ~= pulse.arc then place(inst, record) end
                    end
                end
            end
            if pulse.arc and valid(pulse.arc.fx) then
                local a, b = pulse.from, pulse.to
                local t = math.min(1, age / pulse.arc.duration)
                local u = smooth(t)
                pulse.arc.fx.Transform:SetPosition(a.x + (b.x - a.x) * u,
                    a.y + (b.y - a.y) * u + .35 + math.sin(t * math.pi) * .12,
                    a.z + (b.z - a.z) * u)
            end
        end
    end
    reconcile(inst, now)
    if not next(inst._pc_camp_layers) and not next(inst._pc_camp_desired) and #inst._pc_camp_bursts == 0
        and not inst._pc_camp_emitter and #inst._pc_camp_wisps == 0 then
        inst._pc_camp_tick:Cancel() inst._pc_camp_tick = nil
    end
end
local function start(inst)
    if not inst._pc_camp_tick then inst._pc_camp_tick = inst:DoPeriodicTask(FRAMES, tick) end
end
function M.Stop(inst)
    if inst._pc_camp_tick then inst._pc_camp_tick:Cancel() inst._pc_camp_tick = nil end
    for _, record in pairs(inst._pc_camp_layers or {}) do remove(record) end
    for _, record in ipairs(inst._pc_camp_wisps or {}) do remove(record) end
    inst._pc_camp_wisps, inst._pc_camp_emitter = {}, nil
    for _, pulse in ipairs(inst._pc_camp_bursts or {}) do
        for _, record in ipairs(pulse.layers) do remove(record) end
    end
    inst._pc_camp_layers, inst._pc_camp_desired, inst._pc_camp_bursts = {}, {}, {}
    if audio and audio.Cancel then audio.Cancel(inst) end
    if inst.SoundEmitter then
        inst.SoundEmitter:KillSound("pc_camp_loop")
        inst.SoundEmitter:KillSound("pc_camp_pulse_sound")
    end
    inst._pc_camp_sound = nil
    inst.Light:Enable(false)
end
function M.Refresh(inst)
    if TheNet:IsDedicated() then return end
    if inst._pc_camp_sleeping or inst:IsAsleep() or inst._pc_camp_mode:value() == S.off
        or owner(inst):HasTag("burnt") then M.Stop(inst) return end
    inst._pc_camp_desired = desiredLayers(inst)
    local now = GetTime()
    reconcileEmitter(inst, now)
    reconcile(inst, now)
    lighting(inst, now)
    loopSound(inst)
    if next(inst._pc_camp_layers) or #inst._pc_camp_bursts > 0 or inst._pc_camp_emitter
        or #inst._pc_camp_wisps > 0 then start(inst) end
end
local function pulseSound(inst, event, kind, stone)
    local profile = event == E.complete and kind == K.furnace and "smelt_done"
        or event == E.hatch and "hatch_done" or event == E.upgrade and "hub_upgrade"
        or event == E.restore and "vein_restore" or nil
    if profile then
        if audio and audio.PlayLayered and allowVoice(inst, "pc_camp_completion") then
            audio.PlayLayered(inst, profile, { volume = .55 })
        end
        return
    end
    local sounds = { [E.built] = stone and camp.SOUND.stoneplace or camp.SOUND.woodplace,
        [E.hit] = camp.SOUND.hit, [E.collapse] = stone and camp.SOUND.stonebreak or camp.SOUND.woodbreak,
        [E.complete] = camp.SOUND.complete, [E.transfer] = camp.SOUND.open, [E.meal] = camp.SOUND.meal,
        [E.splash] = camp.SOUND.splash, [E.archive] = camp.SOUND.archive,
        [E.close] = camp.SOUND.close, [E.open] = camp.SOUND.open }
    if sounds[event] and allowVoice(inst, "pc_camp_pulse_sound") then
        inst.SoundEmitter:KillSound("pc_camp_pulse_sound")
        inst.SoundEmitter:PlaySound(sounds[event], "pc_camp_pulse_sound", .24)
    end
end
function M.Pulse(inst)
    if TheNet:IsDedicated() then return end
    local seq = inst._pc_camp_seq:value()
    if seq == 0 or seq == inst._pc_camp_seen then return end
    inst._pc_camp_seen = seq
    local age = camp.Clock() - inst._pc_camp_stamp:value()
    if age < -.1 or age > .8 or inst._pc_camp_sleeping or inst:IsAsleep()
        or inst._pc_camp_mode:value() == S.off or owner(inst):HasTag("burnt") then return end
    local event, kind = inst._pc_camp_event:value(), inst._pc_camp_kind:value()
    local stone = kind == K.furnace or kind == K.nursery or kind == K.terminal or kind == K.spa or kind == K.vein
    pulseSound(inst, event, kind, stone)
    if event == E.close or event == E.open or #inst._pc_camp_bursts >= 3 then return end
    local transfer = event == E.transfer or event == E.meal or event == E.archive or event == E.connect
    local pulse = { start = GetTime(), duration = 0, layers = {} }
    local function cue(clip, point, scale, alpha, world)
        local record = newLayer(inst, { clip = clip, anchor = point, scale = scale, alpha = alpha }, world)
        pulse.layers[#pulse.layers + 1] = record
        pulse.duration = math.max(pulse.duration, record.duration)
        return record
    end
    if transfer then
        pulse.from = { x = inst._pc_camp_from_x:value(), y = inst._pc_camp_from_y:value(), z = inst._pc_camp_from_z:value() }
        pulse.to = { x = inst._pc_camp_to_x:value(), y = inst._pc_camp_to_y:value(), z = inst._pc_camp_to_z:value() }
        pulse.arc = cue("transfer_glint", "focus", .62, .38, true)
        pulse.arc.duration, pulse.duration = .30, .30
        pulse.arc.fx.AnimState:SetDeltaTimeMultiplier(.4 / .30)
        pulse.arc.fx.Transform:SetPosition(pulse.from.x, pulse.from.y + .35, pulse.from.z)
        if event == E.meal and kind == K.feeder then
            local crumbs = cue("work_debris", "meal", .50, .24)
            crumbs.fx.AnimState:Hide("chip3")
            crumbs.tint = { .78, .65, .4 }
        end
    elseif event == E.hit then
        local debris = cue("work_debris", "focus", .72, .38)
        debris.tint = stone and { .72, .74, .70 } or { .85, .70, .48 }
    elseif event == E.built or event == E.collapse then
        cue("dust_settle", "ground", event == E.collapse and 1.15 or .85, .16)
    elseif event == E.splash then
        cue("water_splash", "basin", .9, .22)
    elseif event == E.upgrade then
        cue("rune_breath", "focus", .65, .14)
    elseif event == E.hatch or event == E.restore then
        cue("mineral_glint", "focus", .60, .32)
    elseif event == E.complete then
        if kind == K.furnace or kind == K.nursery then cue("hearth_glow", "focus", .65, .18)
        else cue("mineral_glint", "focus", .50, .24) end
    end
    if #pulse.layers == 0 then return end
    inst._pc_camp_bursts[#inst._pc_camp_bursts + 1] = pulse
    start(inst)
end
function M.Install(inst)
    if TheNet:IsDedicated() then return end
    inst._pc_camp_layers, inst._pc_camp_desired, inst._pc_camp_bursts = {}, {}, {}
    inst._pc_camp_wisps, inst._pc_camp_emitter = {}, nil
    inst._pc_camp_seen = 0
    inst:ListenForEvent("pc_camp_dirty", M.Refresh)
    inst:ListenForEvent("pc_camp_pulse", M.Pulse)
    inst:ListenForEvent("onremove", M.Stop)
    inst:ListenForEvent("onburnt", M.Stop)
    inst:ListenForEvent("burntup", M.Stop)
    local sleep, wake = inst.OnEntitySleep, inst.OnEntityWake
    inst.OnEntitySleep = function(item)
        item._pc_camp_sleeping = true M.Stop(item)
        item._pc_camp_seen = item._pc_camp_seq:value()
        if sleep then sleep(item) end
    end
    inst.OnEntityWake = function(item)
        if wake then wake(item) end
        item._pc_camp_sleeping = nil item._pc_camp_seen = item._pc_camp_seq:value()
        M.Refresh(item)
    end
    inst:DoTaskInTime(0, function(item) M.Refresh(item) M.Pulse(item) end)
end
return M
