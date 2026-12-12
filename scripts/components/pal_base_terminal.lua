local tuning = require("palcraft/tuning")
local registry = require("palcraft/registry")
local items = require("palcraft/items")
local careers = require("palcraft/career_data")

local EXCLUDE = { "INLIMBO", "FX", "DECOR", "NOCLICK", "player", "pal_companion" }
local INTEREST = { "soil", "farm_plant", "pickable", "harvestable", "beebox", "tendable_farmplant", "_inventoryitem", "_container", "CHOP_workable", "MINE_workable", "smolder", "stewer", "pal_station" }
local FINITE_ORES = { rock1 = true, rock2 = true, rock_flintless = true, rock_ice = true, rock_moon = true, rock_petrified_tree = true }
local PalBaseTerminal = Class(function(self, inst)
    self.inst = inst
    self.owner, self.mode = nil, 2
    self.id, self.rations, self.rest_policy = careers.ID("base"), 1, 2
    self.radius = tuning.BASE_RADIUS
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

function PalBaseTerminal:CycleMode(doer)
    if doer.userid ~= self.owner then return false end
    self.mode = self.mode % #tuning.MODES + 1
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
    for i = 1, math.min(#found, tuning.BASE_MAX_TARGETS) do self.candidates[i] = found[i] end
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
end

function PalBaseTerminal:StorageFor(item)
    local empty
    local supply_items = { pc_pal_ration = true, pc_pal_toolkit = true, pc_pal_spiritfeed = true,
        gears = true, nightmarefuel = true, livinglog = true, silk = true, charcoal = true }
    for _, target in ipairs(self.candidates) do
        local supply = target:IsValid() and target.prefab == "pc_pal_supply_crate" and supply_items[item.prefab] == true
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
                if supply then return target end
                if matches then return target end
                if not has_items then empty = empty or target end
            end
        end
    end
    return empty
end

function PalBaseTerminal:SeedSource()
    for _, target in ipairs(self.candidates) do
        if self:IsStorage(target) then
            for _, item in pairs(target.components.container.slots) do
                if item.components.farmplantable ~= nil then return target end
            end
        end
    end
end

function PalBaseTerminal:TakeSeed(source)
    if source == nil or not self:IsStorage(source) then return nil end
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
                    kind = "chop"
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
                    if career.profile.personality == "homebody" then value = value - math.sqrt(pet:GetDistanceSqToInst(target)) * 0.15 end
                end
                if target.components.pal_workplace ~= nil then value = value + target.components.pal_workplace.priority * 10 end
                if not allowed then rejected = reason end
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
        career:SetStatus(rejected or (missing and "raw_materials" or "no_target"))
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
        if count >= tuning.BASE_MAX_WORKERS then break end
        if pet:IsValid() and worker ~= nil and worker.base == nil and not worker.followonly
            and (pet.components.pal_upkeep == nil or not pet.components.pal_upkeep.data.deserted)
            and pet.components.pal_companion.owner == self.owner and not pet.components.pal_sanity:IsShadow()
            and pet:GetDistanceSqToInst(self.inst) <= self.radius ^ 2 then
            worker.base = self.inst
            self.workers[pet] = true
            count = count + 1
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
    return { owner = self.owner, mode = self.mode, id = self.id, rations = self.rations, rest_policy = self.rest_policy }
end
function PalBaseTerminal:OnLoad(data)
    if data ~= nil then
        self.owner = data.owner
        if careers.ValidID(data.id) then self.id = data.id end
        self.rations = data.rations == 3 and 3 or (data.rations == 2 and 2 or 1)
        self.rest_policy = data.rest_policy == 3 and 3 or (data.rest_policy == 1 and 1 or 2)
        self.mode = tuning.MODES[data.mode] ~= nil and data.mode or 2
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
