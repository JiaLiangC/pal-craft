-- Preferences constrain job selection, never aptitude or already-owned cargo.
local M = {}
local roles = { chop=true, mine=true, fish=true, gather=true, harvest=true, haul=true,
    plant=true, water=true, tend=true, apiary=true, kindle=true, smelt=true, cool=true }
local modes = { priority=true, spare=true, blocked=true }

function M.Clean(source, def)
    if type(source) ~= "table" then return nil end
    local result = {}
    for role, mode in pairs(source) do
        if not roles[role] or not modes[mode] or def and (def.work_roles[role] or 0) <= 0 then return nil end
        result[role] = mode
    end
    return result
end

function M.Get(worker, role)
    if not roles[role] then return end
    local pet = worker.inst
    local def = pet.pal_species
    if not def or not def.work_roles or (def.work_roles[role] or 0) <= 0 then return end
    local genes = pet.components.pal_genetics
    local career = genes and genes.career
    local saved = career and career.work_preferences
    if saved and saved[role] then return saved[role] end
    local profile = pet.components.pal_career and pet.components.pal_career.profile
    if profile and profile.duty_mode == "prefer" and profile.duty_role then
        return profile.duty_role == role and "priority" or "spare"
    end
    local form = career and career.ascended_from or genes and genes.growth and genes.growth.form
    local branch = form and require("palcraft/species").Form(def.id, form)
    local main = branch and branch.role or def.primary
    if not roles[main] or not def.work_roles[main] then
        local best = 0
        for id, rank in pairs(def.work_roles) do
            if roles[id] and (rank > best or rank == best and (not main or id < main)) then main, best = id, rank end
        end
    end
    return main == role and "priority" or "spare"
end

function M.Allowed(worker, kind)
    if kind == "relay_load" then kind = "haul" end
    if not roles[kind] then return true end
    local genes = worker.inst.components.pal_genetics
    local saved = genes and genes.career and genes.career.work_preferences
    return not saved or saved[kind] ~= "blocked"
end

function M.AllDisabled(worker)
    local any = false
    for role, rank in pairs(worker.inst.pal_species.work_roles) do
        if roles[role] and rank > 0 then
            if M.Allowed(worker, role) then return false end
            any = true
        end
    end
    return any
end

function M.Set(base, player, pet, role, previous, mode)
    if not require("palcraft/logistics").CanManage(base, player) then return false, "NO_CAMP_PERMISSION" end
    local why = require("palcraft/work_plan").OrderReason(base, player, pet)
    if why then return false, why end
    local w = pet.components.pal_worker
    local current = M.Get(w, role)
    if not current or not modes[mode] or current ~= previous then return false, "岗位偏好已变，请刷新" end
    if w.virtual or base.offscreen or w._committing then return false, "请等伙伴回营或完成本次交接" end
    local career = pet.components.pal_career
    local station = career and career:GetStation()
    local fixed = station and station.components.pal_workplace
    local profile = career and career.profile
    if mode == "blocked" and (w.plan and w.plan.role == role
        or profile and profile.duty_mode == "only" and profile.duty_role == role
        or fixed and not fixed.configurable and fixed.role == role
        or w.job and (w.job.kind == role or role == "haul" and w.job.kind == "relay_load")) then
        return false, "先解除固定岗位或完成这份工作，再禁止接单"
    end
    local data = pet.components.pal_genetics.career
    data.work_preferences = data.work_preferences or {}
    data.work_preferences[role] = mode
    base.nextscan = 0
    return true, M.AllDisabled(w) and "普通岗位已全部禁止，等待指令" or "已保存自动派工偏好"
end

return M
