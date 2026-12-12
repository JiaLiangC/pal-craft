local M = {}
local ore = { rock1 = "岩石", rock2 = "金矿", rock_flintless = "岩石", rock_ice = "冰川",
    rock_moon = "月岩", moonglass_rock = "月亮玻璃", moonglass_rock_fused = "月亮玻璃" }
local trees = { evergreen = true, evergreen_sparse = true, twiggytree = true, deciduoustree = true }
local skip = { "INLIMBO", "burnt", "stump", "fire", "FX" }

local function nearby(pet, radius, tag)
    local x, y, z = pet.Transform:GetWorldPosition()
    return TheSim:FindEntities(x, y, z, radius, { tag }, skip)
end

local function scout(pet, owner, now)
    local nearest, distance
    for _, rock in ipairs(nearby(pet, 24, "MINE_workable")) do
        if rock:IsValid() and ore[rock.prefab] then
            local d = owner:GetDistanceSqToInst(rock)
            if distance == nil or d < distance then nearest, distance = rock, d end
        end
    end
    if nearest == nil or not owner.components.talker then return end
    local last = owner._pal_last_ore
    if last and (now < last.time + 20 or (last.guid == nearest.GUID and now < last.time + 90)) then return end
    owner._pal_last_ore = { guid = nearest.GUID, time = now }
    owner.components.talker:Say(string.format("鼹鼠闻到了%s，离我约 %.1f 格。", ore[nearest.prefab], math.sqrt(distance) / 4))
end

function M.Tick(pet, near, owner)
    local id, worker = pet.pal_species.id, pet.components.pal_worker
    local scouting = id == "mole" and worker.followonly and near
    local helping = (id == "bee" or id == "leif") and worker.working and worker.job
        and worker.job.kind == (id == "bee" and "apiary" or "water")
    if not scouting and not helping then return end
    local now = GetTime()
    if (pet._pal_next_field or 0) > now then return end
    pet._pal_next_field = now + (scouting and 10 or 30)
    if scouting then
        scout(pet, owner, now)
    elseif id == "bee" then
        for _, crop in ipairs(nearby(pet, 8, "tendable_farmplant")) do
            local tend = crop.components.farmplanttendable
            if crop:IsValid() and tend and tend:TendTo(pet) then break end
        end
    else
        -- Boost one existing young tree, never advance a mature tree into old age.
        for _, tree in ipairs(nearby(pet, 12, "tree")) do
            local growth = tree.components.growable
            if tree:IsValid() and trees[tree.prefab] and growth and (growth.stage == 1 or growth.stage == 2)
                and growth.targettime and growth.targettime > now + 10 and (tree._pal_next_growth or 0) <= now then
                tree._pal_next_growth = now + 30
                growth:LongUpdate(10)
                break
            end
        end
    end
end

return M
