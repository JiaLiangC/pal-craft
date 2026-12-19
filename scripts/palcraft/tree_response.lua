-- Native tree animations own the chop/fall sequence. Only the replicated
-- sprite scale changes here; neither the Transform nor the work is touched.
local M = {}
local native = {
    evergreen = true, evergreen_sparse = true, twiggytree = true,
    deciduoustree = true, palmconetree = true,
}
local poses = { { 1.065, .91 }, { .975, 1.033 }, { 1.012, .986 } }
local stops = { "entitysleep", "onremove", "newstate", "worked" }

local function standing(tree)
    if not tree or not tree:IsValid() or tree:IsAsleep() or tree:IsInLimbo()
        or not native[tree.prefab] or not tree:HasTag("tree") or tree:HasTag("stump")
        or tree:HasTag("burnt") or tree:HasTag("burning") then return false end
    local work = tree.components.workable
    return work and work:GetWorkAction() == ACTIONS.CHOP and work:CanBeWorked()
end

local function scale(s, step)
    local pose = poses[step+1]
    s.step = step
    s.x = s.base_x * (pose and pose[1] or 1)
    s.y = s.base_y * (pose and pose[2] or 1)
    s.anim:SetScale(s.x, s.y)
end

local function stop(tree)
    local s = tree._pc_tree_response
    if not s then return end
    tree._pc_tree_response = nil
    if s.actor._pc_reacting_tree == tree then s.actor._pc_reacting_tree = nil end
    if s.task then s.task:Cancel() s.task = nil end
    for _, event in ipairs(stops) do tree:RemoveEventCallback(event, stop) end
    if tree:IsValid() and tree.AnimState == s.anim then scale(s, #poses) end
end

function M.Cancel(actor)
    local tree = actor._pc_reacting_tree
    if tree and tree._pc_tree_response and tree._pc_tree_response.actor == actor then stop(tree) end
end

local function advance(tree, s)
    if tree._pc_tree_response ~= s then return end
    if s.step + 1 >= #poses or not standing(tree) or tree.AnimState ~= s.anim
        or not s.actor:IsValid() or s.actor:IsAsleep() or GetTime() - s.start > .23 then
        stop(tree)
    else
        scale(s, s.step + 1)
    end
end

function M.Impact(actor, cue)
    if not TheWorld.ismastersim or not actor.pal_species or actor.pal_species.id ~= "pigman"
        or cue.clip ~= "chop" or cue.id ~= "impact" or cue.skill then return end
    local mem, tree = actor.sg and actor.sg.statemem, cue.target
    if not mem or not mem.hit or not mem.applied or mem.tree_response or mem.kind ~= "chop"
        or mem.target ~= tree or actor:IsAsleep() or not standing(tree) then return end
    local anim = tree.AnimState
    if not anim or not anim.SetScale then return end
    M.Cancel(actor)
    stop(tree)
    -- Stock DST has no AnimState getter. These five prefabs all leave the
    -- local sprite at unity; do not copy their independent Transform scale.
    local x, y = 1, 1
    if anim.GetScale then
        x, y = anim:GetScale()
        if type(x) ~= "number" or type(y) ~= "number" then return end
    end
    local s = { actor = actor, anim = anim, frame = cue.frame, start = GetTime(), base_x = x, base_y = y }
    mem.tree_response = true
    tree._pc_tree_response, actor._pc_reacting_tree = s, tree
    for _, event in ipairs(stops) do tree:ListenForEvent(event, stop) end
    scale(s, 0)
    s.task = tree:DoPeriodicTask(2/30, function(t) advance(t, s) end)
end

return M
