local animations = require("palcraft/animations")
local M = {}
local FRAME = 1 / 30
local schedules = {}
local beat_events = { "newstate", "death", "entitysleep", "onremove", "attacked", "freeze", "gotosleep" }

local function canAct(inst)
    if not inst:IsValid() or inst.IsAsleep and inst:IsAsleep()
        or inst.IsInLimbo and inst:IsInLimbo() then return false end
    local c = inst.components or {}
    return not (c.health and c.health:IsDead()) and not (c.freezable and c.freezable:IsFrozen())
        and not (c.sleeper and c.sleeper:IsAsleep())
end

-- Weights divide one action's allowance, never its cooldown. Invalid recipes
-- fall back to the legacy hits/interval contract instead of losing damage.
function M.HitBeats(skill)
    local beats, total, previous = {}, 0, -1
    if type(skill.hit_beats) == "table" then
        for i, beat in ipairs(skill.hit_beats) do
            if type(beat) ~= "table" or type(beat.delay) ~= "number" or beat.delay ~= beat.delay
                or beat.delay < 0 or beat.delay == math.huge or type(beat.weight) ~= "number"
                or beat.weight ~= beat.weight or beat.weight <= 0 or beat.weight == math.huge then
                beats = {} break
            end
            local tick = math.floor(beat.delay / FRAME + .5)
            if i == 1 and tick ~= 0 or tick <= previous then beats = {} break end
            local intensity = beat.intensity
            beats[i] = { delay = tick * FRAME, weight = beat.weight,
                intensity = (intensity == "light" or intensity == "heavy") and intensity or "medium" }
            total, previous = total + beat.weight, tick
        end
    end
    if #beats > 0 and total > 0 and total < math.huge then
        for _, beat in ipairs(beats) do beat.weight = beat.weight / total end
        return beats
    end
    beats = {}
    local hits = math.max(1, math.floor(skill.hits or 1))
    for i = 1, hits do
        -- Preserve the legacy scheduler's floor(delay/tick)+1 convention.
        local tick = i == 1 and 0 or math.max(1, math.floor((i-1) * (skill.hit_interval or .18) / FRAME) + 1)
        beats[i] = { delay = tick * FRAME,
            weight = 1 / hits, intensity = "medium" }
    end
    return beats
end

function M.HasPendingHits(inst)
    return inst._pc_hit_beats ~= nil and next(inst._pc_hit_beats) ~= nil
end

function M.CancelHits(inst)
    local beats = inst._pc_hit_beats
    if not beats then return end
    inst._pc_hit_beats = nil
    for handle in pairs(beats) do handle:Cancel() end
end

function M.HitOrigin(inst)
    local mem = inst.sg and inst.sg.statemem
    return mem and mem.dispatching and mem.impact_time or GetTime()
end

-- Follow-up damage is a separate beat, owned by the current action. An
-- interruption cancels its task and listeners, without refunding cooldowns.
function M.QueueHit(inst, delay, callback, origin)
    if not canAct(inst) or not inst.DoTaskInTime then return false end
    local mem = inst.sg and inst.sg.statemem
    local deadline = (origin or GetTime()) + math.max(1, math.floor(delay / FRAME + .5)) * FRAME
    local handle = {}
    local task, done, interrupt
    local function clear()
        if done then return end
        done = true
        if task then task:Cancel() end
        for _, event in ipairs(beat_events) do inst:RemoveEventCallback(event, interrupt) end
        if inst._pc_hit_beats then
            inst._pc_hit_beats[handle] = nil
            if next(inst._pc_hit_beats) == nil then inst._pc_hit_beats = nil end
        end
    end
    handle.Cancel = clear
    interrupt = function(_, data)
        if data and data.statename and inst.sg and inst.sg.statemem == mem then return end
        clear()
    end
    inst._pc_hit_beats = inst._pc_hit_beats or {}
    inst._pc_hit_beats[handle] = true
    if mem and mem.started then
        mem.hit_end_tick = math.max(mem.hit_end_tick or 0, math.floor((deadline - mem.started) / FRAME + .5) + 1)
    end
    for _, event in ipairs(beat_events) do inst:ListenForEvent(event, interrupt) end
    task = inst:DoTaskInTime(math.max(0, deadline - GetTime() - .25 * FRAME), function()
        if done then return end
        clear()
        if canAct(inst) and (not inst.sg or inst.sg.statemem == mem)
            and GetTime() <= deadline + 2 * FRAME then callback() end
    end)
    return handle
end

-- Compile the catalog once per clip, never per actor. Impact precedes any
-- same-frame feedback and is unique even when both representations exist.
local function schedule(clip)
    if schedules[clip] then return schedules[clip] end
    local rows, impact = {}, clip.impact
    for i, marker in ipairs(clip.markers or {}) do
        if marker.id == "impact" then
            impact = impact or marker.frame
        else
            rows[#rows+1] = { frame = marker.frame, id = marker.id, order = i }
        end
    end
    if not impact then return end
    rows[#rows+1] = { frame = impact, id = "impact", order = 0 }
    for _, row in ipairs(rows) do
        if type(row.frame) ~= "number" or row.frame < 0 or row.frame >= clip.frames
            or row.frame % 1 ~= 0 or type(row.id) ~= "string" or row.id == "" then return end
    end
    table.sort(rows, function(a, b)
        return a.frame < b.frame or a.frame == b.frame and a.order < b.order
    end)
    schedules[clip] = rows
    return rows
end

function M.SetRate(inst, rate)
    local anim, mem = inst.AnimState, inst.sg.statemem
    local old = anim.GetDeltaTimeMultiplier and anim:GetDeltaTimeMultiplier() or 1
    if old ~= rate then
        mem.oldrate, mem.rate = mem.oldrate or old, rate
        anim:SetDeltaTimeMultiplier(rate)
    end
end

function M.Exit(inst)
    local anim, mem = inst.AnimState, inst.sg.statemem
    M.CancelHits(inst)
    require("palcraft/audio").Cancel(inst)
    mem.schedule, mem.apply = nil, nil
    if mem.rate and (not anim.GetDeltaTimeMultiplier or math.abs(anim:GetDeltaTimeMultiplier() - mem.rate) < .0001) then
        anim:SetDeltaTimeMultiplier(mem.oldrate)
    end
    -- Consecutive strokes share a bank; inserting native idle between them
    -- would reset the facing, equipment and role pose for a single tick.
    if not mem.repeat_work then animations.Restore(inst) end
end

local function due(mem, row)
    if not row then return math.max(mem.ticks, mem.hit_end_tick or 0) end
    if row.frame == 0 then return 0 end
    return math.max(1, math.min(mem.ticks - 1, math.floor(row.frame * mem.ticks / mem.frames + .5)))
end

function M.TimeToImpact(inst)
    local mem = inst.sg and inst.sg.statemem
    for _, row in ipairs(mem and mem.schedule or {}) do
        if row.id == "impact" then return math.max(0, mem.started + due(mem, row)*FRAME - GetTime()) end
    end
    return 0
end

local function active(inst, mem)
    return canAct(inst) and inst.sg and inst.sg.statemem == mem and mem.schedule ~= nil
end

-- The event time stays on the gameplay clock. The two visual spans meet at
-- the actual native contact, including any queued prelude in both counts.
local function displayFrame(mem, frame)
    local visual = mem.visual
    if not visual then return frame end
    if frame <= mem.contact then
        return math.floor(frame * visual.impact / mem.contact + .5)
    end
    local span = (visual.frames-visual.impact)/(mem.frames-mem.contact)
    return math.min(visual.frames-1, visual.impact + math.floor((frame-mem.contact)*span + .5))
end

-- nil: still pending or a callback changed state; false: interrupted;
-- true: the clip has completed. The owning state chooses what comes next.
function M.Advance(inst)
    local mem, anim = inst.sg.statemem, inst.AnimState
    if not mem.schedule or mem.dispatching then return end
    local elapsed = math.floor((GetTime() - mem.started) / FRAME + .5)
    if not canAct(inst) or elapsed > mem.nexttick + 2 then return false end
    if not mem.schedule[mem.cursor] and elapsed >= due(mem) then return true end
    if not anim:IsCurrentAnimation(mem.animation or mem.clip)
        and not (mem.pre and anim:IsCurrentAnimation(mem.pre)) then return false end
    mem.dispatching = true
    local row = mem.schedule[mem.cursor]
    while row and due(mem, row) <= elapsed do
        mem.cursor = mem.cursor + 1
        local shown = displayFrame(mem, row.frame)
        local frame = shown
        if mem.pre and frame >= mem.preframes then
            frame = frame - mem.preframes
            if anim:IsCurrentAnimation(mem.pre) then anim:PlayAnimation(mem.animation, false) end
        end
        if anim:GetCurrentAnimationFrame() ~= frame then anim:SetFrame(frame) end
        if row.id == "impact" then
            if mem.recovery_rate then M.SetRate(inst, mem.recovery_rate) end
            mem.hit = true
            mem.impact_time = mem.started + due(mem, row) * FRAME
            local landed = mem.apply(inst, mem)
            if not active(inst, mem) then return end
            if not landed then
                -- A miss still recovers, without any positive follow-up cues.
                mem.cursor = #mem.schedule + 1
                break
            end
        end
        if row.beat then
            inst:PushEvent("pal_action_beat", { beat = row.beat, clip = mem.clip, frame = shown, logical_frame = row.frame,
                time = mem.started + due(mem, row) * FRAME, target = mem.target, skill = mem.skill })
            if not active(inst, mem) then return end
        end
        inst:PushEvent("pal_motion_cue", { clip = mem.clip, id = row.id, frame = shown, logical_frame = row.frame,
            target = mem.target, skill = mem.skill, projectile = mem.cast and mem.cast.projectile,
            material = mem.material, native_chop = mem.native_chop, native_pick = mem.native_pick })
        if not active(inst, mem) then return end
        row = mem.schedule[mem.cursor]
    end
    mem.dispatching = nil
    mem.nexttick = due(mem, mem.schedule[mem.cursor])
    if elapsed >= due(mem) then return true end
    -- DST wakes at floor(now + delay / tick) + 1. Aim just inside the
    -- desired tick and keep all deadlines relative to the original start.
    inst.sg:SetTimeout((mem.nexttick - elapsed - .25) * FRAME)
end

local function actionRhythm(rows, clip, skill)
    local result, anticipation, impact, recovery = {}, nil, nil, nil
    for i, row in ipairs(rows) do
        result[i] = { frame = row.frame, id = row.id, order = row.order }
        if row.id == "windup" then anticipation = result[i]
        elseif row.id == "impact" then impact = result[i]
        elseif row.id == "recover" then recovery = result[i] end
    end
    if not impact or impact.frame < 2 then return result end
    -- Lock-on -> anticipation -> authoritative contact -> recovery. These
    -- sparse accents never retime contact or derive deadlines from SetFrame.
    result[#result+1] = { frame = 0, id = "lockon", order = -2, beat = "lockon" }
    if not anticipation or anticipation.frame <= 0 or anticipation.frame >= impact.frame then
        -- Native banks omit our custom markers. Only a cast without its own
        -- windup should promote a synthetic beat to the visual/audio cue.
        local id = skill and not anticipation and "windup" or "anticipate"
        anticipation = { frame = math.max(1, math.floor(impact.frame * .35)), id = id, order = -1 }
        result[#result+1] = anticipation
    end
    anticipation.beat = "anticipation"
    impact.beat = "impact"
    if not recovery then
        recovery = { frame = math.min(clip.frames-1, math.max(impact.frame+1,
            math.floor(clip.frames * .75))), id = "recover", order = #result+1 }
        result[#result+1] = recovery
    end
    recovery.beat = "recovery"
    table.sort(result, function(a, b) return a.frame < b.frame or a.frame == b.frame and a.order < b.order end)
    return result
end

function M.Play(inst, name, apply, duration, rate, rhythm)
    -- Workers resolve a playable clip first; cues retain their logical action.
    name = animations.Action(inst, name)
    local clip, mem = animations.Timing(inst, name), inst.sg.statemem
    local visual = animations.Clip(inst, name)
    if type(clip) ~= "table" or not clip.frames or clip.frames < 2
        or type(visual) ~= "table" or type(apply) ~= "function" then return false end
    rate = rate or 1
    if type(rate) ~= "number" or rate <= 0 or rate ~= rate or rate == math.huge then return false end
    local clip_fps = clip.fps or 30
    if type(clip_fps) ~= "number" or clip_fps <= 0 or clip_fps ~= clip_fps or clip_fps == math.huge then return false end
    if duration and (type(duration) ~= "number" or duration <= 0 or duration ~= duration or duration == math.huge) then return false end
    local rows = schedule(clip)
    if not rows then return false end
    if rhythm then rows = actionRhythm(rows, clip, mem.skill) end
    mem.clip, mem.schedule, mem.apply, mem.cursor = name, rows, apply, 1
    mem.ticks = math.max(2, math.floor((duration and duration / FRAME or clip.frames / (clip_fps * rate / 30)) + .5))
    mem.frames = clip.frames
    mem.hit_end_tick = nil
    mem.started, mem.nexttick = GetTime(), 0
    mem.animation = animations.Prepare(inst, name, visual.pre)
    mem.pre, mem.preframes = visual.pre, visual.preframes or 0
    if mem.pre then
        inst.AnimState:PlayAnimation(mem.pre, false)
        inst.AnimState:PushAnimation(mem.animation, false)
    else
        inst.AnimState:PlayAnimation(mem.animation, false)
    end
    -- ANIM already advances at its encoded FPS. Only apply the quantised
    -- duration correction here; multiplying by 40/30 would speed it up twice.
    mem.visual, mem.contact, mem.recovery_rate = nil, nil, nil
    if visual ~= clip and visual.impact and visual.impact > 0 and clip.impact and clip.impact > 0 then
        local tick = due(mem, {frame=clip.impact})
        local ratio = 30 / (visual.fps or 30)
        mem.visual, mem.contact = visual, clip.impact
        mem.recovery_rate = (visual.frames-visual.impact)*ratio/(mem.ticks-tick)
        M.SetRate(inst,visual.impact*ratio/tick)
    else
        M.SetRate(inst, clip.frames * 30 / (clip_fps * mem.ticks))
    end
    return M.Advance(inst) ~= false
end

return M
