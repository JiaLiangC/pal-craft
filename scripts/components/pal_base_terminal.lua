local tuning = require("palcraft/tuning")
local registry = require("palcraft/registry")
local items = require("palcraft/items")
local careers = require("palcraft/career_data")
local access = require("palcraft/access")
local forestry = require("palcraft/forestry")
local routes = require("palcraft/routes")
local logistics = require("palcraft/logistics")

local EXCLUDE = { "INLIMBO", "FX", "DECOR", "NOCLICK", "player", "pal_companion" }
local INTEREST = { "soil", "farm_plant", "pickable", "harvestable", "beebox", "tendable_farmplant", "_inventoryitem", "_container", "CHOP_workable", "MINE_workable", "smolder", "stewer", "pal_station" }
local FINITE_ORES = { rock1 = true, rock2 = true, rock_flintless = true, rock_ice = true, rock_moon = true, rock_petrified_tree = true }
local PalBaseTerminal = Class(function(self, inst)
    self.inst = inst
    self.owner, self.mode = nil, 2
    self.level, self.members = 1, {}
    self.id, self.rations, self.rest_policy = careers.ID("base"), 1, 2
    self.radius = tuning.BASE_RADIUS
    self.wood_target, self.replant = 80, true
    self.candidates, self.reservations, self.workers = {}, {}, {}
    self.nextscan = 0
    inst._pal_mode:set(self.mode)
    registry.AddBase(inst)
    self.task = inst:DoPeriodicTask(tuning.BASE_POLL, function() self:Dispatch() end)
    inst:ListenForEvent("onbuilt", function(_, data)
        self.owner = data ~= nil and data.builder ~= nil and data.builder.userid or nil
    end)
    inst:ListenForEvent("onremove", function() self:OnRemoveFromEntity() end)
end)

function PalBaseTerminal:WorkerLimit() return tuning.BASE_LEVELS[self.level].workers end
function PalBaseTerminal:SupportCapacity() return tuning.BASE_LEVELS[self.level].support end
function PalBaseTerminal:IsMember(userid) return self.owner == userid or self.members[userid] == true end
function PalBaseTerminal:SetMember(userid, enabled)
    if type(userid) ~= "string" or #userid == 0 or #userid > 128 or userid == self.owner then return false end
    if enabled and not self.members[userid] then
        local count = 0
        for _ in pairs(self.members) do count = count + 1 end
        if count >= 8 then return false end
    end
    self.members[userid] = enabled == true and true or nil
    if not enabled then
        for pet in pairs(self.workers) do
            if pet:IsValid() and pet.components.pal_companion.owner == userid then
                local worker = pet.components.pal_worker
                worker:CancelJob("standby")
                worker:ExitRoutine()
                worker.base, worker.followonly, worker.standby = nil, false, true
                pet._pal_followonly:set(false)
                pet.components.locomotor:Stop()
                local career = pet.components.pal_career
                for station in registry.Stations() do
                    local workplace = station.components.pal_workplace
                    if station:IsValid() and workplace.base == self.id then
                        workplace:Unassign(career.profile.id)
                        if career.profile.station == workplace.id then career.profile.station = nil end
                        if career.profile.home == workplace.id then career.profile.home = nil end
                    end
                end
                self.workers[pet] = nil
            end
        end
    end
    return true
end
function PalBaseTerminal:Upgrade(doer)
    if doer == nil or doer.userid ~= self.owner then return false, "NO_PERMISSION" end
    if doer:GetDistanceSqToInst(self.inst) > tuning.SUPPLY_RANGE ^ 2 then return false, "TOO_FAR" end
    local nextlevel = tuning.BASE_LEVELS[self.level + 1]
    if nextlevel == nil then return false, "MAX_LEVEL" end
    local sources = require("palcraft/economy").ExplicitSources(self.owner, self.inst)
    if not require("palcraft/economy").SpendSources(sources, nextlevel.upgrade) then return false, "MISSING_MATERIALS" end
    self.level = self.level + 1
    return true
end

function PalBaseTerminal:CycleMode(doer)
    if doer.userid ~= self.owner then return false end
    self.mode = self.mode % (self.level >= 2 and #tuning.MODES or 2) + 1
    self.inst._pal_mode:set(self.mode)
    if doer.components.talker ~= nil then doer.components.talker:Say(tuning.MODES[self.mode].name) end
    for pet in pairs(self.workers) do
        if pet:IsValid() then pet.components.pal_sanity.mode = self.mode end
    end
    return true
end

function PalBaseTerminal:ScanTargets(center, radius)
    local x, y, z = center.Transform:GetWorldPosition()
    local found = TheSim:FindEntities(x, y, z, radius, nil, EXCLUDE, INTEREST)
    table.sort(found, function(a, b)
        local da, db = center:GetDistanceSqToInst(a), center:GetDistanceSqToInst(b)
        return da < db or (da == db and a.GUID < b.GUID)
    end)
    -- Keep warehouses, hazards and field products visible even in a cluttered camp.
    local limits = { tree = 80, sapling = 24, storage = 96, field = 96, other = tuning.BASE_MAX_TARGETS }
    local targets = {}
    for _, target in ipairs(found) do
        local group = target:HasTag("smolder") and "hazard" or target:HasTag("tree") and (forestry.Mature(target) and "tree" or "sapling")
            or target.components.container ~= nil and "storage"
            or (forestry.IsWood(target) or target:HasTag("farm_plant") or target:HasTag("MINE_workable")) and "field" or "other"
        if limits[group] == nil or limits[group] > 0 then
            targets[#targets + 1] = target
            if limits[group] then limits[group] = limits[group] - 1 end
        end
    end
    return targets
end

function PalBaseTerminal:Scan()
    self.candidates = self:ScanTargets(self.inst, self.radius)
    for station in registry.Stations() do
        local workplace = station.components.pal_workplace
        if station:IsValid() and not workplace.unbound and self.inst:GetDistanceSqToInst(station) <= self.radius ^ 2
            and (workplace.builder == nil or self.owner == workplace.builder)
            and (workplace.base == nil or registry.Base(workplace.base) == nil) then workplace.base = self.id end
    end
    self.nextscan = GetTime() + tuning.BASE_SCAN
end

function PalBaseTerminal:IsStorage(inst)
    return inst:IsValid() and inst.components.container ~= nil and not inst:HasTag("pal_reserved")
        and not inst:HasTag("fridge") and inst.components.stewer == nil
        and not inst:HasTag("backpack") and inst.components.inventoryitem == nil
        and (access.Owner(inst) ~= nil and access.CanShare(self.inst, inst)
            or (access.Owner(inst) == nil and access.BaseFor(inst, self.owner) == self.inst))
end

function PalBaseTerminal:StorageFor(item, pet)
    local zone = pet and routes.Zone(self, pet) or nil
    if zone and zone.source and zone:RoleFor(pet) ~= "haul" then
        return require("palcraft/outpost").DropTarget(self, zone, item)
    end
    if zone and zone.destination then
        local dest = logistics.Find(self, zone.destination)
        if dest == nil then return nil, "收货箱已拆除或不再共享，请在工作区域重选。" end
        if logistics.Accepts(self, dest, item) then return dest end
        return nil, "指定收货箱无法接收，请检查空位、数量上限和物品过滤。"
    end
    local selected, bestscore
    for _, target in ipairs(self.candidates) do
        local supply = target:IsValid() and target.components.pal_supply ~= nil
            and access.CanShare(self.inst, target) and access.BaseFor(target, self.owner) == self.inst
            and (target.prefab == "pc_pal_supply_crate"
                or (target.components.pal_feeder ~= nil and target.components.pal_autosupply == nil)
                or (target.components.pal_autosupply ~= nil and target.components.pal_autosupply:Accepts(item.prefab)))
        local standard = logistics.IsWarehouse(target)
        if (standard and logistics.Accepts(self, target, item)) or (supply and not standard) then
            local container = target.components.container
            local matches, has_items = false, false
            for _, stored in pairs(container.slots) do
                has_items = true
                if stored.prefab == item.prefab then matches = true end
            end
            local canstore = standard
            if not standard then
                for slot = 1, container:GetNumSlots() do
                    if container:CanTakeItemInSlot(item, slot) then
                        local stored = container:GetItemInSlot(slot)
                        if stored == nil or (stored.prefab == item.prefab and stored.components.stackable ~= nil
                            and not stored.components.stackable:IsFull()) then canstore = true break end
                    end
                end
            end
            if canstore then
                local score = matches and 40 or (not has_items and 20 or 5)
                if supply then
                    if target.components.pal_autosupply ~= nil then score = 400
                    elseif target.components.pal_feeder ~= nil then
                        local stocked, consumers = nil, 0
                        for pet in pairs(self.workers) do
                            local needs = pet.components.pal_sanity
                            if pet:IsValid() and needs ~= nil and needs:FoodValues(item) ~= nil then
                                local suitable = 0
                                for _, stored in pairs(container.slots) do
                                    if needs:FoodValues(stored) ~= nil then
                                        suitable = suitable + (stored.components.stackable ~= nil and stored.components.stackable:StackSize() or 1)
                                    end
                                end
                                stocked, consumers = math.min(stocked or suitable, suitable), consumers + 1
                            end
                        end
                        local useful = consumers > 0 or next(self.workers) == nil
                        score = useful and (stocked or 0) < math.min(32, self:WorkerLimit() * 4) and 500 or 5
                    else score = items.Count(container, item.prefab) < 12 and 180 or 10 end
                end
                if score ~= nil then
                    if standard then score = score + logistics.Priority(target, item) end
                    score = score - math.sqrt(self.inst:GetDistanceSqToInst(target)) * 0.01
                    if bestscore == nil or score > bestscore then selected, bestscore = target, score end
                end
            end
        end
    end
    return selected
end

function PalBaseTerminal:SeedSource()
    for _, target in ipairs(self.candidates) do
        if self:IsSeedStorage(target) then
            for _, item in pairs(target.components.container.slots) do
                if item.components.farmplantable ~= nil and logistics.Available(self, target, item.prefab) > 0 then return target end
            end
        end
    end
end

function PalBaseTerminal:IsSeedStorage(source)
    return self:IsStorage(source) or (source:IsValid() and source.components.pal_supply ~= nil
        and source.components.container ~= nil and access.CanShare(self.inst, source)
        and access.BaseFor(source, self.owner) == self.inst)
end

function PalBaseTerminal:TakeSeed(source)
    if source == nil or not self:IsSeedStorage(source) then return nil end
    for _, item in pairs(source.components.container.slots) do
        if item.components.farmplantable ~= nil and logistics.Available(self, source, item.prefab) > 0 then return items.TakeOne(item) end
    end
end

function PalBaseTerminal:ReleaseTarget(target, pet)
    local list = target ~= nil and self.reservations[target] or nil
    if list ~= nil then
        list[pet] = nil
        if next(list) == nil then self.reservations[target] = nil end
    end
end

function PalBaseTerminal:CanReserve(target)
    local list, count = self.reservations[target], 0
    if list ~= nil then for _ in pairs(list) do count = count + 1 end end
    local workplace = target.components.pal_workplace
    local capacity = workplace ~= nil and workplace.role == "smelt" and workplace.capacity or 1
    return count < capacity
end

function PalBaseTerminal:Reserve(target, pet)
    self.reservations[target] = self.reservations[target] or {}
    self.reservations[target][pet] = true
end

function PalBaseTerminal:Emergency(pet)
    if pet.components.pal_worker:Level("extinguish") <= 0 then return nil end
    local x, _, z = self.inst.Transform:GetWorldPosition()
    local closest, distance
    for _, target in ipairs(TheSim:FindEntities(x, 0, z, self.radius, { "smolder" }, EXCLUDE)) do
        if target:IsValid() and target:HasTag("smolder") and self:CanReserve(target)
            and (target._pal_work_cooldown or 0) <= GetTime() then
            local d = pet:GetDistanceSqToInst(target)
            if distance == nil or d < distance then closest, distance = target, d end
        end
    end
    if closest ~= nil then return { kind = "extinguish", target = closest } end
end

local function fieldProduct(zone, item)
    if zone == nil or zone.role == "haul" then return true end
    if zone.role == "chop" then return forestry.IsWood(item) end
    if zone.role == "mine" then
        return item.prefab == "rocks" or item.prefab == "flint" or item.prefab == "goldnugget"
            or item.prefab == "nitre" or item.prefab == "ice" or item.prefab == "moonrocknugget"
            or item.prefab == "moonglass" or item.prefab == "rock_avocado_fruit"
    end
    if zone.role == "gather" then return item.prefab == "berries" or item.prefab == "berries_juicy" end
    if zone.role == "apiary" then return item.prefab == "honey" end
    return item.components.farmplantable ~= nil or item.components.edible ~= nil
end

function PalBaseTerminal:JobFor(pet)
    local worker = pet.components.pal_worker
    local career = pet.components.pal_career
    local emergency = self:Emergency(pet)
    if emergency then return emergency end
    local zone = routes.Zone(self, pet)
    local cargo = worker:Cargo()
    if not cargo and zone and zone.source and zone:Contains(zone.haulers, career.profile.id) then
        local job, reason = require("palcraft/outpost").Job(self, pet, zone)
        if job then
            local ok, why = career:JobAllowed("haul", job.target)
            if ok then return job end
            career:SetStatus(why)
        else
            career:SetStatus(reason and "storage_full" or "no_target", reason or "等待野外暂存箱到货。")
        end
        return nil
    end
    local batch = cargo ~= nil and worker:CanBatch()
    local priority = { harvest = 90, plant = 80, haul = 70,
        gather = 85, tend = 65, apiary = 62, water = 60, smelt = 55, kindle = 50, cool = 45, mine = 30, chop = 25 }
    local selected, score
    local seed_source = worker:Level("plant") > 0 and self:SeedSource() or nil
    local wood_stock = worker:Level("chop") > 0 and forestry.Stock(self) or 0
    local rejected, storage_reason, wood_blocked
    local candidates = routes.Targets(self, zone)
    local destinations = {}
    for _, target in ipairs(candidates) do
        if cargo ~= nil and not batch then break end
        if target:IsValid() and self:CanReserve(target)
            and (target.components.pal_workplace == nil or target.components.pal_workplace.base == self.id)
            and (zone and zone:Includes(target) and (zone.builder == self.owner or self.inst:GetDistanceSqToInst(target) <= self.radius ^ 2)
                or not zone and self.inst:GetDistanceSqToInst(target) <= self.radius ^ 2) then
            local kind
            local c = target.components
            if target:HasTag("soil") and worker:Level("plant") > 0 and seed_source ~= nil then
                kind = "plant"
            elseif c.pickable ~= nil and c.pickable:CanBePicked()
                and worker:Level("gather") > 0 and target.prefab:find("berrybush", 1, true) ~= nil then
                kind = "gather"
            elseif c.pickable ~= nil and c.pickable:CanBePicked()
                and worker:Level("harvest") > 0 and (target:HasTag("farm_plant") or target:HasTag("crop")) then
                kind = "harvest"
            elseif c.farmplanttendable ~= nil and target:HasTag("tendable_farmplant") and worker:Level("tend") > 0 then
                kind = "tend"
            elseif target:HasTag("beebox") and c.harvestable ~= nil and c.harvestable:CanBeHarvested()
                and c.harvestable.produce >= 3 and worker:Level("apiary") > 0 then
                kind = "apiary"
            elseif c.inventoryitem ~= nil and c.inventoryitem.owner == nil and c.inventoryitem.canbepickedup
                and c.container == nil
                and not target:HasTag("pal_sphere") and not target:HasTag("irreplaceable")
                and (worker:Level("haul") > 0 or (target.prefab == "log" and worker:Level("chop") > 0))
                and fieldProduct(zone, target)
                and (not batch or (target.prefab == cargo.prefab and pet:GetDistanceSqToInst(target) <= 16 ^ 2)) then
                if destinations[target.prefab] == nil then
                    local dest, why = self:StorageFor(target, pet)
                    destinations[target.prefab] = dest or false
                    if not dest then storage_reason = why or "没有可用仓库，请在营地建箱并留出空位。" end
                    if target.prefab == "log" and not dest then wood_blocked = storage_reason end
                end
                if destinations[target.prefab] and worker:Level("haul") > 0 then kind = "haul" end
            elseif c.pal_furnace ~= nil and c.pal_furnace:CanSmelt() and worker:Level("smelt") > 0 then
                kind = "smelt"
            elseif c.stewer ~= nil and c.stewer:IsCooking() and worker:Level("kindle") > 0 then
                kind = "kindle"
            elseif target:HasTag("fridge") and c.container ~= nil and worker:Level("cool") > 0 then
                kind = "cool"
            elseif target:HasTag("farm_plant") and worker:Level("water") > 0 then
                kind = "water"
            elseif c.workable ~= nil and c.workable:CanBeWorked() then
                local action = c.workable:GetWorkAction()
                if action == ACTIONS.CHOP and worker:Level("chop") > 0 and target:HasTag("tree") then
                    local allowed, reason = forestry.Allowed(self, pet, target, wood_stock)
                    if allowed then kind = "chop" elseif reason ~= "other_role" then rejected = reason end
                elseif action == ACTIONS.MINE and worker:Level("mine") > 0 then
                    local marked = FINITE_ORES[target.prefab] and zone ~= nil and zone.role == "mine"
                    if marked or target.prefab == "rock_avocado_fruit" or target.prefab == "moonglass_rock"
                        or target.prefab == "moonglass_rock_fused" or target.prefab == "pc_pal_vein" then kind = "mine" end
                end
            end
            if kind ~= nil and (cargo == nil or kind == "haul") then
                local cooldown = target._pal_work_cooldown or 0
                local value = priority[kind] - math.sqrt(pet:GetDistanceSqToInst(target)) * 0.1
                local allowed, reason = true, nil
                if career ~= nil then
                    allowed, reason = career:JobAllowed(kind, target)
                    value = value + (career.profile.preferred == kind and 5 or 0)
                    if career.profile.duty_role == kind and career.profile.duty_mode == "prefer" then value = value + 100 end
                    if career.profile.personality == "homebody" then value = value - math.sqrt(pet:GetDistanceSqToInst(target)) * 0.15 end
                end
                if target.components.pal_workplace ~= nil then value = value + target.components.pal_workplace.priority * 10 end
                if kind == "haul" and zone ~= nil and not zone.source and zone.role == "chop" and #zone.haulers > 0
                    and zone:RoleFor(pet) ~= "haul" then value = value - 80 end
                if not allowed and reason ~= "other_role" then rejected = reason end
                if allowed and cooldown <= GetTime() and (score == nil or value > score) then
                    selected, score = { kind = kind, target = target, source = kind == "plant" and seed_source or nil }, value
                end
            end
        end
    end
    if wood_blocked and selected and selected.kind == "chop" then
        if career then career:SetStatus("storage_full", "还有木头未运回。" .. wood_blocked) end
        return nil
    end
    if selected == nil and cargo ~= nil then
        local storage, reason = self:StorageFor(cargo, pet)
        if storage ~= nil then return { kind = "deliver", target = storage } end
        if career ~= nil then career:SetStatus("storage_full", reason or "请留出仓位，货物仍在伙伴身上。") end
        return nil
    end
    local origin = zone and zone.inst or self.inst
    if selected == nil and worker:Level("guard") > 0 and (career == nil or career:JobAllowed("guard", origin)) then
        local readiness = require("palcraft/readiness")
        local allowed, reason = readiness.CanPatrol(pet)
        if not allowed then
            if career then career:SetStatus("resting", reason) end
            return nil
        end
        local escort = readiness.Escort(pet)
        if escort then return { kind = "guard", target = escort, escort = escort } end
        local radius = zone and zone.radius_tiles * 4 or self.radius
        local x, _, z = origin.Transform:GetWorldPosition()
        for _ = 1, 5 do
            local angle = math.random() * 2 * math.pi
            local px, pz = x + radius * 0.6 * math.cos(angle), z + radius * 0.6 * math.sin(angle)
            if routes.InPoint(self, pet, px, pz) and require("palcraft/rules").SafeGround(px, 0, pz) then
                return { kind = "guard", point = Vector3(px, 0, pz), target = origin }
            end
        end
    end
    if selected == nil and career ~= nil then
        local station = career:GetStation()
        if station ~= nil and station.components.pal_workplace:Contains(station.components.pal_workplace.reserve, career.profile.id)
            and not station.components.pal_workplace:Allows(pet) then rejected = "standby" end
        local missing = station ~= nil and (station.components.pal_workplace.role == "smelt" or station.components.pal_workplace.role == "kindle")
        local role = station ~= nil and station.components.pal_workplace:RoleFor(pet) or career.profile.duty_role
        if (role == "haul" or role == "chop") and storage_reason and rejected ~= "standby" then
            career:SetStatus("storage_full", storage_reason)
            return nil
        end
        if role == "chop" and (self.wood_target or 80) > 0 and forestry.Stock(self) >= (self.wood_target or 80) then rejected = "wood_target" end
        career:SetStatus(rejected or (missing and "raw_materials" or "no_target"),
            rejected == nil and careers.JobHints[role] or nil)
    end
    return selected
end

function PalBaseTerminal:Dispatch()
    if self.owner == nil then return end
    if GetTime() >= self.nextscan then self:Scan() end
    local count = 0
    for pet in pairs(self.workers) do
        if not pet:IsValid() or pet.components.health:IsDead()
            or pet.components.pal_worker.base ~= self.inst then self.workers[pet] = nil
        else count = count + 1 end
    end
    for pet in registry.Members() do
        local worker = pet.components.pal_worker
        if count >= self:WorkerLimit() then break end
        if pet:IsValid() and worker ~= nil and worker.base == nil and not worker.pending_base_id and not worker.followonly
            and (pet.components.pal_upkeep == nil or not pet.components.pal_upkeep.data.deserted)
            and not worker.standby and access.CanUse(self.inst, pet.components.pal_companion.owner) and not pet.components.pal_sanity:IsShadow()
            and pet:GetDistanceSqToInst(self.inst) <= self.radius ^ 2 then
            local budget = require("palcraft/economy").Budget(self.owner, self.inst)
            if budget.used + require("palcraft/balance").Species(pet.pal_species.id).points <= self:SupportCapacity() then
                worker.base = self.inst
                self.workers[pet] = true
                if worker.UpdateSimulation then worker:UpdateSimulation() end
                count = count + 1
            end
        end
    end
    for target, list in pairs(self.reservations) do
        for pet in pairs(list) do
            if not target:IsValid() or not pet:IsValid() or pet.components.pal_worker.job == nil then list[pet] = nil end
        end
        if next(list) == nil then self.reservations[target] = nil end
    end
    local assigned = 0
    local ordered = {}
    for pet in pairs(self.workers) do ordered[#ordered + 1] = pet end
    table.sort(ordered, function(a, b)
        local ca, cb = a.components.pal_career, b.components.pal_career
        local sa, sb = ca ~= nil and ca:GetStation() or nil, cb ~= nil and cb:GetStation() or nil
        local pa, pb = sa ~= nil and sa.components.pal_workplace.priority or 2, sb ~= nil and sb.components.pal_workplace.priority or 2
        if pa ~= pb then return pa > pb end
        return a.GUID < b.GUID
    end)
    for _, pet in ipairs(ordered) do
        local worker = pet.components.pal_worker
        pet.components.pal_sanity.mode = self.mode
        if assigned < tuning.BASE_MAX_JOBS and (worker.job == nil or (worker.job.kind ~= "extinguish"
            and worker:Level("extinguish") > 0)) and worker:CanWork() then
            local job
            if worker.job == nil then job = self:JobFor(pet) else job = self:Emergency(pet) end
            if job ~= nil then
                worker:Assign(job)
                if job.kind ~= "guard" and job.kind ~= "deliver" then self:Reserve(job.target, pet) end
                assigned = assigned + 1
            end
        end
    end
end

function PalBaseTerminal:OnSave()
    return { owner = self.owner, mode = self.mode, id = self.id, rations = self.rations, rest_policy = self.rest_policy,
        level = self.level, members = self.members, wood_target = self.wood_target, replant = self.replant,
        ledger = logistics.CleanLedger(self.ledger), readiness = self.readiness }
end
function PalBaseTerminal:OnLoad(data)
    if data ~= nil then
        self.owner = data.owner
        self.wood_target = (data.wood_target == 0 or data.wood_target == 40 or data.wood_target == 80 or data.wood_target == 160) and data.wood_target or 80
        self.replant = data.replant ~= false
        self.level = tuning.BASE_LEVELS[data.level] and data.level or 3
        self.ledger = logistics.CleanLedger(data.ledger)
        self.readiness = require("palcraft/readiness").Clean(data.readiness)
        self.members = {}
        if type(data.members) == "table" then
            local count = 0
            for userid, enabled in pairs(data.members) do
                if enabled == true and type(userid) == "string" and #userid > 0 and #userid <= 128 and count < 8 then
                    self.members[userid], count = true, count + 1
                end
            end
        end
        if careers.ValidID(data.id) then self.id = data.id end
        self.rations = data.rations == 3 and 3 or (data.rations == 2 and 2 or 1)
        self.rest_policy = data.rest_policy == 3 and 3 or (data.rest_policy == 1 and 1 or 2)
        self.mode = tuning.MODES[data.mode] ~= nil and data.mode or 2
        if self.level == 1 and self.mode == 3 then self.mode = 2 end
        self.inst._pal_mode:set(self.mode)
    end
end
function PalBaseTerminal:OnRemoveFromEntity()
    registry.RemoveBase(self.inst)
    if self.task ~= nil then self.task:Cancel() self.task = nil end
    for pet in pairs(self.workers) do
        if pet:IsValid() and pet.components.pal_worker.base == self.inst then
            pet.components.pal_worker:CancelJob()
            pet.components.pal_worker.base = nil
            pet.components.pal_worker.standby = true
        end
    end
    self.workers = {}
    for station in registry.Stations() do
        if station:IsValid() and station.components.pal_workplace.base == self.id then
            if station.components.pal_workplace.source and self.inst:IsValid() then
                require("palcraft/outpost").Disable(self, station.components.pal_workplace)
            end
            station.components.pal_workplace:Clear()
            station.components.pal_workplace.base = nil
            station.components.pal_workplace.destination = nil
            station.components.pal_workplace.source = nil
        end
    end
end
return PalBaseTerminal
