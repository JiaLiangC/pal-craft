local farmTarget = require("palcraft/pal_alife_policies").FarmTarget
local talents = require("palcraft/talents")
local utility = require("palcraft/utility_ai")
local ecology = require("palcraft/ecology")
local tuning = require("palcraft/tuning")
local registry = require("palcraft/registry")
local logistics = require("palcraft/logistics")
local access = require("palcraft/access")
local forestry = require("palcraft/forestry")
local offscreen = require("palcraft/pal_offscreen")
local defense = require("palcraft/defense")
local supply = require("palcraft/battle_supply")
local camp = require("palcraft/camp_state")
local jobs = require("palcraft/camp_jobs")
local production = require("palcraft/production_plan")
local orders = require("palcraft/production_ledger")
local preferences = require("palcraft/work_preferences")
local resources = require("palcraft/camp_resources")
local leases = require("palcraft/work_leases")
local limits = { { workers = 4, followers = 1 }, { workers = 8, followers = 1 }, { workers = 12, followers = 2 },
    { workers = 16, followers = 3 }, { workers = 20, followers = 3 } }

local PalBaseTerminal = Class(function(self, inst)
    self.inst, self.id = inst, require("palcraft/career_data").ID("base")
    self.level, self.members, self.radius = 1, {}, tuning.BASE_RADIUS or 40
    self.workers, self.reservations, self.candidates = {}, {}, {}
    self.activities, self.district_seen, self.route_history = {}, {}, {}
    self.ledger, self.squads, self.production_targets, self.production_active = {}, {}, {}, {}
    orders.Load(self)
    self.wood_target, self.replant, self.nextscan = 80, true, 0
    registry.AddBase(inst)
    inst:ListenForEvent("onbuilt", function(_, event)
        self.owner = event and event.builder and event.builder.userid
        self:Sync()
    end)
    offscreen.Init(self)
    self.task = inst:DoPeriodicTask(2, function()
        local t = GetTime()
        offscreen.Tick(self, math.max(0, t-self.alife_clock))
        self.alife_clock = t
        self:Dispatch(jobs.BATCH)
    end, 1 + (inst.GUID % 30) / 30)
    local sleepfn, wakefn = inst.OnEntitySleep, inst.OnEntityWake
    inst.OnEntitySleep = function(entity)
        if sleepfn then sleepfn(entity) end
        self.sleeping = true
        offscreen.Tick(self, 0)
        if self.offscreen then defense.Clear(self, true) end
    end
    inst.OnEntityWake = function(entity)
        if wakefn then wakefn(entity) end
        self.sleeping = false
        offscreen.WakeAndCommit(entity, GetTime())
        offscreen.Tick(self, 0)
        offscreen.SyncWorldEvolution(self)
    end
    inst:ListenForEvent("onremove", function() self:OnRemoveFromEntity() end)
end)
function PalBaseTerminal:Sync()
    if self.inst._pal_level then self.inst._pal_level:set(self.level) end
    camp.Refresh(self.inst)
end
function PalBaseTerminal:LongUpdate(dt)
    if self.offscreen and type(dt) == "number" and dt > 0 then
        self.offscreen.started = self.offscreen.started - dt
        offscreen.TickOffscreen(self.inst, dt)
    elseif type(dt) == "number" and dt > 0 then
        offscreen.Tick(self, dt)
        self.alife_clock = GetTime()
    end
end
function PalBaseTerminal:WorkerLimit() return (tuning.BASE_LEVELS and tuning.BASE_LEVELS[self.level] or limits[self.level]).workers end
function PalBaseTerminal:FollowerLimit() return limits[self.level].followers end
function PalBaseTerminal:IsMember(userid) return type(userid) == "string" and (self.owner == userid or self.members[userid] == true) end
local function releaseWorker(base,pet)
    local w = pet.components.pal_worker
    defense.Release(pet)
    if w:SetStandby(true) then
        w.base,w.pending_release,base.workers[pet] = nil,nil,nil
    else
        w.pending_release = true
    end
end
function PalBaseTerminal:SetMember(userid, enabled)
    if type(userid) ~= "string" or #userid == 0 or #userid > 128 or userid == self.owner then return false end
    if not enabled and self:IsMember(userid) then
        for _, box in ipairs(logistics.Warehouses(self)) do
            if access.Owner(box) == userid then supply.Revoke(box.components.pal_storage_owner) end
        end
    end
    self.members[userid] = enabled == true and true or nil
    if not enabled then
        orders.Revoke(self, userid)
        for pet in pairs(self.workers) do
            if pet:IsValid() and pet.components.pal_companion.owner == userid then
                releaseWorker(self,pet)
            end
        end
    end
    return true
end
function PalBaseTerminal:UpgradeQuote(userid, route)
    userid = self:IsMember(userid) and userid or self.owner
    local world, nextlevel = require("palcraft/pal_world_loop"), self.level + 1
    if nextlevel > 5 then return { level = 5, max = true, materials = {} } end
    if route=="industry" and nextlevel>=3 then
        return require("palcraft/camp_progress").Quote(self)
    end
    local quote = { level = nextlevel, materials = {}, boss_ready = true, technology = "alchemy" }
    if nextlevel == 2 then quote.materials = { boards = 6, cutstone = 4, goldnugget = 4 }
    elseif nextlevel == 3 then
        quote.materials = { gears = 4, redgem = 1, bluegem = 1 }
        quote.boss_ready, quote.boss_hint = false, "击败任意四季巨兽"
        for _, boss in ipairs(world.Bosses) do if boss.tier == 1 and world.HasDefeated(userid, boss.id) then quote.boss_ready = true end end
    elseif nextlevel == 4 then
        quote.technology, quote.boss_ready, quote.boss_hint = "magic_or_ancient", false, "击败龙蝇、蜂王、克劳斯或拾荒疯猪"
        quote.materials, quote.alternatives = { purplegem = 2 }, {}
        for boss, drop in pairs({ dragonfly = "dragon_scales", beequeen = "royal_jelly", klaus = "klaussackkey", scrapbook = "wagpunk_bits" }) do
            if world.HasDefeated(userid, boss) then quote.boss_ready = true quote.alternatives[#quote.alternatives + 1] = { [drop] = 1 } end
        end
    else
        quote.technology, quote.alternatives = "finale", {}
        local shadow, lunar = world.HasDefeated(userid, "stalker_atrium"), world.HasDefeated(userid, "alterguardian_phase3")
        quote.boss_ready, quote.boss_hint = shadow or lunar, "击败远古织影者或天体英雄"
        if shadow then quote.alternatives[#quote.alternatives + 1] = { horrorfuel = 3 } end
        if lunar then quote.alternatives[#quote.alternatives + 1] = { purebrilliance = 3 } end
    end
    return quote
end
function PalBaseTerminal:HasTechnology(player, technology)
    if technology == "finale" or technology=="industry" then return true end
    if not player or not player.components.builder then return false end
    local tech = player.components.builder.accessible_tech_trees or {}
    if technology == "alchemy" then return (tech.SCIENCE or 0) >= 2 end
    return (tech.MAGIC or 0) >= 2 or (tech.ANCIENT or 0) >= 2
end
local function upgrade(self,player,route,level)
    if not logistics.CanManage(self, player) then return false, "NO_PERMISSION" end
    if level and level ~= self.level+1 then return false, "营地等级已变化，请重新确认" end
    if route and route~="boss" and (route~="industry" or self.level<2) then return false,"升级路线无效" end
    if route=="industry" then require("palcraft/pal_district").EvaluateBase(self.inst) end
    local quote = self:UpgradeQuote(player.userid,route)
    if quote.max then return false, "MAX_LEVEL" end
    if not quote.boss_ready then return false, quote.boss_hint end
    if not self:HasTechnology(player, quote.technology) then return false, "MISSING_TECHNOLOGY" end
    local paid = false
    if quote.alternatives then
        for _, alternative in ipairs(quote.alternatives) do
            local cost = logistics.Copy(quote.materials)
            for prefab, count in pairs(alternative) do cost[prefab] = count end
            if logistics.Spend(self, player, cost) then paid = true break end
        end
    else paid = logistics.Spend(self, player, quote.materials) end
    if not paid then return false, "MISSING_MATERIALS" end
    self.industry = nil
    self.level = quote.level self:Sync()
    self.inst:PushEvent("pal_base_upgraded", { level = self.level })
    camp.Pulse(self.inst, "upgrade")
    return true
end
function PalBaseTerminal:Upgrade(player,route,level)
    if self._upgrading then return false, "BUSY" end
    self._upgrading = true
    local ok, result, reason = pcall(upgrade, self, player, route, level)
    self._upgrading = nil
    if not ok then error(result, 0) end
    return result, reason
end
function PalBaseTerminal:ScanTargets(center, radius)
    local x, y, z = center.Transform:GetWorldPosition()
    local all = TheSim:FindEntities(x, y, z, radius, nil, { "INLIMBO", "FX", "DECOR", "player", "pal_companion" })
    local result, distance = {}, {}
    for _, target in ipairs(all) do
        if target.components and (target.components.container or target.components.workable or target.components.pickable
            or target.components.harvestable or target.components.stewer or target.components.farmplanttendable or target.prefab == "farm_soil"
            or target:HasTag("farm_plant") or target:HasTag("fridge") or target.prefab == "icebox"
            or target.components.inventoryitem or target.components.pal_furnace or target.components.fishable or target:HasTag("smolder")) then
            result[#result + 1] = target
            distance[target] = center:GetDistanceSqToInst(target)
        end
    end
    table.sort(result, function(a, b)
        return distance[a] < distance[b] or distance[a] == distance[b] and a.GUID < b.GUID
    end)
    for i = #result, 385, -1 do result[i] = nil end
    return result
end
function PalBaseTerminal:Scan()
    self.candidates = self:ScanTargets(self.inst, self.radius)
    for station in registry.Stations() do
        local site = station:IsValid() and station.components.pal_workplace
        if site and not site.unbound and self:IsMember(site.builder or self.owner)
            and self.inst:GetDistanceSqToInst(station) <= self.radius ^ 2 and not registry.Base(site.base) then site.base = self.id end
    end
    require("palcraft/pal_district").EvaluateBase(self.inst)
    self.nextscan = GetTime() + 12
end
function PalBaseTerminal:IsStorage(inst) return logistics.IsWarehouse(inst) and logistics.Find(self, logistics.ID(inst)) == inst end
local function fishDestination(base, item, destination, pet)
    if pet then
        local _, _, id = base:DeliveryRoute(pet)
        if id and id ~= "" then
            local selected = logistics.Find(base,id)
            if not selected or selected.prefab ~= "fish_box" or destination and destination ~= selected then
                return nil,"指定鱼仓已失效，请重新选择锡鱼宾"
            end
            destination = selected
        end
    end
    return logistics.FishDestination(base,item,destination)
end

function PalBaseTerminal:FishStorage(prefab, destination, pet)
    local probe = SpawnPrefab(prefab)
    if not probe then return nil, logistics.FISH_HINT end
    local box, reason = fishDestination(self, probe, destination, pet)
    probe:Remove()
    return box, reason
end

local queueMessage = "卸货位或入库余量已预约，保留货物排队等候"
function PalBaseTerminal:DeliveryRoute(pet)
    local plan = pet and pet.components.pal_worker and pet.components.pal_worker.plan
    local zone = pet and logistics.Zone(self, pet)
    local relay = zone and zone.source and not zone:Contains(zone.haulers, pet.components.pal_genetics.id)
    local id = plan and plan.destination ~= "" and plan.destination or zone and zone.destination
    return zone, relay, id
end
function PalBaseTerminal:StorageFor(item, pet, board)
    if logistics.IsLiveFish(item) then return fishDestination(self, item, nil, pet) end
    local zone, relay, id = self:DeliveryRoute(pet)
    if relay then return require("palcraft/outpost").DropTarget(self, zone, item) end
    local species = pet and pet.pal_species and pet.pal_species.id
    local waiting
    local function available(box)
        if box and box.prefab == "fish_box" then return logistics.Accepts(self, box, item) end
        local ok, reason = leases.HasRoom(self, box, item, pet)
        if reason == "queue" then waiting = queueMessage end
        return ok
    end
    if id and id ~= "" then
        local box = logistics.Find(self, id)
        if available(box) and (species ~= "catcoon" and species ~= "rabbit" or logistics.SampleAllows(self, box, item)) then return box end
        return nil, waiting or "选定收货箱已满或失效，请去调仓容"
    end
    local samples = species == "catcoon" or pet and require("palcraft/pal_skills").IsEquipped(pet, "sample_sort")
    local fallback
    -- Reuse the ordered list during synchronous bidding, never the permission
    -- or capacity result: another bidder may already have taken a slot.
    local boxes = board and board.boxes or logistics.Warehouses(self)
    if board then board.boxes = boxes end
    for _, box in ipairs(boxes) do
        if available(box) then
            if not samples or logistics.SampleAllows(self, box, item) then return box end
            if species ~= "catcoon" then fallback = fallback or box end
        end
    end
    if fallback then return fallback end
    return nil, waiting or "没有可用收货箱，货物仍在伙伴身上"
end
function PalBaseTerminal:IsSeedStorage(inst) return logistics.AllowsWithdrawal(self, inst) end
local function seedFor(base, box)
    for _, item in pairs(box.components.container.slots) do
        if logistics.CanWithdrawItem(box, item) and item.components.farmplantable
            and logistics.Available(base, box, item.prefab) > 0 then return item end
    end
end
function PalBaseTerminal:SeedSource()
    for _, box in ipairs(logistics.Warehouses(self)) do
        if seedFor(self, box) then return box end
    end
end
function PalBaseTerminal:TakeSeed(box)
    if not self:IsSeedStorage(box) then return nil end
    local seed = seedFor(self, box)
    if not seed then return nil end
    local source = {inst=box, component=box.components.container, base=self, item=seed}
    local escrow = logistics.Extract({source}, {[seed.prefab]=1})
    -- PlantSeed consumes the detached item and records use only on success.
    return escrow and escrow[1].item
end
function PalBaseTerminal:ReleaseTarget(target, pet)
    if self.reservations[target] and self.reservations[target].pet == pet then self.reservations[target] = nil end
end
function PalBaseTerminal:CanReserve(target)
    local claim = self.reservations[target]
    return not claim or not claim.pet:IsValid() or claim.expires <= GetTime()
end
function PalBaseTerminal:Reserve(target, pet)
    if not target or not self:CanReserve(target) then return false end
    self.reservations[target] = { pet = pet, expires = GetTime() + 120 }
    return true
end
local function matchesStation(target, kind)
    local c = target.components
    if kind == "smelt" then return target.prefab == "pc_pal_furnace" and c.pal_furnace
    elseif kind == "kindle" then return (target.prefab == "cookpot" or target.prefab == "portablecookpot") and c.stewer
    elseif kind == "cool" then return target:HasTag("fridge") or target.prefab == "icebox"
    elseif kind == "plant" or kind == "water" or kind == "tend" then return farmTarget(target, kind) end
end

local facilities = { apiary = true, smelt = true, kindle = true, cool = true }
function PalBaseTerminal:CanUseFacility(pet, target, kind)
    local job = pet.components.pal_worker.job
    if job and job.target == target and job.kind == kind and not orders.CurrentJob(self,job) then return false end
    if kind and not preferences.Allowed(pet.components.pal_worker, kind) then return false end
    if kind and not facilities[kind] then return true end
    if not target:IsValid() or target:IsInLimbo() or target:HasTag("burnt")
        or target:HasTag("fire") or target:HasTag("smolder") or not self:IsMember(pet.components.pal_companion.owner)
        or target._pal_cooler and target._pal_cooler ~= pet then return false end
    local owner = access.Owner(target)
    return not owner or self:IsMember(owner) and access.BaseFor(target, owner) == self.inst
end

function PalBaseTerminal:StationTarget(pet, kind, board)
    local w, zone = pet.components.pal_worker, logistics.Zone(self, pet)
    if w:Level(kind) <= 0 or not preferences.Allowed(w, kind) or not self:IsMember(pet.components.pal_companion.owner)
        or zone and not zone:Allows(pet) or w.plan and w.plan.area and w.plan.area ~= "" and not zone then return end
    if GetTime() >= self.nextscan then self:Scan() end
    if kind == "plant" and not self:SeedSource() then
        w:SetStatus("blocked", "授权仓缺少可用种子或已达保留底线", "warehouse")
        return
    end
    local best, bestScore, goal
    if kind == "kindle" then board = board or jobs.Open(self) end
    for target in pairs(resources.Candidates(self, zone, w, kind, true)) do
        if target:IsValid() and not target:IsInLimbo() and not utility.Avoid(w, target) and matchesStation(target,kind)
            and (not zone or zone:Includes(target)) and self.inst:GetDistanceSqToInst(target) <= self.radius^2
            and (self:CanReserve(target) or self.reservations[target].pet == pet)
            and (target._pal_work_cooldown or 0) <= GetTime()
            and self:CanUseFacility(pet, target) then
            local eligible, output = true, nil
            if kind == "kindle" then eligible, output = jobs.Kitchen(board, self, target) end
            if eligible then
                local _, score = utility.WorkScore(w, kind, target, talents.Preference(pet, kind, target, self))
                if utility.Better(target, score, best, bestScore) then best, bestScore, goal = target, score, output end
            end
        end
    end
    return best, goal
end

local productionGoals = { chop = "log", fish = "fish" }
local ores = { rock1 = "rocks", rock2 = "rocks", rock_flintless = "rocks", rock_petrified_tree = "rocks", pc_pal_vein = "rocks",
    rock_ice = "ice", rock_moon = "moonrocknugget", moonglass_rock = "moonglass", moonglass_rock_fused = "moonglass", rock_avocado_fruit = "rocks" }
local function pickupDuty(worker, target)
    if worker:Level("haul") > 0 then return preferences.Allowed(worker, "haul") end
    return worker:Level("gather") > 0 and preferences.Allowed(worker, "gather")
        or worker:Level("chop") > 0 and preferences.Allowed(worker, "chop") and forestry.IsWood(target)
end

function PalBaseTerminal:JobFor(pet, board)
    local worker = pet.components.pal_worker
    local delivery = worker.tribute_delivery
    if delivery and delivery.king and delivery.king:IsValid() then return { kind = "tribute", target = delivery.king, field = true } end
    local cargo = worker:Cargo()
    if cargo then
        local box, reason = self:StorageFor(cargo, pet, board)
        if box then
            if utility.Avoid(worker, box) then
                worker:SetStatus("blocked", "送货路线受阻，保留货物稍后重试", "warehouse")
                return
            end
            return { kind = "deliver", target = box }
        end
        worker:SetStatus("blocked", reason, reason ~= queueMessage and "warehouse" or nil)
        return nil
    end
    local zone = logistics.Zone(self, pet)
    if zone and not zone:Allows(pet) or not zone and worker.plan and (worker.plan.area or "") ~= "" then return end
    if zone and zone.source and zone:Contains(zone.haulers, pet.components.pal_companion:GetRecord().id) then
        if not preferences.Allowed(worker, "haul") then
            worker:SetStatus("resting", "搬运已禁止，等待指令", "work_plan")
            return
        end
        local job, reason = require("palcraft/outpost").Job(self, pet, zone)
        if reason then worker:SetStatus("blocked", reason, reason ~= queueMessage and "warehouse" or nil) end
        return job
    end
    local profile = pet.components.pal_career and pet.components.pal_career.profile
    local role = worker.plan and worker.plan.role or profile and profile.duty_mode == "only" and profile.duty_role or "auto"
    if require("palcraft/pal_alife_policies").Stations[role] then
        local target, goal = self:StationTarget(pet,role,board)
        if target then return { kind=role, target=target, production_goal=goal, production_base=goal and self.id,
            production_token=orders.Token(self,goal) } end
        if not preferences.Allowed(worker, role) then worker:SetStatus("resting", "岗位已禁止，等待指令", "work_plan") end
        return nil
    end
    local choices, cache = {}, {}
    local needs = {}
    local function needed(prefab)
        if needs[prefab] == nil then
            local room = board and jobs.Room(board, self, prefab) or self:ProductRoom(prefab)
            local cap = production.Target(self, prefab)
            needs[prefab] = math.min(1, room / math.max(1, cap or room))
        end
        return needs[prefab] > 0
    end
    local kitchen, hasSeed, needsTreeSeed = board, nil, false
    for target in pairs(resources.Candidates(self, zone, worker, role)) do
        if target:IsValid() and not target:IsInLimbo() and not utility.Avoid(worker, target)
            and self:CanReserve(target) and (target._pal_work_cooldown or 0) <= GetTime()
            and (zone and zone:Includes(target) or not zone and self.inst:GetDistanceSqToInst(target) <= self.radius ^ 2) then
            local c, kind, drop, output = target.components, nil, nil, nil
            if target:HasTag("smolder") and worker:Level("extinguish") > 0 then kind = "extinguish"
            elseif c.inventoryitem and pickupDuty(worker, target) and worker:CanPickup(target) then
                drop = self:StorageFor(target, pet, board)
                if drop then kind = "haul" end
            elseif c.pickable and c.pickable:CanBePicked() then
                if farmTarget(target,"harvest") and worker:Level("harvest") > 0 then kind = "harvest"
                elseif farmTarget(target,"gather") and worker:Level("gather") > 0 then kind = "gather" end
                local product = c.pickable.product or target.plant_def and target.plant_def.product
                if kind and (product == "berries" or product == "seeds") and orders.EnabledGoal(self,product) then
                    if needed(product) then output = product else kind = nil end
                end
            elseif c.fishable and (c.fishable.fishleft or 0) >= 1 and worker:Level("fish") > 0 and needed("fish") then kind = "fish"
            -- Hammerable hives, furnaces and iceboxes are still usable stations.
            elseif c.workable and c.workable:CanBeWorked()
                and (c.workable:GetWorkAction() == ACTIONS.CHOP or c.workable:GetWorkAction() == ACTIONS.MINE) then
                local action = c.workable:GetWorkAction()
                if action == ACTIONS.CHOP and worker:Level("chop") > 0 and worker:CanChop(target) and needed("log") then kind = "chop"
                elseif action == ACTIONS.MINE and worker:Level("mine") > 0 and not target:HasTag("wall")
                    and (not target:HasTag("structure") or target.prefab == "pc_pal_vein") and (zone or target.prefab == "pc_pal_vein") then
                    local ore = ores[target.prefab]
                    if ore == "rocks" or ore and orders.EnabledGoal(self,ore) then
                        if needed(ore) then kind,output = "mine",ore end
                    elseif needed("rocks") then
                        -- General mining is allowed, but ice and moon rock
                        -- cannot promise an incoming stack of ordinary rocks.
                        kind = "mine"
                    end
                end
            elseif c.pal_furnace and worker:Level("smelt") > 0 and c.pal_furnace:CanSmelt() then kind = "smelt"
            elseif c.stewer and worker:Level("kindle") > 0 and preferences.Allowed(worker, "kindle") then
                kitchen = kitchen or jobs.Open(self)
                local eligible
                eligible, output = jobs.Kitchen(kitchen, self, target)
                if eligible then kind = "kindle" end
            elseif target:HasTag("fridge") and worker:Level("cool") > 0 then kind = "cool"
            elseif c.harvestable and target:HasTag("beebox") and c.harvestable:CanBeHarvested() and worker:Level("apiary") > 0 then
                if orders.EnabledGoal(self,"honey") and (c.harvestable.product or "honey") == "honey" then
                    if needed("honey") then kind,output = "apiary","honey" end
                else kind = "apiary" end
            elseif c.farmplanttendable and target:HasTag("tendable_farmplant") and worker:Level("tend") > 0 then kind = "tend"
            elseif target.prefab == "farm_soil" and worker:Level("plant") > 0 and preferences.Allowed(worker,"plant") then
                -- All holes share one eligibility probe. PlantSeed checks the
                -- actual box and item again when the worker reaches the plot.
                if hasSeed == nil then hasSeed = self:SeedSource() ~= nil end
                if hasSeed then kind = "plant" end
            elseif target:HasTag("farm_plant") and worker:Level("water") > 0 then kind = "water" end
            if kind and self:CanUseFacility(pet, target, kind)
                and ecology.AllowsTarget(pet, kind, target) and farmTarget(target, kind)
                and (role == "auto" or role == kind or kind == "extinguish"
                    or role == "chop" and kind == "haul" and forestry.IsWood(target)) then
                if kind == "chop" and not forestry.ReplantSupply(self,pet,target,cache) then
                    needsTreeSeed = true
                else
                    local tier, score = utility.WorkScore(worker, kind, target,
                        talents.Preference(pet, kind, target, self, cache), needs[output or productionGoals[kind]])
                    jobs.Offer(choices, target, kind, tier, score, output or productionGoals[kind], drop)
                end
            end
        end
    end
    if jobs.Rank(self, pet, choices) then
        local fish, reason = {}, nil
        for i = #choices, 1, -1 do
            local bid = choices[i]
            if bid.kind == "fish" then
                local prefab = logistics.CatchPrefab(bid.target)
                if not fish[prefab] then
                    local bin, why = self:FishStorage(prefab,nil,pet)
                    fish[prefab] = { bin = bin, reason = why }
                end
                if not fish[prefab].bin then
                    reason = fish[prefab].reason
                    table.remove(choices, i)
                end
            end
        end
        if not choices[1] then worker:SetStatus("blocked", reason, "warehouse") return nil end
        if board then return choices[1].job, choices end
        return choices[1].job
    end
    if defense.Assigned(worker) and worker:Level("guard") > 0 then
        local origin = worker.guard_anchor and worker.guard_anchor:IsValid() and worker.guard_anchor or zone and zone.inst or self.inst
        local x, y, z = origin.Transform:GetWorldPosition()
        local radius = worker.guard_anchor and 8 or zone and zone.radius_tiles * 4 or self.radius
        for _ = 1, 6 do
            local angle = math.random() * 2 * math.pi
            local point = Vector3(x + math.cos(angle) * radius * 0.65, y, z + math.sin(angle) * radius * 0.65)
            local home = self.inst:GetPosition()
            if (home.x - point.x) ^ 2 + (home.z - point.z) ^ 2 <= self.radius ^ 2
                and require("palcraft/rules").SafeGround(point.x, point.y, point.z) then
                return { kind = "guard", target = origin, point = point }
            end
        end
    end
    if needsTreeSeed then
        worker:SetStatus("blocked", "没有可取的补种树种，请检查种子箱与保留量", "warehouse")
        return
    end
    local disabled = role ~= "auto" and not preferences.Allowed(worker, role) or preferences.AllDisabled(worker)
    worker:SetStatus("resting", disabled and "等待指令" or "库存达标休息或等待成熟资源", "work_plan")
end
function PalBaseTerminal:ProductRoom(prefab, current, board)
    return production.ProductRoom(self, prefab, current, board)
end
function PalBaseTerminal:NeedsProduct(prefab)
    return self:ProductRoom(prefab) > 0
end
function PalBaseTerminal:MarkActivity(kind, anchor, pal)
    if not anchor or not anchor:IsValid() then return end
    self.activities[kind] = { anchor = anchor.GUID, time = GetTime(), day = TheWorld.state.cycles or 0 }
    if pal and pal.components.pal_worker then pal.components.pal_worker:NoteActivity(kind, anchor) end
    require("palcraft/pal_district").EvaluateBase(self.inst)
end
function PalBaseTerminal:RecordRoute(routeid, count)
    local today, history = TheWorld.state.cycles or 0, self.route_history[routeid] or {}
    self.route_history[routeid] = history
    if not history[1] or history[1].day ~= today then
        local previous = history[1]
        if previous and previous.day == today - 1 then previous.complete = previous.observed_from_start == true end
        table.insert(history, 1, { day = today, received = 0, complete = false, observed_from_start = previous and previous.day == today - 1 or (TheWorld.state.time or 1) < 0.001 })
    end
    history[1].received = history[1].received + count
    while #history > 4 do table.remove(history) end
end
function PalBaseTerminal:BuildOffscreenRoutes()
    local result, needs = {}, {}
    local boxes
    local function needed(id)
        if needs[id] == nil then needs[id] = self:NeedsProduct(id) end
        return needs[id]
    end
    for pet in pairs(self.workers) do
        local worker = pet:IsValid() and pet.components.pal_worker
        local plan = worker and worker.plan
        local kind = plan and (plan.role == "auto" and worker.productive_role or plan.role)
        if kind and not preferences.Allowed(worker, kind) then kind = nil end
        local fishing = kind == "fish" and worker:Level("fish") > 0 and worker:HasRod() and needed("fish")
        local rocks = kind == "mine" and needed("rocks")
        local ice = kind == "mine" and orders.EnabledGoal(self,"ice") and needed("ice")
        local harvesting = kind == "chop" and needed("log") or rocks or ice
        if plan and (harvesting or kind == "gather" or kind == "harvest" or kind == "apiary" or fishing)
            and worker.route_open and offscreen.CanProduce(pet, kind) then
            local data = pet.components.pal_companion:GetRecord()
            local zone, _, destination = self:DeliveryRoute(pet)
            local grouped = {}
            for _, node in ipairs(logistics.Targets(self, zone)) do
                if node:IsValid() and not node:IsInLimbo() and (not zone or zone:Includes(node)) then
                    local c, prefab, amount, state = node.components, nil, 0, nil
                    if (kind == "chop" or kind == "mine") and c.workable and c.workable:CanBeWorked() then
                        if kind == "chop" and c.workable:GetWorkAction() == ACTIONS.CHOP and worker:CanChop(node)
                            and (not self.replant or node.prefab == "evergreen" or node.prefab == "evergreen_sparse") then prefab, amount = "log", 3
                        elseif kind == "mine" and c.workable:GetWorkAction() == ACTIONS.MINE and ores[node.prefab]
                            and not node:HasTag("wall") and (not node:HasTag("structure") or node.prefab == "pc_pal_vein")
                            and (zone or node.prefab == "pc_pal_vein") and ecology.AllowsTarget(pet, kind, node) then prefab, amount = ores[node.prefab], 2 end
                        state = c.workable:GetWorkLeft()
                    elseif (kind == "gather" or kind == "harvest") and c.pickable and c.pickable:CanBePicked() and farmTarget(node,kind) then
                        prefab, amount, state = c.pickable.product or node.plant_def and node.plant_def.product, c.pickable.numtoharvest or 1, c.pickable.numtoharvest or 1
                    elseif fishing and c.fishable and (c.fishable.fishleft or 0) >= 1 and c.fishable.HookFish then
                        prefab, amount, state = logistics.CatchPrefab(node), 1, c.fishable.fishleft
                    elseif kind == "apiary" and c.harvestable and node:HasTag("beebox") and c.harvestable:CanBeHarvested() then
                        prefab, amount, state = c.harvestable.product or "honey", c.harvestable.produce, c.harvestable.produce
                    end
                    if kind == "mine" and not rocks and prefab ~= "ice" then prefab = nil end
                    if prefab and orders.EnabledGoal(self,prefab) and not needed(prefab) then prefab = nil end
                    if prefab and amount and amount > 0 then
                        grouped[prefab] = grouped[prefab] or {}
                        grouped[prefab][#grouped[prefab] + 1] = { inst = node, workleft = state, yield = amount }
                    end
                end
            end
            for prefab, resources in pairs(grouped) do
                local route = { id = data.id .. ":" .. prefab, kind = kind, prefab = prefab, workers = { data.id }, destination = destination,
                    open = true, bare_rate = kind == "apiary" and 6 or 24, resources = resources,
                    inputs = kind == "chop" and self.replant and { pinecone = 1 } or {}, tool = fishing and worker.work_tool or nil }
                local goal = fishing and "fish" or prefab
                if orders.EnabledGoal(self,goal) then
                    route.production_goal, route.production_token = goal, orders.Token(self,goal)
                end
                if fishing then
                    local bin, reason = self:FishStorage(prefab,nil,pet)
                    route.destination = bin and logistics.ID(bin)
                    if not bin then worker:SetStatus("blocked", reason, "warehouse") end
                elseif zone and zone.source then
                    route.source, route.sign = zone.source, zone.inst
                    local hauler = require("palcraft/outpost").Hauler(self, zone)
                    local partner = hauler and registry.Pal(hauler)
                    if partner and preferences.Allowed(partner.components.pal_worker, "haul") then route.workers[2] = hauler end
                    route.managed = true
                end
                if not fishing and (not route.destination or route.destination == "") then
                    local probe = SpawnPrefab(prefab)
                    boxes = boxes or logistics.Warehouses(self)
                    for _, candidate in ipairs(boxes) do
                        if probe and logistics.Accepts(self, candidate, probe) then route.destination = logistics.ID(candidate) break end
                    end
                    if probe then probe:Remove() end
                end
                if route.destination and route.destination ~= "" and (not route.managed or route.workers[2]) then
                    result[#result + 1] = route
                end
            end
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end
function PalBaseTerminal:Dispatch(budget)
    leases.Sweep(self)
    if not self.owner or self.offscreen then defense.Clear(self, true) return end
    if self.inst.IsAsleep and self.inst:IsAsleep() then
        if not self.sleeping then
            self.sleeping = true
            offscreen.Tick(self, 0)
        end
    end
    local awake = {}
    for pet in pairs(self.workers) do
        local w = pet:IsValid() and pet.components.pal_worker
        if not w or w.base ~= self.inst then self.workers[pet] = nil
        elseif w.pending_release or not self:IsMember(pet.components.pal_companion.owner) then releaseWorker(self,pet)
        elseif pet.components.health:IsDead() then defense.Release(pet) self.workers[pet] = nil
        elseif not w.virtual and not (pet.IsAsleep and pet:IsAsleep()) then awake[pet] = w end
    end
    for target, claim in pairs(self.reservations) do
        if not target:IsValid() or not claim.pet:IsValid() or claim.expires <= GetTime() then self.reservations[target] = nil end
    end
    if self.sleeping and not next(awake) then defense.Clear(self, true) return end
    if GetTime() >= self.nextscan then self:Scan() end
    logistics.TouchDay(self)
    supply.RetryReturns(self)
    if not self.sleeping then require("palcraft/pal_world_loop").CheckRiftDefense(self.inst, TheWorld.state) end
    defense.Tick(self, awake)
    jobs.Dispatch(self, awake, budget)
    for pet,worker in pairs(awake) do
        if worker and worker.plan then
            local prefix = pet.components.pal_companion:GetRecord().id .. ":"
            for routeid in pairs(self.route_history) do if routeid:sub(1, #prefix) == prefix then self:RecordRoute(routeid, 0) end end
        end
        if worker and not pet._pal_defense and pet.pal_species and pet.pal_species.id == "bee" and not pet.components.health:IsDead() then
            for patient in pairs(self.workers) do
                local pw = patient:IsValid() and patient.components.pal_worker
                local spa = pw and not pw.virtual and pw.rest_target
                if spa and not patient._pal_defense and (patient._pal_aid_until or 0) <= GetTime()
                    and spa:IsValid() and spa.components.pal_rest and spa.components.pal_rest.spa
                    and require("palcraft/field_skills").Treat(pet, patient, spa) then break end
            end
        end
    end
    if self.sleeping then return end
    if self.last_stray_day ~= TheWorld.state.cycles then
        self.last_stray_day = TheWorld.state.cycles
        require("palcraft/pal_world_loop").TrySpawnStray(self.inst, self.last_stray_day)
    end
end
function PalBaseTerminal:OnSave()
    local asleep, refs = offscreen.Save(self.inst)
    local activities = {}
    for kind, entry in pairs(self.activities) do activities[kind] = logistics.Copy(entry) refs[#refs + 1] = entry.anchor end
    return { version = 4, owner = self.owner, id = self.id, level = self.level, members = self.members,
        alife_graph = logistics.Copy(self.alife_graph), alife_agents = logistics.Copy(self.alife_agents),
        alife_state = logistics.Copy(self.alife_state),
        wood_target = self.wood_target, replant = self.replant, ledger = logistics.CleanLedger(self.ledger), activities = activities,
        district_seen = self.district_seen, route_history = self.route_history, squads = self.squads,
        defense = defense.Save(self, refs), battle_returns = logistics.Copy(self.battle_returns),
        production_ledger = logistics.Copy(self.production_ledger),
        offscreen_summary = self.offscreen_summary, offscreen = asleep, production_targets = self.production_targets,
        production_active = self.production_active, storage_samples = self.storage_samples, handoffs = self.handoffs,
        honey_cycles = self.honey_cycles, active_squad = self.active_squad, supply_preset = self.supply_preset,
        supply_days = self.supply_days, industry = logistics.Copy(self.industry) }, refs
end
function PalBaseTerminal:OnLoad(saved)
    if type(saved) ~= "table" or saved.version ~= 4 then return end
    self.owner, self.id, self.level = saved.owner, saved.id or self.id, limits[saved.level] and saved.level or 1
    self.members, self.ledger = type(saved.members) == "table" and saved.members or {}, logistics.CleanLedger(saved.ledger)
    orders.Load(self, saved.production_ledger)
    defense.Load(self, saved.defense)
    supply.LoadReturns(self, saved.battle_returns)
    self.wood_target, self.replant = tonumber(saved.wood_target) or 80, saved.replant ~= false
    self.district_seen, self.route_history = saved.district_seen or {}, saved.route_history or {}
    self.squads, self.production_targets = saved.squads or {}, saved.production_targets or {}
    self.production_active, self.storage_samples, self.handoffs = saved.production_active or {}, saved.storage_samples or {}, saved.handoffs or {}
    self.honey_cycles, self.active_squad, self.supply_preset = saved.honey_cycles or 0, saved.active_squad or {}, saved.supply_preset
    if saved.supply_days==3 or saved.supply_days==5 or saved.supply_days==15 then self.supply_days=saved.supply_days end
    self.industry = type(saved.industry)=="table" and logistics.Copy(saved.industry) or nil
    self._loaded_offscreen = saved.offscreen
    offscreen.Init(self,saved)
    self.offscreen_summary, self._loaded_activities = saved.offscreen_summary, saved.activities
    self:Sync()
end
function PalBaseTerminal:LoadPostPass(ents)
    defense.Rebind(self, ents)
    for kind, entry in pairs(self._loaded_activities or {}) do
        local anchor = ents[entry.anchor]
        if anchor and anchor.entity then entry.anchor = anchor.entity.GUID self.activities[kind] = entry end
    end
    self._loaded_activities = nil
    if self._loaded_offscreen then
        offscreen.Load(self.inst, self._loaded_offscreen, ents)
        self._loaded_offscreen = nil
        self.inst:DoTaskInTime(0, function() if not (self.inst.IsAsleep and self.inst:IsAsleep()) then offscreen.WakeAndCommit(self.inst, GetTime()) end end)
    end
end
function PalBaseTerminal:OnRemoveFromEntity()
    if self.removed then return end
    defense.Clear(self, true)
    supply.RetryReturns(self, true)
    self.removed, self.offscreen = true, nil
    resources.Clear(self)
    offscreen.ReleaseAll(self)
    registry.RemoveBase(self.inst)
    if self.task then self.task:Cancel() self.task = nil end
    for pet in pairs(self.workers) do
        if pet:IsValid() and pet.components.pal_worker.base == self.inst then
            defense.Release(pet)
            pet.components.pal_worker:SetStandby(true)
            pet.components.pal_worker.base = nil
        end
    end
    self.workers, self.reservations = {}, {}
end
return PalBaseTerminal
