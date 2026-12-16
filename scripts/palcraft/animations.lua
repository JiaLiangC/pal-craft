local M = {}
local clips = {
    idle = "idle", walk = "walk", run = "run", work = "work", attack = "attack",
    sleep = "sleep_pre", sleeping = "sleep_loop", wake = "sleep_pst", hit = "hit",
    sleep_pre = "sleep_pre", sleep_loop = "sleep_loop", sleep_pst = "sleep_pst",
    death = "death", frozen = "frozen", working = "work", open = "idle",
}
function M.Resolve(inst, state)
    -- The shared state graph substitutes idle/attack for legacy work poses.
    local current = inst.sg and inst.sg.currentstate
    if current and current.name == "work" and (state == "idle" or state == "attack") then return "work" end
    return clips[state] or "idle"
end
return M
