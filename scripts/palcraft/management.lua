local registry = require("palcraft/registry")
local catalog = require("palcraft/career_data")
local rules = require("palcraft/rules")
local tuning = require("palcraft/tuning")
local calendar = require("palcraft/calendar")
local access = require("palcraft/access")
local marks = require("palcraft/imprints")
local M = {}
local homeCost = {boards = 2, cutgrass = 4}
local function costs(sources, cost)
    local rows, ready = {}, true
    for id, needed in pairs(cost) do
        local count = require("palcraft/economy").Count(sources, id)
        local missing = math.max(0, needed - count)
        local name = STRINGS.NAMES[id:upper()] or id
        rows[#rows + 1] = name .. "  " .. count .. " / " .. needed .. (missing > 0 and "  差 " .. missing or "  齐了")
        if missing > 0 then ready = false end
    end
    table.sort(rows)
    return { ready = ready, text = table.concat(rows, "\n") }
end

-- The inventory part of a quote must be private to this particular viewer.
local function quote(result, base, viewer)
    if not viewer or result.closed then return result end
    result.revivals = require("palcraft/revival").Snapshot(base, viewer)
    local society = TheWorld.components.pal_society
    local archive = society and society.archive or {}
    for i = #archive, 1, -1 do
        local entry = archive[i]
        if entry.owner == viewer.userid then
            result.archive[#result.archive + 1] = "第" .. (entry.day + 1) .. "天 " .. entry.name .. "（" .. entry.species .. "）\n"
                .. catalog.Events[entry.reason] .. (entry.returned and "，后来已被追回。" or "。")
            if #result.archive == 10 then break end
        end
    end
    local economy = require("palcraft/economy")
    for _, entry in ipairs(result.pals) do
        if not entry.assigned and entry.owner == viewer.userid then
            local pet = registry.Pal(entry.id)
            entry.order_distant = pet == nil or pet:GetDistanceSqToInst(viewer) > 6 ^ 2
                or access.BaseFor(pet, viewer.userid) ~= base.inst
        end
    end
    local nextLevel = tuning.BASE_LEVELS[result.level + 1]
    result.home_quote = costs(economy.ExplicitSources(viewer.userid, viewer), homeCost)
    if nextLevel and viewer.userid == base.owner then
        result.upgrade_quote = costs(economy.ExplicitSources(viewer.userid, base.inst), nextLevel.upgrade)
    end
    local sources = economy.ExplicitSources(viewer.userid, base.inst)
    local prices = {}
    for _, entry in ipairs(result.pals) do
        if entry.bond and entry.owner == viewer.userid then
            entry.mark_quotes = {}
            local def = require("palcraft/species").Get(entry.species_id)
            for _, id in ipairs(marks.Order) do
                local target = (entry.bond[id] or 0) + 1
                local cost = marks.Specs[id].prices[target]
                if cost and marks.Eligible(def, id) then
                    local key = id .. target
                    if not prices[key] then prices[key] = costs(sources, cost) end
                    entry.mark_quotes[id] = prices[key]
                end
            end
        end
    end
    return result
end

local function localStation(base, station)
    return station ~= nil and require("palcraft/routes").Managed(base, station)
end

local function localPet(base, pet)
    return pet ~= nil and pet:IsValid() and not pet.components.health:IsDead()
        and not pet.components.pal_sanity:IsShadow()
        and access.CanUse(base, pet.components.pal_companion.owner)
        and (pet.components.pal_worker.base == base.inst
            or (pet.components.pal_worker.base == nil and pet:GetDistanceSqToInst(base.inst) <= base.radius ^ 2))
end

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
local function withFollowerCount(result, userid)
    if not result.closed then
        result.followers = registry.CountFollowing(userid)
        result.follower_limit = registry.FollowerLimit(userid)
    end
    return result
end
function M.Snapshot(base, message, viewer)
    local budget = require("palcraft/economy").Budget(base.owner, base.inst, true)
    local result = { id = base.id, mode = base.mode, rations = base.rations, rest = base.rest_policy,
        level = base.level or 1, worker_limit = base:WorkerLimit(), owner = base.owner, day_length = calendar.SecondsPerDay(),
        upgrade_cost = tuning.BASE_LEVELS[(base.level or 1) + 1] ~= nil
            and require("palcraft/balance").CostText(tuning.BASE_LEVELS[(base.level or 1) + 1].upgrade) or "已达最高等级",
        members = {}, workshops = {}, alerts = {}, report = { production = 0, transported = 0,
            work = 0, commute = 0, rest = 0, wait = 0, food_consumed = 0,
            materials_consumed = 0, workers = 0, waiting = {} },
        pacing = (function()
            local rules = require("palcraft/balance")
            return { warning = rules.WARNING_TIME, strike = rules.STRIKE_TIME, desert = rules.DESERT_TIME,
                stable = rules.STABLE_TIME, recover = rules.RETURN_WINDOW }
        end)(),
        support = { used = budget.used, capacity = budget.capacity, housing = budget.housing, food = budget.food,
            food_days = budget.food_days, food_balance = budget.food_balance,
            daily_consumption = budget.daily_consumption or 0, daily_production = budget.daily_production or 0 },
        message = message, pals = {}, stations = {}, archive = {}, revivals = {}, role_summary = {},
        base_tiles = base.radius / 4, forestry = { target = base.wood_target or 80, replant = base.replant ~= false,
            stock = require("palcraft/forestry").Stock(base) } }
    result.routes = require("palcraft/routes").Snapshot(base)
    result.logistics = require("palcraft/logistics").Snapshot(base)
    result.readiness = require("palcraft/readiness").Snapshot(base)
    if result.readiness.alert then result.alerts[#result.alerts + 1] = result.readiness.alert end
    local areas = {}
    for _, area in ipairs(result.routes) do areas[area.id] = area end
    for _, role in ipairs(catalog.Roles) do result.role_summary[role] = { facilities = 0, assigned = 0 } end
    for _, player in ipairs(AllPlayers) do
        if player:IsValid() and player.userid ~= nil and player.userid ~= base.owner
            and player:GetDistanceSqToInst(base.inst) <= 12 ^ 2 then
            result.members[#result.members + 1] = { id = player.userid,
                name = player.GetDisplayName ~= nil and player:GetDisplayName() or player.userid,
                authorized = access.CanUse(base, player.userid) }
        end
    end
    for userid, enabled in pairs(base.members or {}) do
        local found = false
        for _, member in ipairs(result.members) do if member.id == userid then found = true break end end
        if enabled and not found then result.members[#result.members + 1] = { id = userid, name = userid, authorized = true } end
    end
    table.sort(result.members, function(a, b) return a.id < b.id end)
    for supply in registry.Supplies() do
        local component = supply.components.pal_autosupply
        if supply:IsValid() and component ~= nil and access.BaseFor(supply, base.owner) == base.inst
            and access.CanShare(base.inst, supply) then
            local status = component:GetStatus()
            local inventory = {}
            for _, entry in ipairs(tuning.AUTOSUPPLY_RECIPES) do
                inventory[entry.output] = require("palcraft/items").Count(supply.components.container, entry.output)
            end
            result.workshops[#result.workshops + 1] = { id = tostring(supply.GUID), status = status.status,
                inventory = inventory, available = status.available, enabled = status.enabled, produced = status.produced,
                recipe = status.recipe, progress = status.progress, remaining_time = status.remaining_time,
                reserved = status.reserved, missing = status.missing,
                missing_text = type(status.missing) == "table" and next(status.missing) ~= nil
                    and require("palcraft/balance").CostText(status.missing) or nil,
                targets = component:Targets() }
        end
    end
    table.sort(result.workshops, function(a, b) return a.id < b.id end)
    for pet in registry.Members() do
        local career = pet.components.pal_career
        if career ~= nil and localPet(base, pet) and #result.pals < 32 then
            local profile, skills, journal, skill_days = career.profile, {}, {}, {}
            local report = result.report
            if pet.components.pal_worker.base == base.inst then
                report.workers = report.workers + 1
                for _, metric in ipairs({ "work", "commute", "rest", "production", "transported", "wait", "food_consumed", "materials_consumed" }) do
                    report[metric] = report[metric] + (profile.daily[metric] or 0)
                end
                if not pet.components.pal_worker.working then
                    report.waiting[career.status] = (report.waiting[career.status] or 0) + 1
                end
            end
            local primary = pet.pal_species.primary
            for _, role in ipairs(catalog.Roles) do
                if pet.components.pal_worker:Level(role) > 0 then
                    local xp = profile.xp[role] or 0
                    skills[#skills + 1] = catalog.RoleNames[role] .. " " .. catalog.SkillLevel(xp) .. "档熟练 / " .. calendar.FormatSeconds(xp)
                    skill_days[role] = calendar.Round(calendar.ToDays(xp))
                end
            end
            local rank = catalog.SkillLevel(profile.xp[primary] or 0)
            local balance = require("palcraft/balance")
            local cost = balance.Species(pet.pal_species.id)
            local upkeep = pet.components.pal_upkeep
            local title = ({ "新手", "熟手", "老手", "老师傅" })[rank + 1] .. "·" .. catalog.RoleNames[primary]
            local buddy = career:Buddy()
            local station, home = career:GetStation(), career:GetHome()
            local duty = career:DutySnapshot()
            local area = station and areas[station.components.pal_workplace.id]
            if duty.role ~= nil and result.role_summary[duty.role] ~= nil then
                result.role_summary[duty.role].assigned = result.role_summary[duty.role].assigned + 1
            end
            for _, entry in ipairs(profile.journal) do
                journal[#journal + 1] = "第" .. (entry.day + 1) .. "天 " .. catalog.Events[entry.event]
                    .. (entry.detail ~= nil and "：" .. entry.detail or "")
            end
            result.pals[#result.pals + 1] = { id = profile.id, name = career:Name(), species = pet.pal_species.name,
                base_id = base.id, area_name = area and area.name,
                at_camp = pet:GetDistanceSqToInst(base.inst) <= base.radius ^ 2,
                fighting = pet.components.combat.target ~= nil,
                can_night = pet.pal_species.ecology.nocturnal == true or pet.components.pal_genetics:Has("perpetual"),
                remote = pet:GetDistanceSqToInst(base.inst) > base.radius ^ 2,
                readiness = pet.components.pal_worker:Level("guard") > 0 and require("palcraft/readiness").Describe(pet) or nil,
                bond = pet.components.pal_bond ~= nil and require("palcraft/bond_data").Clean(pet.components.pal_bond.data) or nil,
                health = math.ceil(pet.components.health.currenthealth), maxhealth = pet.components.health.maxhealth,
                species_id = pet.pal_species.id, skill_days = skill_days, traits = pet.components.pal_genetics.traits,
                trait_states = require("palcraft/pccompanionprofile").TraitStates(pet),
                station_id = station ~= nil and station.components.pal_workplace.id or nil,
                hauler = station ~= nil and station.components.pal_workplace:Contains(station.components.pal_workplace.haulers, profile.id),
                home_id = home ~= nil and home.components.pal_workplace.id or nil,
                reserve = station ~= nil and station.components.pal_workplace:Contains(station.components.pal_workplace.reserve, profile.id),
                assigned = pet.components.pal_worker.base == base.inst, status_id = career.status,
                status = career:StatusText(), duty = duty, personality = catalog.Personalities[profile.personality].name,
                preference = catalog.RoleNames[profile.preferred] or "自由分工", satisfaction = career.satisfaction, mood = career.mood,
                hunger = math.floor(pet.components.pal_sanity.hunger), sanity = math.floor(pet.components.pal_sanity.sanity),
                shift = profile.shift, station = duty.label .. (station ~= nil and (" · " .. (area and area.name or stationName(station))) or ""),
                home = home ~= nil and stationName(home) or "未分配", title = title,
                favorite = STRINGS.NAMES[string.upper(profile.favorite)] or profile.favorite,
                buddy = buddy ~= nil and buddy.components.pal_career:Name() or (profile.buddy ~= nil and "搭档暂时不在附近" or "暂无"),
                grief = calendar.Round(calendar.ToDays(profile.grief)), day = profile.day + 1,
                work = calendar.Round(calendar.ToDays(profile.daily.work)), commute = calendar.Round(calendar.ToDays(profile.daily.commute)),
                rest = calendar.Round(calendar.ToDays(profile.daily.rest)),
                production = profile.totals.production, transported = profile.totals.transported, battles = profile.totals.battles,
                rescues = profile.totals.rescues, skills = skills, journal = journal,
                points = cost.points, food_rate = require("palcraft/value").FoodRate(pet), license = balance.CostText(cost.license),
                following = pet.components.pal_worker.followonly == true,
                overwork = calendar.Round(pet.components.pal_sanity.overwork or 0),
                shadow_risk = pet.components.pal_sanity.shadow_risk == true,
                owner = pet.components.pal_companion.owner,
                adventure = pet.pal_species.adventure or "随行协战，保留本物种食性与环境偏好。",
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
                weakness = pet.pal_species.ecology.weakness, carry = require("palcraft/bond_data").Carry(pet), has_haul = pet.components.pal_worker:Level("haul") > 0,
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
            if pet.components.pal_sanity.shadow_risk then
                result.alerts[#result.alerts + 1] = "过劳风险：" .. career:Name() .. "，请停止高压并安排休养。"
            end
        end
    end
    for station in registry.Stations() do
        local workplace = station.components.pal_workplace
        if localStation(base, station) and #result.stations < 64 then
            local x, _, z = station.Transform:GetWorldPosition()
            local distance = math.floor(math.sqrt(base.inst:GetDistanceSqToInst(station)) / 4 * 10) / 10
            if result.role_summary[workplace.role] ~= nil then
                result.role_summary[workplace.role].facilities = result.role_summary[workplace.role].facilities + 1
            end
            result.stations[#result.stations + 1] = { id = workplace.id,
                sign_name = workplace.configurable and require("palcraft/place_names").Name(workplace) or nil,
                name = (areas[workplace.id] and areas[workplace.id].name or stationName(station) .. " · " .. workplace.id:sub(-4)) .. " · " .. distance .. "格", role = workplace.role,
                x = x, z = z, radius_tiles = workplace.radius_tiles, forest_mode = workplace.forest_mode,
                remote = station:GetDistanceSqToInst(base.inst) > base.radius ^ 2,
                role_name = catalog.RoleNames[workplace.role], capacity = workplace.capacity, priority = workplace.priority,
                quality = workplace.quality, configurable = workplace.configurable == true,
                primary_count = #workplace.primary, reserve_count = #workplace.reserve, resident_count = #workplace.residents,
                hauler_count = #(workplace.haulers or {}),
                primary = staffNames(workplace.primary), reserve = staffNames(workplace.reserve), residents = staffNames(workplace.residents) }
        end
    end
    table.sort(result.pals, function(a, b)
        if a.assigned ~= b.assigned then return a.assigned end
        return a.id < b.id
    end)
    for _, pal in ipairs(result.pals) do
        if not pal.assigned then
            if result.report.workers >= result.worker_limit then
                pal.entry_block = "驻守位已满。先调离一位伙伴，或升级基地。"
            elseif budget.used + pal.points > budget.capacity then
                pal.entry_block = "还差 " .. (budget.used + pal.points - budget.capacity) .. " 点后勤。请升级或调整驻守人员。"
            end
        end
    end
    table.sort(result.stations, function(a, b)
        if a.role ~= b.role and (a.role == "home" or b.role == "home") then return b.role == "home" end
        return a.id < b.id
    end)
    local elapsed = result.report.work + result.report.commute
    result.report.commute_percent = elapsed > 0 and math.floor(result.report.commute / elapsed * 100) or 0
    for status, count in pairs(result.report.waiting) do
        if status == "raw_materials" or status == "storage_full" or status == "blocked"
            or status == "no_food" or status == "maintenance" or status == "strike" then
            result.alerts[#result.alerts + 1] = (catalog.Status[status] or status) .. "：" .. count .. "只"
        end
    end
    if type(budget.food_days) == "number" and (budget.daily_consumption or 0) > 0 and budget.food_days < 2 then
        result.alerts[#result.alerts + 1] = "通用饲料不足两天当量，请检查其他食品与原料。"
    end
    if result.report.commute_percent >= 40 then result.alerts[#result.alerts + 1] = "通勤占比较高，可将仓库、食槽和岗位靠近。" end
    table.sort(result.alerts)
    return quote(withFollowerCount(result, viewer and viewer.userid or base.owner), base, viewer)
end

function M.Authorize(player, baseid)
    if not rules.AlivePlayer(player) or not catalog.ValidID(baseid) then return nil end
    local inst = registry.Base(baseid)
    if inst == nil or not access.CanUse(inst, player.userid)
        or inst:GetDistanceSqToInst(player) > 12 ^ 2 then return nil end
    return inst.components.pal_base_terminal
end
local function handle(player, baseid, operation, palid, stationid)
    local base = M.Authorize(player, baseid)
    if base == nil then return { closed = true, message = "请在自己的监工台附近管理基地。" } end
    if type(operation) ~= "string" or #operation > 24 then return M.Snapshot(base, "无效操作。") end
    if operation == "refresh" then return M.Snapshot(base) end
    if type(palid) ~= "string" or type(stationid) ~= "string" or #palid > 128 or #stationid > 128 then
        return M.Snapshot(base, "参数无效，请刷新后重试。")
    end
    if operation == "revive_start" or operation == "revive_claim" then
        if not catalog.ValidID(palid) then return M.Snapshot(base, "请重新选择要复活的伙伴。") end
        return M.Snapshot(base, require("palcraft/revival").Handle(base, player, operation, palid))
    elseif operation:sub(1, 6) == "route_" then
        return M.Snapshot(base, require("palcraft/routes").Handle(base, player, operation, palid, stationid))
    elseif operation:sub(1, 10) == "warehouse_" then
        return M.Snapshot(base, require("palcraft/logistics").Handle(base, player, operation, palid, stationid))
    elseif operation:sub(1, 10) == "readiness_" then
        return M.Snapshot(base, require("palcraft/readiness").Handle(base, player, operation, palid, stationid))
    end
    if operation == "wood_target" then
        local targets = { [0] = 40, [40] = 80, [80] = 160, [160] = 0 }
        if palid == "" then base.wood_target = targets[base.wood_target or 80] or 80
        elseif targets[tonumber(palid)] then base.wood_target = tonumber(palid)
        else return M.Snapshot(base, "木材目标可选 40、80、160 或不限。") end
        return M.Snapshot(base, base.wood_target == 0 and "木材目标已设为不限量。" or ("木材达到 " .. base.wood_target .. " 根后停止伐木。"))
    end
    if operation == "replant" then
        base.replant = base.replant == false
        return M.Snapshot(base, base.replant and "已开启补种：只消耗种子箱内对应树种，无种子时跳过。" or "已关闭自动补种。")
    end
    if operation == "policy" then
        if stationid ~= "1" and stationid ~= "2" and stationid ~= "3" then return M.Snapshot(base, "无效制度。") end
        local choice = tonumber(stationid)
        if palid == "mode" then
            if player.userid ~= base.owner then return M.Snapshot(base, "只有基地主人可以切换全基地制度。") end
            if choice == 3 and base.level < 2 then return M.Snapshot(base, "二级基地开放极限 996。") end
            base.mode = choice
            base.inst._pal_mode:set(choice)
            for worker in pairs(base.workers) do
                if worker:IsValid() and worker.components.pal_worker.base == base.inst then worker.components.pal_sanity.mode = choice end
            end
        elseif palid == "rations" then base.rations = choice
        elseif palid == "rest" then base.rest_policy = choice
        else return M.Snapshot(base, "无效制度。") end
        return M.Snapshot(base, "营地制度已更新。")
    end
    if operation == "mode" then
        local ok = base:CycleMode(player)
        return M.Snapshot(base, ok and "工作制度已调整。" or "只有基地主人可以切换全基地制度。")
    end
    if operation == "rations" then base.rations = base.rations % 3 + 1 return M.Snapshot(base, "口粮待遇已调整，所需食物由食槽实际提供。") end
    if operation == "rest" then base.rest_policy = base.rest_policy % 3 + 1 return M.Snapshot(base, "轮休时长已调整。") end
    if operation == "base_upgrade" then
        local ok, reason = base:Upgrade(player)
        local messages = { MAX_LEVEL = "基地已达到最高等级。", MISSING_MATERIALS = "升级材料不足，请补充本地补给箱或随身库存。",
            NO_PERMISSION = "只有基地主人可以升级基地。" }
        return M.Snapshot(base, ok and "基地升级完成，编制与生产能力已提升。" or messages[reason] or "暂时无法升级基地。")
    end
    if operation == "member" then
        if base.owner ~= player.userid or type(palid) ~= "string" or #palid > 128 or palid == base.owner then
            return M.Snapshot(base, "只有基地主人可以授权成员。")
        end
        local enabled = base.members ~= nil and base.members[palid] == true
        local nearby = false
        for _, candidate in ipairs(AllPlayers) do
            if candidate.userid == palid and candidate:IsValid() and candidate:GetDistanceSqToInst(base.inst) <= 12 ^ 2 then nearby = true break end
        end
        if not enabled and not nearby then return M.Snapshot(base, "新成员需在监工台附近接受授权。") end
        local ok = base:SetMember(palid, not enabled)
        return M.Snapshot(base, ok == false and "成员名额已满或成员无效。" or (enabled and "成员授权已撤销。" or "已授权共用本地设施、补给与岗位；伙伴归属保持个人所有。"))
    end
    if operation == "supply_target" or operation == "supply_more" or operation == "supply_less" or operation == "supply_pause" then
        local names = { ration = "pc_pal_ration", toolkit = "pc_pal_toolkit", spirit = "pc_pal_spiritfeed" }
        local prefab = names[palid]
        for supply in registry.Supplies() do
            local component = supply.components.pal_autosupply
            if supply:IsValid() and component ~= nil and tostring(supply.GUID) == stationid
                and access.BaseFor(supply, base.owner) == base.inst and access.CanShare(base.inst, supply) then
                if operation == "supply_pause" then
                    component.enabled = not component.enabled
                    return M.Snapshot(base, component.enabled and "补给台已恢复生产。" or "已暂停加工，当前进度保留。")
                end
                if prefab == nil then return M.Snapshot(base, "未找到对应配方。") end
                local targets = component:Targets()
                local current = targets[prefab] or 0
                local next_target = current + (operation == "supply_less" and -4 or 4)
                if operation == "supply_target" and current >= 40 then next_target = 0 end
                component:SetTarget(prefab, next_target)
                return M.Snapshot(base, "制作目标已调整，达到目标后自动停止。")
            end
        end
        return M.Snapshot(base, "自动补给台不在当前基地，或未获授权。")
    end

    if operation == "auto_all" then
        if player.userid ~= base.owner then return M.Snapshot(base, "只有基地主人可以重置全基地排班。") end
        for current in registry.Stations() do
            if localStation(base, current) and current.components.pal_workplace.role ~= "home" then
                current.components.pal_workplace:Clear()
            end
        end
        for current in pairs(base.workers) do
            if current:IsValid() and current.components.pal_worker.base == base.inst then current.components.pal_career:SetDuty(nil, "auto") end
        end
        return M.Snapshot(base, "本基地工作岗位已恢复自动派工，住所不变。")
    end
    local pet = catalog.ValidID(palid) and registry.Pal(palid) or nil
    if not localPet(base, pet) then pet = nil end
    if operation == "open_orders" then
        if not pet or pet.components.pal_companion.owner ~= player.userid then
            return M.Snapshot(base, "只能给自己在本营地的伙伴下令。")
        end
        if not require("palcraft/quick").Open(player, pet, base) then
            return M.Snapshot(base, "请靠近伙伴，或先安排它在本营地驻守。")
        end
        return M.Snapshot(base)
    end
    if operation == "duty_only" or operation == "duty_prefer" or operation == "duty_auto" then
        if pet == nil then return M.Snapshot(base, "伙伴不在当前基地，请先查看伙伴位置。") end
        local mode = operation == "duty_only" and "only" or operation == "duty_prefer" and "prefer" or "auto"
        if mode ~= "auto" and (catalog.RoleNames[stationid] == nil or pet.components.pal_worker:Level(stationid) <= 0) then
            return M.Snapshot(base, "伙伴不具备该工种适应性。")
        end
        local ok, reason = pet.components.pal_worker:SetFollowOnly(false, base.inst)
        if not ok then return M.Snapshot(base, require("palcraft/strings").Messages[reason] or "无法加入当前基地。") end
        local _, message = pet.components.pal_career:SetDuty(stationid, mode)
        base.nextscan = 0
        base:Dispatch()
        return M.Snapshot(base, message .. " " .. pet.components.pal_career:StatusText())
    end
    if operation == "imprint" or operation == "equip" or operation == "unequip" or operation == "specialize" then
        if pet == nil or pet.components.pal_bond == nil or type(stationid) ~= "string" then
            return M.Snapshot(base, "伙伴不在当前基地。")
        end
        local bond = pet.components.pal_bond
        if operation == "imprint" then
            return M.Snapshot(base, marks.Imprint(pet, base, player, stationid))
        end
        if operation ~= "specialize" and pet:GetDistanceSqToInst(base.inst) > base.radius ^ 2 then
            return M.Snapshot(base, "伙伴在外作业，回到基地后才能更换装备。")
        end
        local action = operation == "equip" and bond.Equip or operation == "specialize" and bond.Specialize or bond.Unequip
        local _, message = action(bond, player, stationid)
        return M.Snapshot(base, message)
    end
    local station = catalog.ValidID(stationid) and registry.Station(stationid) or nil
    if not localStation(base, station) then station = nil end
    local workplace = station ~= nil and station.components.pal_workplace or nil
    local career = pet ~= nil and pet.components.pal_career or nil
    local message = "操作未完成，请选择有效伙伴或岗位。"

    if operation == "radius_set" and workplace ~= nil then
        local ok = workplace:SetRadius(tonumber(palid))
        if ok then
            for _, list in ipairs({ workplace.primary, workplace.reserve, workplace.haulers }) do
                for _, id in ipairs(list) do
                    local current = registry.Pal(id)
                    if current ~= nil then current.components.pal_worker:CancelJob() end
                end
            end
            message = "工作半径已设为 " .. workplace.radius_tiles .. " 格，以岗位牌为中心。"
        else message = "只有岗位牌可以调整范围。" end
    elseif operation == "forest_mode" and workplace ~= nil then
        if workplace.configurable and workplace.role == "chop" then
            workplace.forest_mode = workplace.forest_mode == "protect" and "work" or "protect"
            message = workplace.forest_mode == "protect" and "已设为禁伐区，覆盖范围内的树木不会被伙伴砍伐。" or "已恢复伐木区。"
        else message = "请先把岗位牌设为伐木。" end
    elseif operation == "assign" or operation == "reserve" then
        if pet ~= nil and workplace ~= nil then
            if operation == "reserve" and workplace.role == "home" then return M.Snapshot(base, "住所没有替补编制。") end
            if pet.components.pal_worker.base ~= nil and pet.components.pal_worker.base ~= base.inst then
                return M.Snapshot(base, "请先解除伙伴在其他基地的驻守。")
            end
            local count = 0
            for worker in pairs(base.workers) do
                if worker:IsValid() and worker.components.pal_worker.base == base.inst then count = count + 1 end
            end
            if pet.components.pal_worker.base ~= base.inst and count >= base:WorkerLimit() then return M.Snapshot(base, "基地编制已满，请升级基地或调整人员。") end
            local id, role = pet.components.pal_career.profile.id, workplace.role
            local list = role == "home" and workplace.residents or (operation == "reserve" and workplace.reserve or workplace.primary)
            if not workplace:Contains(list, id) and #list >= workplace.capacity then return M.Snapshot(base, "所选岗位或住所已满。") end
            if role ~= "home" and pet.components.pal_worker:Level(role) <= 0 then return M.Snapshot(base, "伙伴不具备该岗位适应性。") end
            local stationed, placement_reason = pet.components.pal_worker:SetFollowOnly(false, base.inst)
            if not stationed then
                return M.Snapshot(base, require("palcraft/strings").Messages[placement_reason] or "无法加入当前基地。")
            end
            local ok, reason = workplace:Assign(pet, operation == "reserve")
            if ok then
                message = workplace.role == "home" and "住所已分配。" or "岗位已安排，休息或换班时由替补补位。"
                if workplace.configurable then
                    message = career:Name() .. "已安排到「" .. require("palcraft/routes").Name(workplace) .. "」 · " .. catalog.RoleNames[role]
                end
            else message = reason end
        end
    elseif operation == "unassign" and career ~= nil then
        local old = registry.Station(career.profile.station)
        if old ~= nil and not localStation(base, old) then return M.Snapshot(base, "该岗位不属于当前基地。") end
        if old ~= nil then old.components.pal_workplace:Unassign(career.profile.id) end
        career:SetDuty(nil, "auto")
        message = "伙伴已恢复自由分工。"
    elseif operation == "home_unassign" and career ~= nil then
        local old = registry.Station(career.profile.home)
        if old ~= nil and not localStation(base, old) then return M.Snapshot(base, "该住所不属于当前基地。") end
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
    elseif operation == "recover" and career ~= nil then
        local _, reason = pet.components.pal_worker:RequestRest()
        message = reason or "已安排休养，恢复后返回岗位。"
    elseif operation == "priority" and workplace ~= nil then
        workplace.priority = workplace.priority % 3 + 1
        message = "岗位优先级已调整。"
    elseif operation == "priority_set" and workplace ~= nil then
        if palid == "1" or palid == "2" or palid == "3" then
            workplace.priority = tonumber(palid)
            message = "岗位优先级已调整。"
        end
    elseif operation == "capacity" and workplace ~= nil then
        local fixed = workplace.role == "cool" or workplace.role == "kindle" or workplace.role == "home"
        local maximum = fixed and 1 or 2
        if maximum == 1 then message = "这个岗位只支持一个编制。"
        elseif workplace.capacity == 2 and (#workplace.primary > 1 or #workplace.reserve > 1) then message = "先清理多余编制，再缩减岗位。"
        else workplace.capacity = workplace.capacity == 1 and 2 or 1 message = "岗位编制已调整。" end
    elseif operation == "role_set" and workplace ~= nil then
        if not workplace.configurable then return M.Snapshot(base, "设施工种固定，请选择岗位牌。") end
        if station:GetDistanceSqToInst(base.inst) > base.radius ^ 2 and not require("palcraft/routes").IsFieldRole(palid) then
            return M.Snapshot(base, "野外岗位不支持这个工种，请在基地安排。")
        end
        for _, role in ipairs(catalog.Roles) do
            if palid == role and role ~= workplace.role then
                workplace:Clear()
                workplace.role, workplace.forest_mode, workplace.route_scan = role, "work", nil
                if role == "cool" or role == "kindle" then workplace.capacity = 1 end
                message = "岗位牌改为" .. catalog.RoleNames[role] .. "，原员工恢复自动派工。"
                break
            end
        end
    elseif operation == "role" and workplace ~= nil then
        if not workplace.configurable then message = "设施工种固定，请使用岗位牌安排其他工种。"
        else
            local index = 1
            for i, role in ipairs(catalog.Roles) do if role == workplace.role then index = i break end end
            local remote = station:GetDistanceSqToInst(base.inst) > base.radius ^ 2
            repeat index = index % #catalog.Roles + 1
            until not remote or require("palcraft/routes").IsFieldRole(catalog.Roles[index])
            workplace:Clear()
            workplace.role, workplace.forest_mode, workplace.route_scan = catalog.Roles[index], "work", nil
            message = "岗位牌已换工种，原员工恢复自由分工。"
        end
    elseif operation == "upgrade" and workplace ~= nil then
        if workplace.role ~= "home" then message = "请选择住所进行改善。"
        elseif workplace.quality >= 2 then message = "住所已经改善过。"
        elseif require("palcraft/economy").SpendExplicit(player.userid, homeCost, player) then
            workplace.quality = 2
            message = "住所已改善：提高舒适度、休息恢复并减轻雨天不满。"
        else message = "改善住所需要两块木板和四份草。" end
    elseif operation == "clear" and workplace ~= nil then
        workplace:Clear()
        message = "岗位编制或住所入住名单已清空。"
    end
    return M.Snapshot(base, message)
end
function M.Handle(player, baseid, operation, palid, stationid)
    local result = handle(player, baseid, operation, palid or "", stationid or "")
    if result.closed then return result end
    local base = registry.Base(result.id)
    if not base then return { closed = true, message = "监工台已拆除。" } end
    return quote(withFollowerCount(result, player.userid), base.components.pal_base_terminal, player)
end
return M
