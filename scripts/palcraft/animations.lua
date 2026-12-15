-- Explicit poses from native ANIM metadata. Butterflies and treeguards have no
-- native sleep pose; keep their resting idle rather than requesting missing art.
local M = {}
local common = { hit = "hit", sleep = "sleep_pre", sleeping = "sleep_loop", wake = "sleep_pst", death = "death" }
local special = {
    butterfly = { attack = "flight_cycle", hit = "evade", sleep = "idle", sleeping = "idle", wake = "take_off" },
    moonmoth = { attack = "flight_cycle", hit = "evade", sleep = "idle", sleeping = "idle", wake = "take_off" },
    leif = { sleep = "idle_loop", sleeping = "idle_loop", wake = "idle_loop" },
}
function M.Resolve(inst, state)
    local data = inst.pal_species
    return special[data.id] and special[data.id][state] or data[state] or common[state] or data.idle
end
return M
