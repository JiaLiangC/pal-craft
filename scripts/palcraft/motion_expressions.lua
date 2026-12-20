-- Presentation only. Layer visibility never changes the baked pose or hit clock.
local skin = require("palcraft/motion_skin")
local M = {}
local eyelids = { lids=true, lid=true, eyelids=true, lid_half=true, lid0=true, lid1=true }
local moods = { neutral=true, focus=true, wince=true, sleep=true, happy=true }
local states = { attack="focus", cast="focus", pal_cast="focus", guard="focus",
    hit="wince", hurt="wince", sleep="sleep", sleeping="sleep", sleep_pre="sleep", sleep_loop="sleep",
    celebrate="happy", petted="happy", feed="happy", death="sleep" }

local function call(anim, method, ...)
    if anim and anim[method] then return anim[method](anim, ...) end
end

local function layers(inst, closed, half)
    local anim = inst.AnimState
    local id = inst.pal_species and inst.pal_species.id
    for _, name in ipairs(skin[id] or {}) do
        if eyelids[name] then
            -- Show restores the authored blink when the current ANIM frame
            -- omits a lid. It never manufactures a missing face symbol.
            call(anim, (half and name == "lid_half" or closed and name ~= "lid_half") and "Show" or "Hide", name)
        end
    end
end

local function cancel(mem)
    for _, task in ipairs(mem.tasks) do if task.Cancel then task:Cancel() end end
    mem.tasks = {}
end

local function later(inst, mem, delay, fn)
    if not inst.DoTaskInTime then return end
    local task = inst:DoTaskInTime(delay, function()
        if inst._pc_expression == mem and (not inst.IsValid or inst:IsValid()) then fn() end
    end)
    if task then mem.tasks[#mem.tasks+1] = task end
end

local function restore(inst, mem)
    local anim = inst.AnimState
    if mem.tint then call(anim, "SetAddColour", unpack(mem.tint)) mem.tint = nil end
    if mem.scale then call(anim, "SetScale", unpack(mem.scale)) mem.scale = nil end
end

function M.Reset(inst)
    local mem = inst._pc_expression
    if mem then cancel(mem) restore(inst, mem) end
    local id = inst.pal_species and inst.pal_species.id
    for _, name in ipairs(skin[id] or {}) do
        if eyelids[name] then call(inst.AnimState, "Show", name) end
    end
    inst._pc_expression = nil
end

function M.Apply(inst, mood)
    if not moods[mood] then return false end
    M.Reset(inst)
    if mood == "neutral" then return true end
    local anim = inst.AnimState
    local mem = { mood=mood, tasks={} }
    inst._pc_expression = mem
    layers(inst, mood == "sleep" or mood == "wince" or mood == "happy", mood == "focus")
    if mood ~= "sleep" and anim and anim.SetAddColour then
        local r, g, b, a = call(anim, "GetAddColour")
        mem.tint = { r or 0, g or 0, b or 0, a or 0 }
        local tint = mood == "wince" and { .14, .035, .025, 0 }
            or mood == "happy" and { .045, .055, .015, 0 } or { .045, .022, .008, 0 }
        call(anim, "SetAddColour", mem.tint[1]+tint[1], mem.tint[2]+tint[2], mem.tint[3]+tint[3], mem.tint[4])
        later(inst, mem, mood == "wince" and .10 or .18, function() restore(inst, mem) end)
    end
    if mood == "happy" then
        -- Sprite scale only: never bounce the physics Transform or its range.
        if anim and anim.GetScale and anim.SetScale then
            local x, y = anim:GetScale()
            if type(x) == "number" and type(y) == "number" then
                mem.scale = { x, y }
                anim:SetScale(x*.99, y*1.025)
            end
        end
        later(inst, mem, .12, function() layers(inst, false, false) restore(inst, mem) end)
        later(inst, mem, .24, function() layers(inst, true, false) end)
        later(inst, mem, .34, function() M.Reset(inst) end)
    elseif mood == "wince" then
        later(inst, mem, .20, function() M.Reset(inst) end)
    end
    return true
end

function M.Bind(inst)
    if inst._pc_expressions_bound or not inst.ListenForEvent then return end
    inst._pc_expressions_bound = true
    inst:ListenForEvent("pal_motion_cue", function(_, cue)
        if type(cue) ~= "table" then return end
        if cue.id == "windup" then M.Apply(inst, "focus")
        elseif cue.id == "recover" then M.Reset(inst)
        elseif cue.id == "impact" then
            -- Reapply a brief fierce highlight without adding gameplay events.
            M.Apply(inst, "focus")
        end
    end)
    inst:ListenForEvent("newstate", function(_, data)
        local state = data and (data.statename or data.name) or inst.sg and inst.sg.currentstate and inst.sg.currentstate.name
        M.Apply(inst, states[state] or "neutral")
    end)
    inst:ListenForEvent("attacked", function() M.Apply(inst, "wince") end)
    for _, event in ipairs({ "celebrate", "petted", "feed" }) do
        inst:ListenForEvent(event, function() M.Apply(inst, "happy") end)
    end
    inst:ListenForEvent("onremove", function() M.Reset(inst) end)
end

return M
