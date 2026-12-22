-- Playback is the sole world adapter for motion routes. Queries have no
-- animation side effects and can also be used by the UI and gallery.
local appearance = require("palcraft/appearance")
local native = require("palcraft/native_rig")
local router = require("palcraft/motion_router")
local M = { Signature = router.Signature, CastAction = router.CastAction }

function M.IsBeefalo(inst)
    return inst.pal_species and inst.pal_species.id == "beefalo"
end

function M.IsHound(inst) return appearance.IsHound(inst) end

function M.Name(inst, name)
    return M.Route(inst, name).name
end

-- Queuing a bridge is safe only inside one ANIM bank. In particular an
-- authored work action must not be followed by a native idle_loop by name.
function M.SameBank(inst, left, right)
    return M.Route(inst,left).bank == M.Route(inst,right).bank
end

function M.Facings(inst, action)
    local rig = native.Data[inst.pal_species.id]
    if action then return M.Route(inst,action).facings end
    if inst._pc_painted or inst._pc_beefalo_signature or inst._pc_insert then return 2 end
    if M.IsBeefalo(inst) then return 6 end
    if M.IsHound(inst) then return 4 end
    return rig and rig.facings or 2
end

local function intent(inst)
    local worker = inst.components and inst.components.pal_worker
    local job = worker and (worker.job or worker.quick)
    return job and job.kind
end

function M.WorkAction(inst, kind)
    return router.Work(inst.pal_species, kind or intent(inst))
end

function M.Action(inst, name)
    return router.Action(inst.pal_species, inst._pc_appearance, name, intent(inst), inst._pc_rig_action)
end

function M.Route(inst, name, skill)
    return router.Resolve(inst.pal_species, inst._pc_appearance, M.Action(inst, name), skill)
end

function M.Prepare(inst, name, opening, route)
    route = route or M.Route(inst, name)
    name = route.action
    if M.IsBeefalo(inst) then
        appearance.BeefaloBank(inst, name == "sig_charge" and appearance.BeefaloSignature(inst) or nil)
    elseif M.IsHound(inst) then
        appearance.HoundBank(inst)
    elseif inst.pal_species and native.Data[inst.pal_species.id] then
        inst._pc_rig_action = name
        native.InsertFacing(inst,route.insert)
        native.Switch(inst,route.painted, opening or route.name)
    else
        inst._pc_rig_action = route.name
    end
    return route.name
end

function M.Play(inst, route, loop)
    local anim = inst.AnimState
    local name = M.Prepare(inst, route.action, route.pre, route)
    if route.pre then
        anim:PlayAnimation(route.pre, false)
        anim:PushAnimation(name, loop == true)
    else
        anim:PlayAnimation(name, loop == true)
    end
    if route.post then anim:PushAnimation(route.post, false) end
    return name
end

function M.Restore(inst)
    if M.IsBeefalo(inst) then appearance.BeefaloBank(inst)
    elseif inst._pc_painted or inst._pc_insert then native.Restore(inst) end
end

function M.Clip(inst, name)
    return M.Route(inst,name).clip
end

-- Native footage has its own frame count, but work and damage are still
-- scheduled on the original logical clock. Existing cattle and dog clocks
-- already matched their native banks and need no remapping.
function M.Timing(inst, name)
    return M.Route(inst,name).clock
end

function M.Resolve(inst, state)
    local current = inst.sg and inst.sg.currentstate
    if current and current.name == "work" and (state == "idle" or state == "attack") then state = "work" end
    if state == "work" or state == "working" then return M.Name(inst,M.WorkAction(inst)) end
    return M.Prepare(inst,state)
end

function M.Stride(inst, state, clip)
    local move = inst.components.locomotor
    clip = clip or M.Clip(inst, state)
    local getSpeed = state == "walk" and move.GetWalkSpeed or move.GetRunSpeed
    if not getSpeed or not clip or not clip.speed then return 1 end
    return math.max(.75, math.min(1.5, getSpeed(move) / clip.speed))
end
return M
