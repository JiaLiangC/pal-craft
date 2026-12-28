-- Asset descriptors only. No entity state, animation calls or skill settlement.
local catalog = require("palcraft/motion_catalog")
local rigs = require("palcraft/native_catalog")
local M = { Authored = catalog, Rigs = rigs }

-- SGBeefalo: 5 frames of atk_pre, then atk; contact is F15 overall.
-- Counts are read from the shipped beefalo_basic/actions ANIM records.
local beefalo = {
    idle = { frames = 72 },
    walk = { frames = 56, speed = 2, enter = "walk_pre", leave = "walk_pst", feet = { 15, 40 } },
    run = { frames = 12, speed = 6, enter = "run_pre", leave = "run_pst", feet = { 5 } },
    work = { frames = 28, impact = 15 }, haul = { frames = 56, impact = 15 },
    attack = { frames = 26, impact = 15, pre = "atk_pre", preframes = 5 },
    cast = { frames = 51, impact = 15 }, guard = { frames = 44, impact = 12 },
}
local beefalo_clips = {
    idle = "idle_loop", walk = "walk_loop", run = "run_loop", attack = "atk",
    work = "graze_loop", haul = "walk_loop", cast = "bellow", guard = "alert_idle",
}
local beefalo_actions = { idle_loop = "idle", walk_loop = "haul", run_loop = "run",
    graze_loop = "work", atk = "attack", bellow = "cast", alert_idle = "guard" }
-- Exact hound_basic ANIM counts. Official SGhound contacts at F16 (14+2).
local hound = {
    idle = { frames = 10 },
    walk = { frames = 8, speed = 4, enter = "run_pre", leave = "run_pst", feet = { 0, 4 } },
    run = { frames = 8, speed = 10, enter = "run_pre", leave = "run_pst", feet = { 0, 4 } },
    attack = { frames = 23, impact = 16, pre = "atk_pre", preframes = 14 },
    work = { frames = 39, impact = 30, pre = "eat_pre", preframes = 23 },
    cast = { frames = 23, impact = 12 }, guard = { frames = 39, impact = 12 },
    jump = { frames = 20, impact = 9, pre = "jump", preframes = 9 },
}
hound.pick, hound.haul, hound.tend = hound.work, hound.work, hound.work
local hound_clips = { idle = "idle", walk = "run_loop", run = "run_loop", attack = "atk",
    work = "eat_loop", pick = "eat_loop", haul = "eat_loop", tend = "eat_loop",
    cast = "howl", guard = "taunt", jump = "jump_pst" }
local hound_actions = { atk = "attack", howl = "cast", taunt = "guard", eat_loop = "work", jump_pst = "jump" }

local stock = {
    beefalo = { clips=beefalo, names=beefalo_clips, actions=beefalo_actions, facings=6 },
    hound = { clips=hound, names=hound_clips, actions=hound_actions, facings=4 },
}
local meal = { frames=39, impact=30, pre="eat_pre", preframes=23, post="eat_pst" }

function M.Stock(family, action)
    local row = stock[family]
    if not row then return end
    if action == "eat" then
        if family == "hound" then return meal, "eat_loop" end
        return beefalo.work, beefalo_clips.work
    end
    return row.clips[action], row.names[action]
end

function M.Logical(family, name)
    local row = stock[family]
    return row and row.actions[name] or name
end

function M.Facings(id, family)
    return stock[family] and stock[family].facings or rigs[id] and rigs[id].facings or 2
end

-- Inserts are opt-in per *visible build*, not per species or job aptitude.
-- An unavailable tool must never borrow its sibling's whole-body symbol.
function M.Insert(id, build, action)
    local rig = rigs[id]
    if id == "pigman" and (action == "chop" or action == "work") then return end
    local set = rig and rig.inserts and rig.inserts[build]
    local clip = set and set[action]
    if clip and clip.name and clip.name:sub(1,3) == "pc_" and clip.facings == 2
        and clip.fps and clip.fps > 0 and clip.frames and clip.impact
        and clip.impact > 0 and clip.impact < clip.frames then
        return clip
    end
end

function M.RigClip(id, action, build)
    local rig = rigs[id]
    if not rig or not action then return end
    if id == "pigman" and build == "pc_pigman_moon_pig_skin" then
        return rig.moon_clips[action] or rig.clips[action]
    end
    return M.Insert(id, build, action) or rig.clips[action]
end

function M.Signature(id, build)
    local motion = catalog[id]
    local spec = motion and motion.signature
    if spec and build and (spec.banks and spec.banks[build] or not spec.banks and spec.bank == build) then
        return spec
    end
end

return M
