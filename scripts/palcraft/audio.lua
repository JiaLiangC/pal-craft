local M = {}
local FRAME = 1 / 30
local cancel_events = { "newstate", "death", "entitysleep", "onremove", "attacked", "freeze", "gotosleep" }
local voices = setmetatable({}, { __mode = "k" })

-- Literal native events, checked against the read-only official scripts.
local S = {
    blade = "dontstarve/wilson/attack_weapon",
    thud = "dontstarve/wilson/hit",
    wood = "dontstarve/wilson/use_axe_tree",
    earth = "dontstarve/common/meteor_impact",
    bass = "dontstarve_DLC001/creatures/bearger/step_stomp",
    rock = "dontstarve/wilson/use_pick_rock",
    hoof = "dontstarve/characters/woodie/moose/footstep",
    rush = "dontstarve_DLC001/creatures/dragonfly/swipe",
    bite = "dontstarve/creatures/hound/bite",
    growl = "dontstarve/creatures/hound/growl",
    fire = "dontstarve/common/fireAddFuel",
    explosion = "dontstarve/creatures/hound/firehound_explo",
    crystal = "dontstarve/common/gem_shatter",
    ice = "dontstarve/common/break_iceblock",
    electric = "dontstarve_DLC001/creatures/lightninggoat/shocked_electric",
    thunder = "dontstarve/rain/thunder_close",
    shadow = "dontstarve/sanity/creature1/attack",
    moon = "dontstarve/common/together/moonbase/moonstaff_place",
    repair = "dontstarve/common/together/moonbase/repair",
    heal = "wanda2/characters/wanda/watch/heal",
    tab = "dontstarve/HUD/click_mouseover",
    confirm = "dontstarve/HUD/click_move",
    deny = "dontstarve/HUD/click_negative",
    unlock = "dontstarve/HUD/research_unlock",
    evolve = "wilson_rework/ui/skill_mastered",
}

local function recipe(a, av, b, bv, c, cv)
    return {
        { sound = S[a], frame = 0, volume = av, emitter = "target" },
        { sound = S[b], frame = 1, volume = bv, emitter = "caster" },
        { sound = S[c], frame = 2, volume = cv, emitter = "target" },
    }
end

M.Profiles = {
    cleave = recipe("blade", .65, "thud", .50, "wood", .32),
    slam = recipe("earth", .55, "bass", .45, "rock", .30),
    charge = recipe("hoof", .65, "thud", .50, "rush", .35),
    pounce = recipe("blade", .40, "bite", .50, "growl", .22),
    combo_light = recipe("rush", .32, "bite", .28, "fire", .20),
    combo_heavy = recipe("explosion", .60, "bass", .45, "fire", .48),
    interrupt = recipe("crystal", .65, "thud", .35, "moon", .25),
    fire = recipe("explosion", .48, "thud", .38, "fire", .35),
    ice = recipe("ice", .55, "thud", .30, "crystal", .40),
    bolt = recipe("electric", .45, "thunder", .24, "crystal", .22),
    shadow = recipe("blade", .35, "thud", .40, "shadow", .32),
    lunar = recipe("moon", .48, "bass", .32, "crystal", .38),
    heal = recipe("heal", .48, "repair", .25, "moon", .20),
    smelt_done = recipe("rock", .32, "fire", .28, "thud", .18),
    hatch_done = recipe("ice", .25, "heal", .30, "repair", .24),
    hub_upgrade = recipe("wood", .35, "bass", .28, "moon", .35),
    vein_restore = recipe("rock", .35, "earth", .25, "crystal", .30),
}

local function valid(inst)
    return inst ~= nil and inst.IsValid ~= nil and inst:IsValid()
        and not (inst.IsInLimbo and inst:IsInLimbo())
end

local function awake(inst)
    if not valid(inst) or inst.IsAsleep and inst:IsAsleep() then return false end
    local c = inst.components or {}
    return not (c.health and c.health:IsDead()) and not (c.freezable and c.freezable:IsFrozen())
        and not (c.sleeper and c.sleeper:IsAsleep())
end

local function nearby(a, b, radius)
    if not a.Transform or not b.Transform then return false end
    local x, y, z = a.Transform:GetWorldPosition()
    local bx, by, bz = b.Transform:GetWorldPosition()
    return (x-bx)^2 + (y-by)^2 + (z-bz)^2 <= radius^2
end

-- One-shots use short leases; named camp loops occupy a voice until stopped.
-- Count the whole camp group, so different buildings cannot drown each other out.
local function reserve(inst, key, group, maximum, radius, duration)
    local now, count = GetTime(), 0
    local own = voices[inst]
    if own and own[key] and own[key].until_time > now then return false end
    for entity, entries in pairs(voices) do
        if not valid(entity) then
            voices[entity] = nil
        else
            for id, voice in pairs(entries) do
                local looping = voice.group == "camp" and entity.SoundEmitter
                    and entity.SoundEmitter.PlayingSound
                    and entity.SoundEmitter:PlayingSound(voice.channel)
                if voice.until_time <= now and not looping then entries[id] = nil
                elseif voice.group == group and nearby(inst, entity, radius) then count = count + 1 end
            end
        end
    end
    if count >= maximum then return false end
    own = own or {}
    voices[inst] = own
    own[key] = { group = group, until_time = now + duration,
        channel = group == "camp" and key:sub(6) or nil }
    return true
end

function M.AllowCampVoice(inst, key, max_nearby, radius)
    if not awake(inst) or type(key) ~= "string" then return false end
    -- Loop callers use key as their SoundEmitter channel; the reservation
    -- remains occupied until that channel stops, even beyond the short lease.
    return reserve(inst, "camp:" .. key, "camp", math.max(0, max_nearby or 2), math.max(0, radius or 18), 1.5)
end

-- State exit explicitly calls this too: it must not rely on newstate ordering.
function M.Cancel(inst)
    local active = inst and inst._pc_layered_audio
    if not active then return end
    inst._pc_layered_audio = nil
    for handle in pairs(active) do handle:Cancel() end
end

-- opts.target routes contact layers; opts.emitter overrides all layer routes.
-- opts.volume scales the recipe. A returned handle cancels pending layers.
function M.PlayLayered(inst, profile, opts)
    local layers = M.Profiles[profile]
    opts = opts or {}
    if not layers or not awake(inst) or not inst.DoTaskInTime then return false end
    local function emitter(layer)
        local entity = (opts.emitter or layer.emitter) == "target" and opts.target or inst
        if valid(entity) and entity.SoundEmitter then return entity.SoundEmitter end
        return inst.SoundEmitter
    end
    if not emitter(layers[1]) then return false end
    if not reserve(inst, "skill:" .. profile, "skill", 6, 18, .12) then return false end
    local mem, started = inst.sg and inst.sg.statemem, GetTime()
    local handle = { tasks = {} }
    local cancel
    function handle:Cancel()
        if self.done then return end
        self.done = true
        for _, task in ipairs(self.tasks) do task:Cancel() end
        for _, event in ipairs(cancel_events) do inst:RemoveEventCallback(event, cancel) end
        if inst._pc_layered_audio then
            inst._pc_layered_audio[self] = nil
            if next(inst._pc_layered_audio) == nil then inst._pc_layered_audio = nil end
        end
    end
    cancel = function(_, data)
        if data and data.statename and inst.sg and inst.sg.statemem == mem then return end
        handle:Cancel()
    end
    inst._pc_layered_audio = inst._pc_layered_audio or {}
    inst._pc_layered_audio[handle] = true
    for _, event in ipairs(cancel_events) do inst:ListenForEvent(event, cancel) end
    local function play(index)
        if handle.done then return end
        if not awake(inst) or inst.sg and inst.sg.statemem ~= mem
            or GetTime() > started + (layers[index].frame + 2) * FRAME then handle:Cancel() return end
        local layer, sound = layers[index], emitter(layers[index])
        if sound then sound:PlaySound(layer.sound, nil, math.max(0, math.min(1, layer.volume * (opts.volume or 1)))) end
        if index == #layers then handle:Cancel() end
    end
    for index = 2, #layers do
        local i = index
        -- DST schedules floor(now + delay / tick) + 1; land on tick 1 and 2.
        handle.tasks[#handle.tasks+1] = inst:DoTaskInTime((layers[i].frame - .25) * FRAME, function() play(i) end)
    end
    play(1)
    return handle
end

function M.PlayUI(kind)
    if not ({ tab = true, confirm = true, deny = true, unlock = true, evolve = true })[kind]
        or TheNet and TheNet:IsDedicated() or not TheFrontEnd or not TheFrontEnd.GetSound then return false end
    local sound = TheFrontEnd:GetSound()
    if not sound then return false end
    sound:PlaySound(S[kind])
    return true
end

return M
