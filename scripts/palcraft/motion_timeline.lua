local animations = require("palcraft/animations")
local M = {}
local FRAME = 1 / 30
local schedules = {}
local beat_events = { "newstate", "death", "entitysleep", "onremove", "attacked", "freeze", "gotosleep" }

-- Follow-up damage is a separate beat, owned by the current action. An
-- interruption cancels its task and listeners, without refunding cooldowns.
function M.QueueHit(inst, delay, callback)
    if not inst.DoTaskInTime then callback() return end
    local mem = inst.sg and inst.sg.statemem
    local task, done, interrupt
    local function clear()
        if done then return end
        done = true
        if task then task:Cancel() end
        for _, event in ipairs(beat_events) do inst:RemoveEventCallback(event, interrupt) end
    end
    interrupt = function(_, data)
        if data and data.statename and inst.sg and inst.sg.statemem == mem then return end
        clear()
    end
    for _, event in ipairs(beat_events) do inst:ListenForEvent(event, interrupt) end
    task = inst:DoTaskInTime(math.max(FRAME, delay), function()
        if done then return end
        clear()
        if (not inst.IsValid or inst:IsValid()) and (not inst.sg or inst.sg.statemem == mem) then callback() end
    end)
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
        mem.oldrate, mem.rate = old, rate
        anim:SetDeltaTimeMultiplier(rate)
    end
end

function M.Exit(inst)
    local anim, mem = inst.AnimState, inst.sg.statemem
    mem.schedule, mem.apply = nil, nil
    if mem.rate and (not anim.GetDeltaTimeMultiplier or math.abs(anim:GetDeltaTimeMultiplier() - mem.rate) < .0001) then
        anim:SetDeltaTimeMultiplier(mem.oldrate)
    end
end

local function due(mem, row)
    if not row then return mem.ticks end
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
    return inst:IsValid() and inst.sg and inst.sg.statemem == mem and mem.schedule ~= nil
end

-- nil: still pending or a callback changed state; false: interrupted;
-- true: the clip has completed. The owning state chooses what comes next.
function M.Advance(inst)
    local mem, anim = inst.sg.statemem, inst.AnimState
    if not mem.schedule or mem.dispatching then return end
    local elapsed = math.floor((GetTime() - mem.started) / FRAME + .5)
    if inst:IsAsleep() or elapsed > mem.nexttick + 2 then return false end
    if not mem.schedule[mem.cursor] and elapsed >= mem.ticks then return true end
    if not anim:IsCurrentAnimation(mem.clip) then return false end
    mem.dispatching = true
    local row = mem.schedule[mem.cursor]
    while row and due(mem, row) <= elapsed do
        mem.cursor = mem.cursor + 1
        if anim:GetCurrentAnimationFrame() ~= row.frame then anim:SetFrame(row.frame) end
        if row.id == "impact" then
            mem.hit = true
            local landed = mem.apply(inst, mem)
            if not active(inst, mem) then return end
            if not landed then
                -- A miss still recovers, without any positive follow-up cues.
                mem.cursor = #mem.schedule + 1
                break
            end
        end
        inst:PushEvent("pal_motion_cue", { clip = mem.clip, id = row.id, frame = row.frame,
            target = mem.target, skill = mem.skill, projectile = mem.cast and mem.cast.projectile,
            material = mem.material, native_chop = mem.native_chop, native_pick = mem.native_pick })
        if not active(inst, mem) then return end
        row = mem.schedule[mem.cursor]
    end
    mem.dispatching = nil
    mem.nexttick = due(mem, mem.schedule[mem.cursor])
    if elapsed >= mem.ticks then return true end
    -- DST wakes at floor(now + delay / tick) + 1. Aim just inside the
    -- desired tick and keep all deadlines relative to the original start.
    inst.sg:SetTimeout((mem.nexttick - elapsed - .25) * FRAME)
end

function M.Play(inst, name, apply, duration, rate)
    local clip, mem = animations.Clip(inst, name), inst.sg.statemem
    if type(clip) ~= "table" or not clip.frames or clip.frames < 2 or type(apply) ~= "function" then return false end
    rate = rate or 1
    if type(rate) ~= "number" or rate <= 0 or rate ~= rate or rate == math.huge then return false end
    local clip_fps = clip.fps or 30
    if type(clip_fps) ~= "number" or clip_fps <= 0 or clip_fps ~= clip_fps or clip_fps == math.huge then return false end
    if duration and (type(duration) ~= "number" or duration <= 0 or duration ~= duration or duration == math.huge) then return false end
    local rows = schedule(clip)
    if not rows then return false end
    mem.clip, mem.schedule, mem.apply, mem.cursor = name, rows, apply, 1
    mem.ticks = math.max(2, math.floor((duration and duration / FRAME or clip.frames / (clip_fps * rate / 30)) + .5))
    mem.frames = clip.frames
    mem.started, mem.nexttick = GetTime(), 0
    inst.AnimState:PlayAnimation(name, false)
    -- ANIM already advances at its encoded FPS. Only apply the quantised
    -- duration correction here; multiplying by 40/30 would speed it up twice.
    M.SetRate(inst, clip.frames * 30 / (clip_fps * mem.ticks))
    return M.Advance(inst) ~= false
end

return M
