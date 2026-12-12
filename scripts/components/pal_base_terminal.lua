local tuning = require("palcraft/tuning")
local registry = require("palcraft/registry")
local items = require("palcraft/items")
local careers = require("palcraft/career_data")
local access = require("palcraft/access")
local forestry = require("palcraft/forestry")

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
    local sources = require("palcraft/economy").Sources(self.owner, self.inst)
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

function PalBaseTerminal:Scan()
    local x, y, z = self.inst.Transform:GetWorldPosition()
    local found = TheSim:FindEntities(x, y, z, self.radius, nil, EXCLUDE, INTEREST)
    table.sort(found, function(a, b)
        return self.inst:GetDistanceSqToInst(a) < self.inst:GetDistanceSqToInst(b)
    end)
    self.candidates = {}
    local trees, other = 0, 0
    for _, target in ipairs(found) do
        if target:HasTag("tree") then
            if trees < 80 then self.candidates[#self.candidates + 1] = target trees = trees + 1 end
        elseif other < tuning.BASE_MAX_TARGETS then
            self.candidates[#self.candidates + 1] = target
            other = other + 1
        end
    end
    for station in registry.Stations() do
        local workplace = station.components.pal_workplace
        if station:IsValid() and self.inst:GetDistanceSqToInst(station) <= self.radius ^ 2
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

function PalBaseTerminal:StorageFor(item)
    local selected, bestscore
    for _, target in ipairs(self.candidates) do
        local supply = target:IsValid() and target.components.pal_supply ~= nil
            and access.CanShare(self.inst, target) and access.BaseFor(target, self.owner) == self.inst
            and (target.prefab == "pc_pal_supply_crate"
                or (target.components.pal_feeder ~= nil and target.components.pal_autosupply == nil)
                or (target.components.pal_autosupply ~= nil and target.components.pal_autosupply:Accepts(item.prefab)))
        if self:IsStorage(target) or supply then
            local container = target.components.container
            local matches, has_items = false, false
            for _, stored in pairs(container.slots) do
                has_items = true
                if stored.prefab == item.prefab then matches = true end
            end
            local canstore = false
            for slot = 1, container:GetNumSlots() do
                if container:CanTakeItemInSlot(item, slot) then
                    local stored = container:GetItemInSlot(slot)
                    if stored == nil or (stored.prefab == item.prefab and stored.components.stackable ~= nil
                        and not stored.components.stackable:IsFull()) then canstore = true break end
                end
            end
            if canstore then
                local score = matches and 40 or (not has_items and 20 or nil)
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
                if item.components.farmplantable ~= nil then return target end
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
        if item.components.farmplantable ~= nil then return items.TakeOne(item) end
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

function PalBaseTerminal:JobFor(pet)
    local worker = pet.components.pal_worker
    local career = pet.components.pal_career
    local cargo = items.FirstCargo(pet)
    if cargo ~= nil then
        local storage = self:StorageFor(cargo)
        if storage ~= nil then return { kind = "deliver", target = storage } end
        if career ~= nil then career:SetStatus("storage_full") end
        return nil
    end
    local priority = { extinguish = 100, harvest = 90, plant = 80, haul = 70,
        gather = 85, tend = 65, apiary = 62, water = 60, smelt = 55, kindle = 50, cool = 45, mine = 30, chop = 25 }
    local selected, score
    local seed_source = worker:Level("plant") > 0 and self:SeedSource() or nil
    local wood_stock = worker:Level("chop") > 0 and forestry.Stock(self) or 0
    local rejected
    for _, target in ipairs(self.candidates) do
        if target:IsValid() and self:CanReserve(target)
            and (target.components.pal_workplace == nil or target.components.pal_workplace.base == self.id)
            and self.inst:GetDistanceSqToInst(target) <= self.radius ^ 2 then
            local kind
            local c = target.components
            if target:HasTag("smolder") and worker:Level("extinguish") > 0 then
                kind = "extinguish"
            elseif target:HasTag("soil") and worker:Level("plant") > 0 and seed_source ~= nil then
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
                and worker:Level("haul") > 0 and self:StorageFor(target) ~= nil then
                kind = "haul"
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
                    if allowed then kind = "chop" else rejected = reason end
                elseif action == ACTIONS.MINE and worker:Level("mine") > 0 then
                    local post = career ~= nil and career:GetStation() or nil
                    local marked = FINITE_ORES[target.prefab] and post ~= nil and post.components.pal_workplace.configurable
                        and post.components.pal_workplace.role == "mine" and post:GetDistanceSqToInst(target) <= 24 ^ 2
                    if marked or target.prefab == "rock_avocado_fruit" or target.prefab == "moonglass_rock"
                        or target.prefab == "moonglass_rock_fused" or target.prefab == "pc_pal_vein" then kind = "mine" end
                end
            end
            if kind ~= nil then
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
                if not allowed and reason ~= "other_role" then rejected = reason end
                if allowed and cooldown <= GetTime() and (score == nil or value > score) then
                    selected, score = { kind = kind, target = target, source = kind == "plant" and seed_source or nil }, value
                end
            end
        end
    end
    local guard_allowed = career == nil or career:JobAllowed("guard", self.inst)
    if selected == nil and worker:Level("guard") > 0 and guard_allowed then
        local angle = math.random() * 2 * math.pi
        local x, _, z = self.inst.Transform:GetWorldPosition()
        local px, pz = x + self.radius * 0.6 * math.cos(angle), z + self.radius * 0.6 * math.sin(angle)
        if require("palcraft/rules").SafeGround(px, 0, pz) then
            selected = { kind = "guard", point = Vector3(px, 0, pz), target = self.inst }
        end
    end
    if selected == nil and career ~= nil then
        local station = career:GetStation()
        if station ~= nil and station.components.pal_workplace:Contains(station.components.pal_workplace.reserve, career.profile.id)
            and not station.components.pal_workplace:Allows(pet) then rejected = "standby" end
        local missing = station ~= nil and (station.components.pal_workplace.role == "smelt" or station.components.pal_workplace.role == "kindle")
        local role = station ~= nil and station.components.pal_workplace.role or career.profile.duty_role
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
        if pet:IsValid() and worker ~= nil and worker.base == nil and not worker.followonly
            and (pet.components.pal_upkeep == nil or not pet.components.pal_upkeep.data.deserted)
            and not worker.standby and access.CanUse(self.inst, pet.components.pal_companion.owner) and not pet.components.pal_sanity:IsShadow()
            and pet:GetDistanceSqToInst(self.inst) <= self.radius ^ 2 then
            local budget = require("palcraft/economy").Budget(self.owner, self.inst)
            if budget.used + require("palcraft/balance").Species(pet.pal_species.id).points <= self:SupportCapacity() then
                worker.base = self.inst
                self.workers[pet] = true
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
        if assigned < tuning.BASE_MAX_JOBS and worker.job == nil and worker:CanWork() then
            local job = self:JobFor(pet)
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
        level = self.level, members = self.members, wood_target = self.wood_target, replant = self.replant }
end
function PalBaseTerminal:OnLoad(data)
    if data ~= nil then
        self.owner = data.owner
        self.wood_target = (data.wood_target == 0 or data.wood_target == 40 or data.wood_target == 80 or data.wood_target == 160) and data.wood_target or 80
        self.replant = data.replant ~= false
        self.level = data.level == 1 and 1 or (data.level == 2 and 2 or 3)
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
            station.components.pal_workplace:Clear()
            station.components.pal_workplace.base = nil
        end
    end
end
return PalBaseTerminal
