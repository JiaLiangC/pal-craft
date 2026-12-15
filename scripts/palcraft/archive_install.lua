local M = {}
function M.Install(env)
    local open = env.AddAction("PC_ARCHIVE", "查看伙伴收藏", function(act)
        local box = act.target and act.target.components.pal_archive
        if not box or not box:CanUse(act.doer) then return false end
        act.doer._pc_archive_open = act.target
        return require("palcraft/network").Reply(act.doer, { version = 4, request_id = 0, ok = true,
            open = "archive", snapshot = box:Snapshot(act.doer) })
    end)
    open.rmb, open.distance, open.priority = true, 6, 6
    env.AddComponentAction("SCENE", "pal_archive", function(_, player, actions, right)
        if right and not player:HasTag("playerghost") then actions[#actions + 1] = open end
    end)
    for _, graph in ipairs({ "wilson", "wilson_client" }) do env.AddStategraphActionHandler(graph, env.GLOBAL.ActionHandler(open, "doshortaction")) end
end
return M
