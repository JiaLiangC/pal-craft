-- Marks are bound to a companion. They never become inventory items.
local M = {}

M.Order = { "ward", "craft" }
M.Tiers = { 1, 4, 7 }
M.Upkeep = { log = 2, rocks = 1, flint = 1 }
M.Specs = {
    ward = {
        name = "守护铭印", icon = "guard",
        prices = {
            { log = 6, rocks = 4, cutgrass = 4 },
            { boards = 3, cutstone = 3, goldnugget = 3 },
            { boards = 6, goldnugget = 6, nightmarefuel = 3 },
        },
    },
    craft = {
        name = "勤作铭印", icon = "work_gear",
        prices = {
            { log = 4, twigs = 4, flint = 2 },
            { boards = 2, cutstone = 2, flint = 4 },
            { boards = 4, cutstone = 4, goldnugget = 4 },
        },
    },
}
local function activeRole(kind)
    return kind and kind ~= "guard" and kind ~= "cool" and kind ~= "kindle"
end
function M.Eligible(def, mark)
    if mark == "ward" then return (def.skills.guard or 0) > 0 end
    if mark == "craft" then
        for role, level in pairs(def.skills) do
            if level > 0 and activeRole(role) then return true end
        end
    end
    return false
end

function M.Effect(mark, rank)
    if rank <= 0 then return "未打造" end
    if mark == "ward" then
        return "战力 +" .. (25 + 25 * rank) .. "%，减伤 " .. (10 * rank) .. "%"
    end
    return "作业 +" .. (15 * rank) .. "%，搬运载量 +" .. (10 * rank) .. "%"
end

function M.Combat(pet)
    local c = pet.components
    local saved = c.pal_bond and c.pal_bond.data
    local rank = saved and saved.ward or 0
    if rank == 0 or not M.Eligible(pet.pal_species, "ward") or not c.pal_companion.owner
        or c.pal_sanity:IsShadow() then return 1, 0 end
    local stocked = c.pal_upkeep and (c.pal_upkeep.data.kit or 0) > 0
        and require("palcraft/readiness").CombatMultiplier(pet) > 1
    if not stocked then return 1.15, .05 end
    return 1.25 + .25 * rank, .1 * rank
end

function M.Armor(pet)
    local c = pet.components
    local modifiers = c.health and c.health.externalabsorbmodifiers
    if not modifiers then return end
    local _, reduction = M.Combat(pet)
    if pet._pc_ward_absorb == reduction then return end
    pet._pc_ward_absorb = reduction
    if reduction > 0 then modifiers:SetModifier(pet, reduction, "pc_ward")
    else modifiers:RemoveModifier(pet, "pc_ward") end
end

function M.WorkRank(pet)
    local component = pet.components.pal_bond
    local saved = component and component.data
    return saved and (saved.charge or 0) > 0 and saved.craft or 0
end

-- Consume only active labor, including short jobs that start and finish between upkeep ticks.
function M.Work(pet, kind, dt)
    local c = pet.components
    local saved = c.pal_bond and c.pal_bond.data
    if not saved or (saved.craft or 0) <= 0 or not activeRole(kind) or not dt or dt <= 0 then return 1 end
    if kind == "smelt" then
        local target = c.pal_worker.job and c.pal_worker.job.target
        local furnace = target and target.components.pal_furnace
        if not furnace or not furnace:CanSmelt() then return 1 end
    end
    local now = GetTime()
    if (saved.charge or 0) <= 0 and (pet._pc_refill or 0) <= now then
        pet._pc_refill = now + 10
        local base = c.pal_worker.base
        local economy = require("palcraft/economy")
        if base and base:IsValid() and c.pal_companion.owner
            and pet:GetDistanceSqToInst(base) <= base.components.pal_base_terminal.radius ^ 2
            and economy.SpendSources(economy.WarehouseSources(c.pal_companion.owner, base), M.Upkeep) then
            saved.charge = 1
            if c.pal_career then c.pal_career:AddMetric("materials_consumed", 4) end
        end
    end
    if (saved.charge or 0) <= 0 then return 1 end
    saved.charge = math.max(0, saved.charge - require("palcraft/calendar").ToDays(dt))
    return 1 + .15 * saved.craft
end

function M.Imprint(pet, base, player, token)
    local component = pet.components.pal_bond
    if not component or component.busy or not component:CanManage(player)
        or not require("palcraft/access").CanUse(base, player.userid) then return "请由伙伴主人打造铭印。" end
    if type(token) ~= "string" or #token > 6 then return "请重新选择铭印。" end
    if pet:GetDistanceSqToInst(base.inst) > base.radius ^ 2 then return "伙伴回到营地后才能打造。" end
    local mark, target = token:match("^(%a+)([123])$")
    target = tonumber(target)
    if not M.Eligible(pet.pal_species, mark) then return "这只伙伴不适用该铭印。" end
    local saved, spec = component.data, M.Specs[mark]
    if (saved[mark] or 0) + 1 ~= target then return "铭印等级已变，请重新查看。" end
    if require("palcraft/bond_data").Level(saved.xp) < M.Tiers[target] then
        return "伙伴达到 " .. M.Tiers[target] .. " 级后再来打造。"
    end
    component.busy = true
    local paid = require("palcraft/economy").SpendExplicit(player.userid, spec.prices[target], base.inst)
    component.busy = nil
    if not paid then return "材料不足，查看铭印下方的材料缺口。" end
    saved[mark] = target
    if mark == "craft" then saved.charge = 1 end
    M.Armor(pet)
    return spec.name .. "已升至 " .. target .. " 阶。" ..
        (mark == "ward" and "战备由补给仓提供，不重复收费。" or "附带 1 个工作日用量。")
end

return M
