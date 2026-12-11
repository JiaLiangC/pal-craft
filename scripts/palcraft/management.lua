local registry = require("palcraft/registry")
local catalog = require("palcraft/career_data")
local rules = require("palcraft/rules")
local tuning = require("palcraft/tuning")
local calendar = require("palcraft/calendar")
local M = {}

local function stationName(inst)
    return STRINGS.NAMES[string.upper(inst.prefab)] or catalog.RoleNames[inst.components.pal_workplace.role] or "岗位"
end
local function staffNames(list)
    local names = {}
    for _, id in ipairs(list) do
        local pet = registry.Pal(id)
        names[#names + 1] = pet ~= nil and pet.components.pal_career:Name() or ("离岗·" .. id:sub(-4))
    end
    return table.concat(names, "、")
end
function M.Snapshot(base, message)
    local budget = require("palcraft/economy").Budget(base.owner)
    local result = { id = base.id, mode = base.mode, rations = base.rations, rest = base.rest_policy,
        pacing = (function()
            local rules = require("palcraft/balance")
            return { warning = rules.WARNING_TIME, strike = rules.STRIKE_TIME, desert = rules.DESERT_TIME,
                stable = rules.STABLE_TIME, recover = rules.RETURN_WINDOW }
        end)(),
        support = { used = budget.used, capacity = budget.capacity, housing = budget.housing, food = budget.food },
        message = message or "选择伙伴和岗位，再进行安排。", pals = {}, stations = {}, archive = {} }
    local society = TheWorld.components.pal_society
    if society ~= nil then
        for i = #society.archive, 1, -1 do
            local entry = society.archive[i]
            if entry.owner == base.owner and #result.archive < 10 then
                result.archive[#result.archive + 1] = "第" .. (entry.day + 1) .. "天 " .. entry.name .. "（" .. entry.species .. "）\n"
                    .. catalog.Events[entry.reason] .. (entry.returned and "，后来已被追回。" or "。")
            end
        end
    end
    for pet in registry.Members() do
        local career = pet.components.pal_career
        if pet:IsValid() and career ~= nil and pet.components.pal_companion.owner == base.owner
            and not pet.components.health:IsDead() and not pet.components.pal_sanity:IsShadow()
            and pet:GetDistanceSqToInst(base.inst) <= base.radius ^ 2 and #result.pals < 24 then
            local profile, skills, journal = career.profile, {}, {}
            local best, bestxp = profile.preferred or "haul", 0
            for _, role in ipairs(catalog.Roles) do
                if pet.components.pal_worker:Level(role) > 0 then
                    local xp = profile.xp[role] or 0
                    skills[#skills + 1] = catalog.RoleNames[role] .. " " .. catalog.SkillLevel(xp) .. "档熟练 / " .. calendar.FormatSeconds(xp)
                    if xp > bestxp then best, bestxp = role, xp end
                end
            end
            local rank = catalog.SkillLevel(bestxp)
            local balance = require("palcraft/balance")
            local cost = balance.Species(pet.pal_species.id)
            local upkeep = pet.components.pal_upkeep
            local title = ({ "新手", "熟手", "老手", "老师傅" })[rank + 1] .. "·" .. catalog.RoleNames[best]
            local buddy = career:Buddy()
            local station, home = career:GetStation(), career:GetHome()
            for _, entry in ipairs(profile.journal) do
                journal[#journal + 1] = "第" .. (entry.day + 1) .. "天 " .. catalog.Events[entry.event]
                    .. (entry.detail ~= nil and "：" .. entry.detail or "")
            end
            result.pals[#result.pals + 1] = { id = profile.id, name = career:Name(), species = pet.pal_species.name,
                status = career:StatusText(), personality = catalog.Personalities[profile.personality].name,
                preference = catalog.RoleNames[profile.preferred] or "自由分工", satisfaction = career.satisfaction, mood = career.mood,
                hunger = math.floor(pet.components.pal_sanity.hunger), sanity = math.floor(pet.components.pal_sanity.sanity),
                shift = profile.shift, station = station ~= nil and stationName(station) or "自由分工",
                home = home ~= nil and stationName(home) or "未分配", title = title,
                favorite = STRINGS.NAMES[string.upper(profile.favorite)] or profile.favorite,
                buddy = buddy ~= nil and buddy.components.pal_career:Name() or (profile.buddy ~= nil and "搭档暂时不在附近" or "暂无"),
                grief = calendar.Round(calendar.ToDays(profile.grief)), day = profile.day + 1,
                work = calendar.Round(calendar.ToDays(profile.daily.work)), commute = calendar.Round(calendar.ToDays(profile.daily.commute)),
                rest = calendar.Round(calendar.ToDays(profile.daily.rest)),
                production = profile.totals.production, transported = profile.totals.transported, battles = profile.totals.battles,
                rescues = profile.totals.rescues, skills = skills, journal = journal,
                points = cost.points, food_rate = cost.food, license = balance.CostText(cost.license),
                maintenance = balance.CostText(cost.maintenance), interval = cost.interval or 0,
                wear = upkeep ~= nil and calendar.Round(upkeep.data.work) or 0,
                shortage = upkeep ~= nil and calendar.Round(upkeep.data.low) or 0,
                labor = upkeep ~= nil and upkeep.state or 0,
                trait_details = (function()
                    local result, pool = {}, require("palcraft/traits").Pool
                    local colors = { gold = "金", white = "白", red = "红" }
                    for _, id in ipairs(pet.components.pal_genetics.traits) do
                        local trait = pool[id]
                        result[#result + 1] = "【" .. colors[trait.color] .. "】" .. trait.name .. "\n" .. trait.description
                    end
                    return result
                end)(),
                main_role = catalog.RoleNames[pet.pal_species.primary], strength = pet.pal_species.ecology.strength,
                weakness = pet.pal_species.ecology.weakness, carry = pet.pal_species.ecology.carry, has_haul = pet.components.pal_worker:Level("haul") > 0,
                liked_meal = profile.liked_meal and profile.meal_age < calendar.ToSeconds(1),
                diet = ({ herbivore = "植食", carnivore = "肉食", omnivore = "杂食", mineral = "矿食", mechanical = "机械能源" })[pet.pal_species.ecology.diet],
                supply_efficiency = upkeep ~= nil and math.floor(upkeep:Efficiency() * 100) or 100,
                habitat_efficiency = math.floor(require("palcraft/ecology").WorkMultiplier(pet) * 100),
                adaptations = (function()
                    local result = {}
                    for _, role in ipairs(catalog.Roles) do
                        local level = pet.components.pal_worker:Level(role)
                        if level > 0 then result[#result + 1] = catalog.RoleNames[role] .. " Lv" .. level end
                    end
                    return result
                end)() }
        end
    end
    for station in registry.Stations() do
        local workplace = station.components.pal_workplace
        if station:IsValid() and workplace.base == base.id and station:GetDistanceSqToInst(base.inst) <= base.radius ^ 2
            and #result.stations < 32 then
            result.stations[#result.stations + 1] = { id = workplace.id, name = stationName(station), role = workplace.role,
                role_name = catalog.RoleNames[workplace.role], capacity = workplace.capacity, priority = workplace.priority,
                quality = workplace.quality, configurable = workplace.configurable == true,
                primary = staffNames(workplace.primary), reserve = staffNames(workplace.reserve), residents = staffNames(workplace.residents) }
        end
    end
    table.sort(result.pals, function(a, b) return a.id < b.id end)
    table.sort(result.stations, function(a, b) return a.id < b.id end)
    return result
end

function M.Authorize(player, baseid)
    if not rules.AlivePlayer(player) or not catalog.ValidID(baseid) then return nil end
    local inst = registry.Base(baseid)
    if inst == nil or inst.components.pal_base_terminal.owner ~= player.userid
        or inst:GetDistanceSqToInst(player) > 12 ^ 2 then return nil end
    return inst.components.pal_base_terminal
end
function M.Handle(player, baseid, operation, palid, stationid)
    local base = M.Authorize(player, baseid)
    if base == nil then return { closed = true, message = "请在自己的监工台附近管理基地。" } end
    if type(operation) ~= "string" or #operation > 24 then return M.Snapshot(base, "无效操作。") end
    if operation == "refresh" then return M.Snapshot(base) end
    if operation == "mode" then base:CycleMode(player) return M.Snapshot(base, "工作制度已调整。") end
    if operation == "rations" then base.rations = base.rations % 3 + 1 return M.Snapshot(base, "口粮待遇已调整，所需食物由食槽实际提供。") end
    if operation == "rest" then base.rest_policy = base.rest_policy % 3 + 1 return M.Snapshot(base, "轮休时长已调整。") end

    local pet = catalog.ValidID(palid) and registry.Pal(palid) or nil
    if pet ~= nil and (pet.components.pal_companion.owner ~= player.userid or pet:GetDistanceSqToInst(base.inst) > base.radius ^ 2
        or pet.components.pal_sanity:IsShadow()) then pet = nil end
    local station = catalog.ValidID(stationid) and registry.Station(stationid) or nil
    if station ~= nil and (station.components.pal_workplace.base ~= base.id or station:GetDistanceSqToInst(base.inst) > base.radius ^ 2) then station = nil end
    local workplace = station ~= nil and station.components.pal_workplace or nil
    local career = pet ~= nil and pet.components.pal_career or nil
    local message = "操作未完成，请选择有效伙伴或岗位。"

    if operation == "assign" or operation == "reserve" then
        if pet ~= nil and workplace ~= nil then
            if operation == "reserve" and workplace.role == "home" then return M.Snapshot(base, "住所没有替补编制。") end
            if pet.components.pal_worker.base ~= nil and pet.components.pal_worker.base ~= base.inst then
                return M.Snapshot(base, "请先解除伙伴在其他基地的驻守。")
            end
            local count = 0
            for worker in pairs(base.workers) do
                if worker:IsValid() and worker.components.pal_worker.base == base.inst then count = count + 1 end
            end
            if pet.components.pal_worker.base ~= base.inst and count >= tuning.BASE_MAX_WORKERS then return M.Snapshot(base, "基地编制已满。") end
            local ok, reason = workplace:Assign(pet, operation == "reserve")
            if ok then
                pet.components.pal_worker:SetFollowOnly(false)
                pet.components.pal_worker.base = base.inst
                base.workers[pet] = true
                message = workplace.role == "home" and "住所已分配。" or "岗位已安排，休息或换班时由替补补位。"
            else message = reason end
        end
    elseif operation == "unassign" and career ~= nil then
        local old = registry.Station(career.profile.station)
        if old ~= nil then old.components.pal_workplace:Unassign(career.profile.id) end
        career.profile.station = nil
        pet.components.pal_worker:CancelJob()
        message = "伙伴已恢复自由分工。"
    elseif operation == "home_unassign" and career ~= nil then
        local old = registry.Station(career.profile.home)
        if old ~= nil then old.components.pal_workplace:Unassign(career.profile.id) end
        career.profile.home = nil
        message = "住所已解除。"
    elseif operation == "shift" and career ~= nil then
        if career.profile.shift == "day" and not pet.pal_species.ecology.nocturnal and not pet.components.pal_genetics:Has("perpetual") then
            message = "这个物种需要永动机词条才能上夜班。"
        else
            career.profile.shift = career.profile.shift == "day" and "night" or "day"
            pet.components.pal_worker:CancelJob()
            message = "班次已调整。"
        end
    elseif operation == "priority" and workplace ~= nil then
        workplace.priority = workplace.priority % 3 + 1
        message = "岗位优先级已调整。"
    elseif operation == "capacity" and workplace ~= nil then
        local fixed = workplace.role == "cool" or workplace.role == "kindle" or workplace.role == "home"
        local maximum = fixed and 1 or 2
        if maximum == 1 then message = "这个岗位只支持一个编制。"
        elseif workplace.capacity == 2 and (#workplace.primary > 1 or #workplace.reserve > 1) then message = "先清理多余编制，再缩减岗位。"
        else workplace.capacity = workplace.capacity == 1 and 2 or 1 message = "岗位编制已调整。" end
    elseif operation == "role" and workplace ~= nil then
        if not workplace.configurable then message = "设施工种固定，请使用岗位牌安排其他工种。"
        else
            local index = 1
            for i, role in ipairs(catalog.Roles) do if role == workplace.role then index = i break end end
            workplace:Clear()
            workplace.role = catalog.Roles[index % #catalog.Roles + 1]
            message = "岗位牌已换工种，原员工恢复自由分工。"
        end
    elseif operation == "upgrade" and workplace ~= nil then
        if workplace.role ~= "home" then message = "请选择住所进行改善。"
        elseif workplace.quality >= 2 then message = "住所已经改善过。"
        elseif player.components.inventory:Has("boards", 2) and player.components.inventory:Has("cutgrass", 4) then
            player.components.inventory:ConsumeByName("boards", 2)
            player.components.inventory:ConsumeByName("cutgrass", 4)
            workplace.quality = 2
            message = "住所已改善：提高舒适度、休息恢复并减轻雨天不满。"
        else message = "改善住所需要两块木板和四份草。" end
    elseif operation == "clear" and workplace ~= nil then
        workplace:Clear()
        message = "岗位编制或住所入住名单已清空。"
    end
    return M.Snapshot(base, message)
end
return M
