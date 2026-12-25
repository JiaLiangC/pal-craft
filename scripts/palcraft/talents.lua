-- One immutable species identity, independent of equipped moves, traits and form.
local M = { All = {} }

local function add(species, id, name, primary, secondary, description, pool, branches)
    local choices, signatures = {}, {}
    for _, skill in ipairs(pool) do choices[skill] = true end
    for _, skill in pairs(branches) do
        -- Shared mentor lessons can also be natural unlocks.
        if skill ~= "replant" and skill ~= "instinct_strike" then signatures[skill] = true end
    end
    M.All[species] = {
        id = id, name = name, description = description, primary = primary, secondary = secondary,
        pool = pool, defaults = { pool[1], pool[2], pool[3] }, branches = branches,
        choices = choices, signatures = signatures,
    }
end

-- The first three recommendations are also the natural path of the first form.
-- Other forms replace only the third unlock. A recommendation is not a free book.
add("pigman", "forest_planner", "人工林管家", "伐木", "近战护卫、轻运",
    "优先砍有树种可补的成熟树，按林场规划补栽。",
    { "work_chant", "timber_combo", "replant", "tidy_pickup", "bulk_haul", "rush_delivery", "instinct_strike", "horn_intercept" },
    { forest_foreman = "replant", moon_pig = "horn_intercept" })
add("rabbit", "berry_trail", "灌丛寻香", "采集", "逃生侦察、轻运",
    "采集时循香寻找已成熟的浆果丛。",
    { "sample_sort", "agile_escape", "fresh_saddle", "rush_delivery", "tidy_pickup", "instinct_strike" },
    { bush_scout = "fresh_saddle" })
add("grassgekko", "nursery", "育苗本能", "育苗播种", "草料与浇水",
    "优先补齐已开垦的空田，种子不足时保留底线。",
    { "honey_tend", "farm_care", "replant", "tidy_pickup", "instinct_strike", "agile_escape" },
    { seedling_keeper = "replant" })
add("otter", "pond_hunter", "水边猎手", "捕鱼", "水域探索、收割",
    "鱼库存不足时先找有鱼的池塘，用真实钓竿逐尾垂钓。",
    { "sample_sort", "instinct_strike", "replant", "fresh_saddle", "tidy_pickup", "agile_escape", "ice_shatter" },
    { paddy_reaper = "replant", pond_fisher = "fresh_saddle" })
add("hound", "scent_tracking", "循迹追猎", "狩猎", "追踪",
    "随行时嗅出附近的可疑土堆和猎物足迹。",
    { "pack_pounce", "agile_escape", "shadow_fang", "flame_combo", "cold_breath", "instinct_strike", "firestorm", "ice_shatter" },
    { pack_leader = "shadow_fang", flame_wolf = "flame_combo", shadow_hound = "shadow_fang", lunar_wolf = "cold_breath" })
add("firehound", "camp_chef", "炉边鼻尖", "烹饪", "火焰战斗",
    "先接手已有菜肴的锅，收菜后按库存缺口开锅。",
    { "hearth_cook", "instinct_strike", "frugal_recipe", "flame_combo", "firestorm", "pack_pounce", "tidy_pickup", "agile_escape" },
    { hearth_chef = "frugal_recipe", ash_hound = "flame_combo" })
add("icehound", "fire_patrol", "嗅烟巡查", "消防", "冰冻牵制",
    "优先扑灭冒烟自燃点，发现余火时继续巡查。",
    { "frost_firefight", "instinct_strike", "fresh_saddle", "cold_breath", "ice_shatter", "tidy_pickup", "agile_escape" },
    { frost_inspector = "fresh_saddle", frost_fang = "cold_breath" })
add("penguin", "cold_chain", "冰窖巡守", "冷藏保鲜", "冰面探索",
    "看护冰箱时优先选择食物最接近腐坏的一箱。",
    { "frost_firefight", "agile_escape", "fresh_saddle", "tidy_pickup", "instinct_strike", "ice_shatter" },
    { icehouse_keeper = "fresh_saddle" })
add("rocky", "hard_rock", "硬岩食客", "硬岩开采", "缩壳防御",
    "优先开采硬岩与已开放的再生矿脉。",
    { "rock_smash", "instinct_strike", "ore_scent", "rock_shell", "horn_intercept", "thorn_aura", "combo_slam", "tidy_pickup" },
    { rock_miner = "ore_scent", rock_guard = "rock_shell", enlightened_lobster = "horn_intercept" })
add("rook", "straight_path", "直线开路", "工程清障", "冲撞破阵",
    "沿当前朝向优先清理允许砍伐的成熟树，避开保护区。",
    { "timber_combo", "instinct_strike", "work_chant", "rock_shell", "horn_intercept", "combo_slam", "replant", "thorn_aura" },
    { heavy_pathfinder = "work_chant", iron_rook = "rock_shell", shadow_rook = "horn_intercept" })
add("spider_warrior", "tripwire", "守路蛛丝", "陷阱控制", "织网预警",
    "能感知闯入近身范围的敌人并以蛛丝拖慢追兵。",
    { "web_ambush", "agile_escape", "instinct_strike", "shadow_fang", "shadow_curtain", "abyss_devour" },
    { web_sentry = "instinct_strike", void_spider = "shadow_fang" })
add("tallbird", "high_watch", "高处警戒", "营地警戒", "护巢、收割",
    "比普通伙伴更早发现逼近的敌人并向主人预警。",
    { "instinct_strike", "agile_escape", "horn_intercept", "sample_sort", "combo_slam", "fresh_saddle", "replant", "tidy_pickup" },
    { watchtower_guard = "horn_intercept", field_patroller = "sample_sort" })
add("leif", "forest_tender", "幼苗守护", "森林培育", "护林",
    "巡看农田时优先照料幼苗，兼顾附近需要照料的作物。",
    { "farm_care", "honey_tend", "replant", "instinct_strike", "thorn_aura", "rock_shell", "tidy_pickup" },
    { ancient_warden = "replant" })
add("lavae", "kiln_keeper", "炉温看守", "冶炼", "火焰战斗",
    "优先照看有料可炼的熔炉，先完成已经开炉的批次。",
    { "hearth_cook", "agile_escape", "frugal_recipe", "flame_combo", "firestorm", "tidy_pickup", "instinct_strike" },
    { furnace_master = "frugal_recipe", blazing_dragonfly = "flame_combo" })
add("frostfirehound", "dual_climate", "双温调节", "温控", "探险陪伴",
    "根据温度在供暖和制冷间切换，不能同时生效。",
    { "hearth_cook", "frost_firefight", "frugal_recipe", "cold_breath", "flame_combo", "tidy_pickup", "agile_escape", "instinct_strike" },
    { dual_temperature_keeper = "frugal_recipe" })
add("bunnyman", "moon_harvest", "月下接班", "夜间收割", "夜间护卫",
    "夜里先抢收成熟作物，再整理需要照料的田块。",
    { "sample_sort", "farm_care", "replant", "honey_tend", "fresh_saddle", "tidy_pickup", "instinct_strike", "agile_escape" },
    { moon_gardener = "replant" })
add("beefalo", "caravan", "商队驮架", "大宗运输", "冲锋防御",
    "搬运时优先整摞大宗货物，授权商路可合并多箱装货。",
    { "bulk_haul", "rush_delivery", "fresh_saddle", "horn_intercept", "rock_shell", "combo_slam", "thorn_aura", "tidy_pickup" },
    { caravan_leader = "fresh_saddle", iron_horn_guard = "horn_intercept" })
add("mole", "ore_tracker", "地下嗅探", "矿物勘探", "地下寻物、轻采矿",
    "随行时嗅出附近矿脉，作业时只开采浅层矿石。",
    { "rock_smash", "agile_escape", "ore_scent", "tidy_pickup", "instinct_strike" },
    { vein_seeker = "ore_scent" })
add("crow", "air_mail", "空中急送", "空中急送", "侦察、采集",
    "在散落物中先找药品和口粮，优先递送急件。",
    { "rush_delivery", "sample_sort", "fresh_saddle", "tidy_pickup", "agile_escape", "instinct_strike" },
    { camp_courier = "fresh_saddle" })
add("butterfly", "flower_messenger", "繁花使者", "花艺造景", "农田照料、自然避险",
    "无需装备花艺技能也能按花谱种一株花，遇险撤离而不攻击。",
    { "flower_sow", "flower_maintain", "flower_design", "pollen_mist", "fragrant_company", "farm_care" },
    { flower_rambler = "flower_design" })
add("bee", "hive_rounds", "蜂房轮巡", "蜂场管理", "治疗支援",
    "轮流访问可采的蜂箱，只取真实产蜜。",
    { "honey_tend", "agile_escape", "tidy_pickup", "honey_aid", "life_bloom", "instinct_strike" },
    { apiary_steward = "tidy_pickup", holy_honey_healer = "honey_aid" })
add("lightninggoat", "storm_runner", "引雷驮手", "雷电控制", "雷雨运输",
    "运输途中不因雷声停工，雨中优先运送急件。",
    { "thunder_interrupt", "rush_delivery", "horn_intercept", "bulk_haul", "thunder_descent", "fresh_saddle", "agile_escape", "instinct_strike" },
    { thunder_king = "horn_intercept", mountain_carrier = "bulk_haul" })
add("catcoon", "sample_seeker", "寻样归箱", "仓储理货", "寻宝",
    "先收与授权仓样品相符的散落物。",
    { "sample_sort", "tidy_pickup", "fresh_saddle", "rush_delivery", "instinct_strike", "agile_escape", "pack_pounce" },
    { warehouse_steward = "fresh_saddle" })
add("moonmoth", "moon_glow", "月光净护", "夜间支援", "月光园艺",
    "随身柔光照明，帮助净化暗影毒雾与酸雨。",
    { "lunar_shelter", "honey_tend", "honey_aid", "life_bloom", "agile_escape", "instinct_strike", "farm_care" },
    { moonlight_moth = "honey_aid" })
add("saladmander", "heat_shift", "迎热变色", "高温战斗", "温室采果",
    "常温以草态采果，靠近热源切换火态。",
    { "flame_combo", "sample_sort", "fresh_saddle", "firestorm", "agile_escape", "instinct_strike", "tidy_pickup" },
    { radiant_salamander = "fresh_saddle" })
add("shadow_monkey", "rift_recovery", "遗迹回收", "干扰", "遗迹寻宝、回收",
    "优先回收可拾取的裂隙战利品，不碰玩家保留的物资。",
    { "sample_sort", "rush_delivery", "shadow_fang", "instinct_strike", "fresh_saddle", "tidy_pickup", "agile_escape", "pack_pounce" },
    { void_monkey = "shadow_fang" })
add("cave_bat", "echolocation", "回声定位", "地下侦察", "战斗牵制",
    "回声探查矿脉与裂隙，在黑暗中命中敌人可汲取生命。",
    { "echo_strike", "agile_escape", "shadow_fang", "instinct_strike", "tidy_pickup", "abyss_devour" },
    { void_bat_king = "shadow_fang" })

function M.Get(species) return M.All[species] end

function M.DefaultSkillFor(species, stage, branch)
    local t = M.Get(species)
    if not t then return end
    if stage == "evolved" or stage == "ascended" then return t.branches[branch] or t.defaults[3] end
    return t.defaults[stage == "morphed" and 2 or 1]
end

function M.Compatible(species, skill, branch)
    local t = M.Get(species)
    if not t then return false end
    if t.signatures[skill] then
        return t.branches[branch] == skill or branch == "evolved" and t.defaults[3] == skill
    end
    if species ~= "butterfly" and (skill == "instinct_strike" or skill == "agile_escape") then return true end
    if species == "hound" and skill == "firestorm" then return branch == "flame_wolf" end
    if species == "hound" and skill == "ice_shatter" then return branch == "lunar_wolf" end
    return t.choices[skill] == true
end

local urgent = { pc_pal_ration = true, healingsalve = true, bandage = true, moonglass_charged = true }
local rift = { moonglass_charged = true, purebrilliance = true, horrorfuel = true, voidcloth = true,
    dreadstone = true, lunarplant_husk = true }
function M.Urgent(item) return item and urgent[item.prefab] == true end

local function seedReady(base, pet, tree, cache)
    local field, logistics = require("palcraft/field_skills"), require("palcraft/logistics")
    local name = field.SeedFor(tree)
    if not name then return false end
    if cache[name] == nil then
        cache[name] = field.CarriedSeed(pet, name) ~= nil
        if not cache[name] then
            for _, box in ipairs(logistics.Warehouses(base)) do
                if logistics.Available(base, box, name) > 0 then cache[name] = true break end
            end
        end
    end
    return cache[name]
end

-- Only score candidates which passed the normal ownership, reservation, zone
-- and resource checks. Values are distance preferences, not output multipliers.
function M.Preference(pet, kind, target, base, cache)
    local id, c, prefab = pet.pal_species.id, target.components, target.prefab
    if kind == "haul" then
        if id == "beefalo" then return math.min(40, require("palcraft/logistics").Quantity(target)) end
        if id == "crow" and M.Urgent(target) then return 64 end
        if id == "lightninggoat" and M.Urgent(target) and TheWorld.state.israining then return 48 end
        if id == "shadow_monkey" and rift[prefab] then return 64 end
        if id == "catcoon" and base.storage_samples then
            for _, samples in pairs(base.storage_samples) do if samples[prefab] then return 32 end end
        end
    elseif id == "pigman" and kind == "chop" and base.replant then
        return seedReady(base, pet, target, cache or {}) and 64 or -64
    elseif id == "rabbit" and kind == "gather" and prefab:match("^berrybush") then return 40
    elseif id == "grassgekko" and kind == "plant" then return 40
    elseif id == "otter" then
        local g = pet.components.pal_genetics
        local reaper = g and g.growth and g.growth.form == "paddy_reaper"
        if kind == (reaper and "harvest" or "fish") then return 40 end
    elseif id == "firehound" and kind == "kindle" and c.stewer then
        if c.stewer.IsDone and c.stewer:IsDone() then return 64 end
        return c.stewer:IsCooking() and 40 or 12
    elseif id == "icehound" and kind == "extinguish" and target:HasTag("structure") then return 40
    elseif id == "penguin" and kind == "cool" and c.container then
        local freshness = 1
        for _, food in pairs(c.container.slots or {}) do
            local perish = food.components.perishable
            if perish and perish.GetPercent then freshness = math.min(freshness, perish:GetPercent()) end
        end
        return 64 * (1 - freshness)
    elseif id == "rocky" and kind == "mine" and require("palcraft/ecology").HardRock(target) then return 40
    elseif id == "rook" and kind == "chop" and pet.Transform.GetRotation then
        local p, t = pet:GetPosition(), target:GetPosition()
        local dx, dz, angle = t.x - p.x, t.z - p.z, math.rad(pet.Transform:GetRotation())
        return 24 * (dx * math.cos(angle) - dz * math.sin(angle)) / math.max(1, math.sqrt(dx * dx + dz * dz))
    elseif id == "leif" and (kind == "tend" or kind == "water") then
        return c.growable and (c.growable.stage or 1) <= 2 and 40 or 0
    elseif id == "lavae" and kind == "smelt" and c.pal_furnace then
        if not c.pal_furnace:CanSmelt() then return -64 end
        return c.pal_furnace.progress > 0 and 64 or 32
    elseif id == "bunnyman" and kind == "harvest" and TheWorld.state.isnight then return 40
    elseif id == "bee" and kind == "apiary" and pet._pal_last_hive == target.GUID then return -64
    end
    return 0
end

function M.CanAssist(base, pet, target)
    local access, logistics = require("palcraft/access"), require("palcraft/logistics")
    if not base or not access.CanUse(base, access.Owner(pet)) or not target:IsValid() or target:IsInLimbo()
        or not base:CanReserve(target) or (target._pal_work_cooldown or 0) > GetTime() then return false end
    local owner = access.Owner(target)
    if owner and (not access.CanUse(base, owner) or access.BaseFor(target, owner) ~= base.inst) then return false end
    local zone, plan = logistics.Zone(base, pet), pet.components.pal_worker.plan
    if zone then return zone:Allows(pet) and zone:Includes(target) end
    return not (plan and plan.area and plan.area ~= "") and base.inst:GetDistanceSqToInst(target) <= base.radius ^ 2
end

local function replantCrop(pet, base, p)
    if not base.replant or not require("palcraft/pal_skills").IsEquipped(pet, "replant") then return end
    local farm = require("palcraft/pal_alife_policies")
    for _, hole in ipairs(TheSim:FindEntities(p.x, p.y, p.z, .6, nil, { "INLIMBO", "NOCLICK" })) do
        if hole.prefab == "farm_soil" and M.CanAssist(base, pet, hole) and farm.FarmTarget(hole, "plant") then
            return require("palcraft/field_skills").PlantSeed(base, pet, hole)
        end
    end
end

-- Secondary actions are local and bounded. They never claim another worker's
-- target, award extra XP or generate an additional drop.
function M.AfterWork(pet, kind, target, base, origin)
    if not base or pet._pal_defense or TheWorld.ismastersim == false then return end
    if kind == "apiary" and pet.pal_species.id == "bee" then pet._pal_last_hive = target.GUID return end
    if kind == "harvest" and origin then replantCrop(pet, base, origin) end
    local fire = kind == "extinguish" and pet.pal_species.id == "icehound"
    if not fire and kind ~= "plant" and kind ~= "water" and kind ~= "harvest" and kind ~= "tend" then return end
    if not require("palcraft/pal_skills").IsEquipped(pet, fire and "frost_firefight" or "farm_care") then return end
    local farm = require("palcraft/pal_alife_policies")
    local x, y, z = pet.Transform:GetWorldPosition()
    local tag = fire and "smolder" or "tendable_farmplant"
    for _, other in ipairs(TheSim:FindEntities(x, y, z, 4, { tag }, { "INLIMBO", "player", "pal_companion" })) do
        if other ~= target and M.CanAssist(base, pet, other) then
            local burnable = other.components.burnable
            if fire and burnable and not other:HasTag("fire") and not (burnable.IsBurning and burnable:IsBurning()) then
                burnable:Extinguish()
                if other.components.propagator then other.components.propagator:StopSpreading() end
                return
            elseif not fire and farm.FarmTarget(other, "tend") then
                other.components.farmplanttendable:TendTo(pet)
                other._pal_work_cooldown = GetTime() + 30
                return
            end
        end
    end
end

local function danger(pet, owner, radius)
    local x, y, z = pet.Transform:GetWorldPosition()
    local closest, distance
    for _, enemy in ipairs(TheSim:FindEntities(x, y, z, radius, { "_combat" },
        { "INLIMBO", "player", "pal_companion", "playerghost", "notarget" })) do
        local c = enemy.components
        local victim = c.combat and c.combat.target
        local leader = c.follower and c.follower.leader
        if c.health and not c.health:IsDead() and not (leader and (leader:HasTag("player") or leader:HasTag("pal_companion")))
            and (victim == pet or owner and victim == owner or enemy:HasTag("hostile")) then
            local d = pet:GetDistanceSqToInst(enemy)
            if not distance or d < distance then closest, distance = enemy, d end
        end
    end
    return closest
end

function M.Threatened(pet)
    if pet.pal_species.id ~= "butterfly" or pet.components.pal_worker.virtual or pet.components.health:IsDead() then return false end
    if (pet._pal_flight_scan or 0) <= GetTime() then
        pet._pal_flight_scan = GetTime() + .5
        pet._pal_flight_threat = danger(pet, pet.components.pal_companion:GetOwnerPlayer(), 8)
    end
    local enemy = pet._pal_flight_threat
    return enemy ~= nil and enemy:IsValid() and not enemy.components.health:IsDead(), enemy
end

function M.PollenMist(pet)
    local skills = require("palcraft/pal_skills")
    if not skills.CanUseSkill(pet, "pollen_mist") or not skills.CommitCooldown(pet, "pollen_mist") then return false end
    local move = pet.components.locomotor
    move:SetExternalSpeedMultiplier(pet, "pal_pollen_mist", 1.25)
    require("palcraft/pal_combat").Buff(pet, "pollen_mist", { reduction = .3 }, 3)
    pet:DoTaskInTime(3, function()
        if pet.components.locomotor then pet.components.locomotor:RemoveExternalSpeedMultiplier(pet, "pal_pollen_mist") end
    end)
    return true
end

function M.Flee(pet)
    local threat, enemy = M.Threatened(pet)
    if not threat or pet._pal_defense then return false end
    local move, worker = pet.components.locomotor, pet.components.pal_worker
    if worker.in_routine then worker:ExitRoutine() end
    worker.working = false
    if pet.sg and pet.sg.currentstate.name == "work" then pet.sg:GoToState("idle") end
    if pet.components.combat.target then pet.components.combat:SetTarget(nil) end
    M.PollenMist(pet)
    local p, t = pet:GetPosition(), enemy:GetPosition()
    local dx, dz = p.x - t.x, p.z - t.z
    local length = math.sqrt(dx * dx + dz * dz)
    if length < .01 then dx, dz, length = 1, 0, 1 end
    dx, dz = dx / length, dz / length
    for _, angle in ipairs({ 0, math.pi / 4, -math.pi / 4, math.pi / 2, -math.pi / 2 }) do
        local x = p.x + (dx * math.cos(angle) - dz * math.sin(angle)) * 6
        local z = p.z + (dz * math.cos(angle) + dx * math.sin(angle)) * 6
        if require("palcraft/rules").SafeGround(x, p.y, z) then
            move:GoToPoint(Vector3(x, p.y, z), nil, true)
            return true
        end
    end
    move:Stop()
    return true
end

function M.FragrantCompany(pet, owner)
    local skills = require("palcraft/pal_skills")
    if not owner or not owner.components.sanity or (owner._pal_fragrant_until or 0) > GetTime()
        or pet:GetDistanceSqToInst(owner) > 4 ^ 2 or not skills.CanUseSkill(pet, "fragrant_company")
        or M.Threatened(pet) then return false end
    local x, y, z = pet.Transform:GetWorldPosition()
    for _, flower in ipairs(TheSim:FindEntities(x, y, z, 4, { "flower" }, { "INLIMBO", "burnt", "withered", "evil" })) do
        if owner:GetDistanceSqToInst(flower) <= 4 ^ 2 and skills.CommitCooldown(pet, "fragrant_company") then
            owner._pal_fragrant_until = GetTime() + skills.Skills.fragrant_company.cooldown
            owner.components.sanity:DoDelta(1)
            return true
        end
    end
    return false
end

local tracks = { dirtpile = true, animal_track = true, koalefant_summer = true, koalefant_winter = true }
local portals = { shadowrift_portal = true, lunarrift_portal = true }
local function scout(pet, owner, id)
    if id == "tallbird" then return danger(pet, owner, 20), "高脚鸟发现敌情" end
    local x, y, z = pet.Transform:GetWorldPosition()
    local nearest, distance, message
    local required = id == "mole" and { "MINE_workable" } or nil
    for _, target in ipairs(TheSim:FindEntities(x, y, z, 24, required, { "INLIMBO", "wall", "NOCLICK" })) do
        local what
        if id == "hound" then
            if tracks[target.prefab] then what = "猎犬嗅到了猎物踪迹" end
        elseif id == "cave_bat" and (portals[target.prefab] or target:HasTag("rift_portal")) then
            what = "蝙蝠探到了裂隙"
        elseif target:HasTag("MINE_workable") and target.components.workable and target.components.workable:CanBeWorked()
            and (not target:HasTag("structure") or target.prefab == "pc_pal_vein") then
            what = id == "mole" and "鼹鼠嗅到了矿脉" or "蝙蝠探到了矿脉"
        end
        if what then
            local d = owner:GetDistanceSqToInst(target)
            if not distance or d < distance then nearest, distance, message = target, d, what end
        end
    end
    return nearest, message
end

function M.Adventure(pet, owner)
    local id = pet.pal_species.id
    if id == "butterfly" then return M.FragrantCompany(pet, owner) end
    if id == "spider_warrior" then
        local enemy = pet.components.combat.target
        if not enemy or not enemy:IsValid() or not enemy.components.locomotor or enemy:HasTag("epic") or enemy:HasTag("boss")
            or (enemy._pal_tripwire_until or 0) > GetTime() or (enemy._pal_slow_until or 0) > GetTime()
            or pet:GetDistanceSqToInst(enemy) > 4 ^ 2 or not require("palcraft/rules").CanFight(pet, enemy) then return false end
        enemy._pal_tripwire_until = GetTime() + 12
        require("palcraft/pal_combat").SkillEffects(pet, enemy, { id = "tripwire", slow = .8, duration = 2 })
        return true
    end
    if id ~= "hound" and id ~= "tallbird" and id ~= "mole" and id ~= "cave_bat" then return false end
    if not owner or not owner.components.talker then return false end
    local key = id == "tallbird" and "_pal_alert_until" or "_pal_scout_until"
    if (owner[key] or 0) > GetTime() then return false end
    local society = TheWorld.components.pal_society
    local settings = society and society.notifications and society.notifications[owner.userid]
    if settings and settings.muted and settings.muted[pet.components.pal_genetics.id] then return false end
    local target, message = scout(pet, owner, id)
    if not target then return false end
    owner[key] = GetTime() + 30
    local tiles = math.max(1, math.ceil(math.sqrt(owner:GetDistanceSqToInst(target)) / 4))
    owner.components.talker:Say(message .. "，就在 " .. tiles .. " 格内")
    return true
end

return M
