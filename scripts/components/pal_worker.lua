local tuning = require("palcraft/tuning")
local items = require("palcraft/items")
local registry = require("palcraft/registry")
local rules = require("palcraft/rules")
local ecology = require("palcraft/ecology")
local access = require("palcraft/access")
local forestry = require("palcraft/forestry")
local logistics = require("palcraft/logistics")
local routes = require("palcraft/routes")

local PalWorker = Class(function(self, inst)
    self.inst = inst
    self.base, self.job = nil, nil
    self.working = false
end)

function PalWorker:Level(kind) return self.inst.pal_species.skills[kind] or 0 end
function PalWorker:EffectiveMode()
    local kind = self.job ~= nil and self.job.kind or nil
    local mode = self.inst.components.pal_sanity.mode
    if kind == "cool" or kind == "kindle" then return 2 end
    if mode == 3 and self.base ~= nil and self.base:IsValid() and self.base.components.pal_base_terminal.level == 1 then return 2 end
    return mode
end
function PalWorker:CanWork()
    if self.standby or self.returning or self.pending_base_id ~= nil
        or (self.quick ~= nil and not self.quick.executing) then return false end
    local sanity = self.inst.components.pal_sanity
    if self.inst.components.health:IsDead() or not sanity:CanAct() or self.recovering then return false end
    local career = self.inst.components.pal_career
    if career ~= nil and career.incompatible ~= nil then return false end
    if self.inst.components.combat.target ~= nil then
        if career ~= nil then career:SetStatus("combat") end
        return false
    end
    if career ~= nil then
        if not career:DutyAvailable() then
            career:SetStatus(career.profile.break_left > 0 and "breaktime" or "offshift")
            return false
        end
    end
    if self.inst.sg ~= nil and self.inst.sg:HasStateTag("frozen") then return false end
    if TheWorld.state.isnight and not self.inst.pal_species.ecology.nocturnal
        and not self.inst.components.pal_genetics:Has("perpetual") then return false end
    return true
end

function PalWorker:Assign(job)
    self:CancelJob()
    self.job, self.progress = job, 0
    if job.kind == "chop" and self.base ~= nil then
        local base = self.base.components.pal_base_terminal
        job.tree_source = forestry.SeedSource(base, self.inst, job.target)
    end
    self.deadline, self.lastmove = GetTime() + tuning.JOB_TIMEOUT, GetTime()
    self.lastdistance = nil
    self:ExitRoutine()
    if job.kind == "guard" then require("palcraft/readiness").Tick(self.inst, 0) end
    local career = self.inst.components.pal_career
    if career ~= nil and job.target ~= nil then
        career:SetStatus(job.kind == "deliver" and "deliver" or "commute", require("palcraft/career_data").RoleNames[job.kind])
    end
    if career ~= nil and self.inst.pal_species.ecology.unstable and (job.kind == "kindle" or job.kind == "cool") then
        if career.profile.last_role ~= nil and career.profile.last_role ~= job.kind then
            career.profile.adjust_left = math.max(career.profile.adjust_left, require("palcraft/calendar").ToSeconds(0.125))
        end
        career.profile.last_role = job.kind
    end
end

function PalWorker:CancelJob(reason)
    self.seed_reserve = nil
    local career = self.inst.components.pal_career
    if reason ~= nil and career ~= nil then career:SetStatus(reason) end
    if reason == "blocked" and self.job ~= nil and self.job.target:IsValid() then
        self.job.target._pal_work_cooldown = GetTime() + 10
    end
    if self.job ~= nil and self.base ~= nil and self.base:IsValid() then
        self.base.components.pal_base_terminal:ReleaseTarget(self.job.target, self.inst)
    end
    if self.cooler ~= nil and self.cooler:IsValid() then
        if self.added_preserver then self.cooler:RemoveComponent("preserver")
        elseif self.cooler.components.preserver ~= nil then
            self.cooler.components.preserver:SetPerishRateMultiplier(self.old_preserve or 1)
        end
        self.cooler._pal_cooler = nil
    end
    self.cooler, self.old_preserve, self.added_preserver = nil, nil, nil
    self.job, self.progress, self.working = nil, 0, false
    if self.inst.sg ~= nil and self.inst.sg.currentstate.name == "work" then self.inst.sg:GoToState("idle") end
end

function PalWorker:FindBase()
    if self.base ~= nil and not self.base:IsValid() then self:CancelJob() self.base = nil end
    if self.followonly then self.base = nil end
    self:UpdateSimulation()
end

-- Only deployed workers need their brains awake when the owner leaves the area.
function PalWorker:UpdateSimulation()
    local awake = (self.base ~= nil and self.base:IsValid() and not self.standby) or self.returning == true
    if self.deployed ~= awake and self.inst.entity ~= nil then
        self.inst.entity:SetCanSleep(not awake)
        self.deployed = awake
    end
end

function PalWorker:SetStandby(value)
    self:CancelJob()
    self:ExitRoutine()
    self.pending_base_id, self.quick, self.returning = nil, nil, nil
    self.standby = value == true
    self.inst.components.locomotor:Stop()
    if self.standby then self.inst.components.combat:SetTarget(nil) end
    local career = self.inst.components.pal_career
    if career ~= nil then
        career:SetStatus(self.standby and "idle" or (self.base ~= nil and "idle" or "follow"),
            self.standby and "原地待命，再次派工可恢复" or nil)
    end
    self:UpdateSimulation()
    return true
end

function PalWorker:ReturnHome()
    if self.base == nil or not self.base:IsValid() then return false, "请先在基地安排驻守。" end
    self:SetStandby(false)
    self.returning, self.lastdistance, self.lastmove = true, nil, GetTime()
    self.inst.components.pal_career:SetStatus("commute", "返回监工台后待命")
    return true
end

function PalWorker:HoldStep()
    if self.returning then
        local base = self.base
        if base ~= nil and base:IsValid() and self.inst:GetDistanceSqToInst(base) > 3 ^ 2 then
            local distance = self.inst:GetDistanceSqToInst(base)
            if self.lastdistance == nil or distance < self.lastdistance - .2 then
                self.lastdistance, self.lastmove = distance, GetTime()
            elseif GetTime() - self.lastmove > 20 then
                self:SetStandby(true)
                self.inst.components.pal_career:SetStatus("blocked", "回程受阻，已停在原地")
                return true
            end
            self.inst.components.locomotor:GoToPoint(base:GetPosition(), nil, true)
            return true
        end
        self:SetStandby(true)
    end
    self.inst.components.locomotor:Stop()
    return true
end

function PalWorker:SetFollowOnly(value, requested_base)
    local owner = self.inst.components.pal_companion.owner
    local base
    if value then
        local count = 0
        for other in registry.Owned(owner) do
            local worker = other.components.pal_worker
            if other ~= self.inst and other:IsValid() and not other.components.health:IsDead()
                and not other.components.pal_sanity:IsShadow() and worker ~= nil and not worker.standby
                and (worker.followonly or worker.base == nil)
                and (other.components.pal_upkeep == nil or not other.components.pal_upkeep.data.deserted) then count = count + 1 end
        end
        if count >= registry.FollowerLimit(owner) then return false, "FOLLOWER_LIMIT" end
    else
        base = requested_base or access.BaseFor(self.inst, owner)
        if base ~= nil and (not base:IsValid() or not access.CanUse(base, owner)
            or (self.base ~= base and base:GetDistanceSqToInst(self.inst) > base.components.pal_base_terminal.radius ^ 2)) then return false, "NO_BASE" end
        if base == nil then return false, "NO_BASE" end
        local terminal = base.components.pal_base_terminal
        local budget = require("palcraft/economy").Budget(owner, base)
        if self.base ~= base then
            if budget.workers >= terminal:WorkerLimit() then return false, "BASE_FULL" end
            if budget.used + require("palcraft/balance").Species(self.inst.pal_species.id).points > terminal:SupportCapacity() then
                return false, "SUPPORT_CAP"
            end
        end
    end
    self:CancelJob()
    if self.base ~= nil and self.base:IsValid() then self.base.components.pal_base_terminal.workers[self.inst] = nil end
    self.followonly = value
    self.returning, self.quick, self.pending_base_id = nil, nil, nil
    self.standby = nil
    self.inst._pal_followonly:set(value)
    self.base = base
    if base ~= nil then base.components.pal_base_terminal.workers[self.inst] = true end
    self:UpdateSimulation()
    return true
end

function PalWorker:NeedsRecovery()
    local sanity = self.inst.components.pal_sanity
    if sanity:IsShadow() then return false end
    local career = self.inst.components.pal_career
    local low = sanity.hunger < 30 or sanity.stage == "broken" or (sanity.mode ~= 3 and sanity.sanity < 20)
    if low then self.recovering = true end
    if self.recovering and sanity.hunger >= 70 and sanity.sanity >= 50
        and sanity.stage == "normal" and sanity.overwork <= 0 then self.recovering = nil end
    local routine = career ~= nil and self.base ~= nil and not career:DutyAvailable()
    local legacy_night = career == nil and TheWorld.state.isnight and not self.inst.components.pal_genetics:Has("perpetual")
    local strike = self.inst.components.pal_upkeep ~= nil and self.inst.components.pal_upkeep:IsOnStrike()
    return self.recovering == true or routine or legacy_night or strike
end

function PalWorker:ExitRoutine()
    self.rest_target = nil
    if self.inst.sg ~= nil and (self.inst.sg.currentstate.name == "pal_resting"
        or self.inst.sg.currentstate.name == "pal_stretch") then self.inst.sg:GoToState("idle") end
end

local function mealDistance(pet, station, base, career)
    local container = station.components.container
    if container == nil or not access.CanShare(station, pet) then return nil end
    local needs, favorite = pet.components.pal_sanity, false
    local edible = false
    for _, food in pairs(container.slots) do
        local values = needs:FoodValues(food)
        local quality = career and career:FoodQuality(food) or 1
        if values and (needs.stage ~= "broken" or (values.sanity or 0) >= 15)
            and (quality >= base.rations or needs.hunger < 30 or needs.stage == "broken") then
            edible = true
            if career and food.prefab == career.profile.favorite then favorite = true break end
        end
    end
    if edible then return pet:GetDistanceSqToInst(station) * (favorite and .5 or 1) end
end

function PalWorker:RecoveryStep()
    if not self:NeedsRecovery() then return false end
    self:CancelJob()
    local base = self.base ~= nil and self.base:IsValid() and self.base.components.pal_base_terminal or nil
    local sanity = self.inst.components.pal_sanity
    local career = self.inst.components.pal_career
    local need_food = sanity.hunger < 70 or (TheWorld.state.isdusk and sanity.hunger < 95)
    self.rest_target = nil
    if base ~= nil then
        local best, distance
        local home = career ~= nil and career:GetHome() or nil
        for _, station in ipairs(base.candidates) do
            if station:IsValid() and (station._pal_recovery_skip or 0) <= GetTime() then
                local useful = need_food and station.components.pal_feeder ~= nil
                    or (not need_food and station.components.pal_rest ~= nil
                        and (station.components.pal_rest.spa or home == nil or home == station)
                        and (sanity.stage ~= "broken" or station.components.pal_rest.spa))
                if useful then
                    local d
                    if need_food then d = mealDistance(self.inst, station, base, career)
                    elseif access.CanShare(station, self.inst) then d = self.inst:GetDistanceSqToInst(station) end
                    if d ~= nil and (distance == nil or d < distance) then best, distance = station, d end
                end
            end
        end
        if best == nil and self.inst:GetDistanceSqToInst(base.inst) > base.radius ^ 2 then
            best, distance = base.inst, self.inst:GetDistanceSqToInst(base.inst)
        end
        if best ~= nil and self.inst:GetDistanceSqToInst(best) > 4 ^ 2 then
            self:ExitRoutine()
            if self.routine_target ~= best or self.routine_distance == nil or distance < self.routine_distance - 0.2 then
                self.routine_target, self.routine_distance, self.routine_moved = best, distance, GetTime()
            elseif GetTime() - self.routine_moved > 10 then
                best._pal_recovery_skip = GetTime() + 10
                if career ~= nil then career:SetStatus("blocked") end
                self.inst.components.locomotor:Stop()
                return true
            end
            if career ~= nil then career:SetStatus(need_food and "food" or "going_rest") career:Commute(0.5, false) end
            self.inst.components.locomotor:GoToPoint(best:GetPosition(), nil, true)
            return true
        end
        if best ~= nil then
            self.rest_target = best
            if career ~= nil then career:SetStatus(need_food and "eating" or (career.profile.break_left > 0 and "breaktime" or "resting")) end
        elseif career ~= nil then career:SetStatus(need_food and "no_food" or "resting",
            need_food and "请在食槽放入适口食物，或调低口粮要求" or "露天休息，缺少住所") end
    end
    self.inst.components.locomotor:Stop()
    if not need_food and self.inst.sg ~= nil and (self.inst.sg:HasStateTag("idle") or self.inst.sg.currentstate.name == "work") then
        self.inst.sg:GoToState("pal_resting")
    end
    return true
end

function PalWorker:FindThreat()
    if self:Level("guard") <= 0 or self.base == nil or not self.base:IsValid() or self.returning
        or not require("palcraft/readiness").CanPatrol(self.inst)
        or not self.inst.components.pal_sanity:CanAct() then return end
    local x, y, z = self.inst.Transform:GetWorldPosition()
    local threats = TheSim:FindEntities(x, y, z, 12, { "_combat" }, { "INLIMBO", "player", "pal_companion" })
    for _, target in ipairs(threats) do
        if (target:HasTag("hostile") or target.prefab == "perd" or target.prefab == "catcoon")
            and rules.CanFight(self.inst, target) then
            self.inst.components.combat:SetTarget(target)
            self:CancelJob("combat")
            self:ExitRoutine()
            return
        end
    end
end

function PalWorker:LeisureStep()
    local career = self.inst.components.pal_career
    local owner = self.inst.components.pal_companion:GetOwnerPlayer()
    if career == nil or owner == nil or owner.components.inventory == nil or not self.inst.components.pal_sanity:CanAct() then return false end
    local food = owner.components.inventory:GetActiveItem()
    if food == nil or food.prefab ~= career.profile.favorite or self.inst:GetDistanceSqToInst(owner) > 10 ^ 2 then return false end
    self:ExitRoutine()
    career:SetStatus("food", "闻到了喜欢的食物")
    if self.inst:GetDistanceSqToInst(owner) > 2 ^ 2 then self.inst.components.locomotor:GoToPoint(owner:GetPosition(), nil, true)
    else self.inst.components.locomotor:Stop() career:Emote("*眼睛亮了起来*", false) end
    return true
end

function PalWorker:DesertStep()
    if self.inst.components.pal_upkeep == nil or not self.inst.components.pal_upkeep.data.deserted then return false end
    if self.flee_next ~= nil and GetTime() < self.flee_next then return true end
    self.flee_next = GetTime() + 2
    local nearest, distance
    for _, player in ipairs(AllPlayers) do
        if player:IsValid() then
            local value = self.inst:GetDistanceSqToInst(player)
            if distance == nil or value < distance then nearest, distance = player, value end
        end
    end
    if nearest ~= nil and distance < 20 ^ 2 then
        local angle = (self.inst:GetAngleToPoint(nearest:GetPosition()) + 180) * DEGREES
        local point = self.inst:GetPosition()
        local offset = FindWalkableOffset(point, angle, 8, 8, true, false)
        if offset ~= nil and rules.SafeGround(point.x + offset.x, 0, point.z + offset.z) then
            self.inst.components.locomotor:GoToPoint(point + offset, nil, true)
        else self.inst.components.locomotor:Stop() end
    else self.inst.components.locomotor:Stop() end
    return true
end

function PalWorker:UpdateAura()
    local active = self.inst.components.pal_sanity:CanAct() and not self.inst.components.health:IsDead() and not self.standby
    if self.followonly or self.base == nil then active = active and self.inst.components.pal_sanity.hunger >= 30 end
    local upkeep = self.inst.components.pal_upkeep
    local supply = upkeep ~= nil and upkeep:Efficiency() or 1
    local efficiency = math.min(1, ecology.WorkMultiplier(self.inst)) * supply
    self.aura_active = false
    if not self.inst.components.pal_sanity:IsShadow() then
        local bonus = 1
        local career = self.inst.components.pal_career
        if career ~= nil and self.inst.components.pal_genetics:Has("offshift_hero") and not career:WorkWindow() then bonus = 1.2 end
        bonus = math.min(1.35, bonus * self.inst.components.pal_genetics:Multiplier("combat")
            * require("palcraft/trait_effects").Multiplier(self.inst, "combat_when"))
        self.inst.components.combat:SetDefaultDamage(self.inst.pal_species.damage * ecology.CombatMultiplier(self.inst)
            * bonus * supply * require("palcraft/readiness").CombatMultiplier(self.inst))
        if self.inst.components.planardamage ~= nil then
            self.inst.components.planardamage:SetBaseDamage(self.inst.components.pal_genetics:Has("planar") and 5 * supply or 0)
        end
    end
    if self.inst.Light ~= nil then
        local enabled = active and (TheWorld.state.isnight or TheWorld.state.isdusk)
        self.inst.Light:Enable(enabled)
        self.inst.Light:SetIntensity(0.6 * math.max(0.25, efficiency))
        self.inst.components.heater.heat = enabled and 40 * efficiency or 0
        self.aura_active = enabled
    end
    if active and self.inst.pal_species.id == "leif" and self.base ~= nil then
        local manager = TheWorld.components.farming_manager
        if manager ~= nil then
            self.aura_active = true
            local x, y, z = self.inst.Transform:GetWorldPosition()
            manager:AddSoilMoistureAtPoint(x, y, z, 2 * efficiency)
            manager:AddSoilMoistureAtPoint(x + 2, y, z, 2 * efficiency)
            manager:AddSoilMoistureAtPoint(x - 2, y, z, 2 * efficiency)
            manager:AddSoilMoistureAtPoint(x, y, z + 2, 2 * efficiency)
            manager:AddSoilMoistureAtPoint(x, y, z - 2, 2 * efficiency)
        end
    end
end

function PalWorker:Cargo()
    local inventory = self.inst.components.inventory
    if inventory == nil then return nil end
    for _, item in pairs(inventory.itemslots) do
        if item:IsValid() and item ~= self.seed_reserve then return item end
    end
end

function PalWorker:LoadCount()
    return items.InventoryCount(self.inst)
end

function PalWorker:HasRoom()
    return self:LoadCount() < require("palcraft/bond_data").Carry(self.inst)
end

function PalWorker:CanBatch()
    return self:HasRoom() and self.batch_started ~= nil and GetTime() - self.batch_started < 30
        and self.inst.components.pal_sanity.hunger >= 35
end

local function workWithLedger(terminal, worker, target, amount, chop)
    local prefab = target.prefab
    local x, _, z = target.Transform:GetWorldPosition()
    local function produced(_, event)
        local loot = event and event.loot
        if loot and loot:IsValid() then
            local count = loot.components.stackable and loot.components.stackable:StackSize() or 1
            logistics.Record(terminal, "produced", loot.prefab, count)
            if worker.components.pal_career then worker.components.pal_career:AddMetric("production", count) end
        end
    end
    target:ListenForEvent("loot_prefab_spawned", produced)
    target.components.workable:WorkedBy(worker, amount)
    if chop then forestry.AfterChop(terminal, worker, target, prefab, x, z) end
    if target:IsValid() then target:RemoveEventCallback("loot_prefab_spawned", produced) end
end

function PalWorker:Pickup(target)
    local item = target.components.inventoryitem
    local free = require("palcraft/bond_data").Carry(self.inst) - self:LoadCount()
    if free < 1 or not item or item.owner ~= nil or not item.canbepickedup or target.components.container ~= nil
        or target:HasTag("irreplaceable") or target:HasTag("pal_sphere") then return false end
    local cargo = items.TakeAmount(target, free)
    if cargo == nil then return false end
    if not self.inst.components.inventory:GiveItem(cargo) then
        if cargo:IsValid() and cargo.components.inventoryitem.owner == nil then items.Drop(cargo, self.inst) end
        return false
    end
    self.batch_started = self.batch_started or GetTime()
    return true
end

local function quantity(item)
    return item.components.stackable ~= nil and item.components.stackable:StackSize() or 1
end

function PalWorker:Unload(terminal, target)
    local cargo = self:Cargo()
    local container = target.components.container
    if cargo == nil or container == nil then return 0 end
    local count, field = quantity(cargo), false
    if container.GetNumSlots ~= nil then
        -- The destination can be dismantled, reconfigured or filled while a carrier travels.
        if terminal:StorageFor(cargo, self.inst) ~= target then return 0 end
        if logistics.IsWarehouse(target) then
            local allowed, room = logistics.Accepts(terminal, target, cargo)
            if not allowed and require("palcraft/outpost").IsDrop(terminal, self.inst, target) then
                local zone = routes.Zone(terminal, self.inst)
                if zone ~= nil then
                    allowed, room = logistics.FieldAccepts(terminal, zone.inst, target, cargo)
                    field = allowed
                end
            end
            if not allowed or room <= 0 then return 0 end
            count = math.min(room, count)
        end
    end
    local prefab = cargo.prefab
    local inventory = self.inst.components.inventory
    local parcel
    if count < quantity(cargo) then parcel = cargo.components.stackable:Get(count)
    else parcel = inventory:RemoveItem(cargo, true) end
    if not parcel then return 0 end
    if not container:GiveItem(parcel, nil, self.inst:GetPosition(), false) and parcel:IsValid() then
        count = math.max(0, count - quantity(parcel))
        if not inventory:GiveItem(parcel) and parcel:IsValid() and parcel.components.inventoryitem.owner == nil then
            items.Drop(parcel, self.inst)
        end
    end
    if count > 0 and not field then logistics.Record(terminal, "received", prefab, count) end
    self.batch_started = nil
    return count
end

function PalWorker:Complete()
    local job, base = self.job, self.base
    local target, kind = job.target, job.kind
    local terminal = base ~= nil and base:IsValid() and base.components.pal_base_terminal or nil
    local career = self.inst.components.pal_career
    local before = items.InventoryCount(self.inst)
    local transported = 0
    if kind == "plant" and terminal ~= nil then
        local seed = job.seed ~= nil and job.seed:IsValid() and self.inst.components.inventory:RemoveItem(job.seed, true) or nil
        if seed ~= nil then
            local prefab = seed.prefab
            if seed.components.farmplantable:Plant(target, self.inst) then logistics.Record(terminal, "used", prefab, 1)
            elseif seed:IsValid() then items.Drop(seed, self.inst) end
        end
    elseif kind == "harvest" or kind == "gather" then
        if target.components.pickable ~= nil and target.components.pickable:CanBePicked() then
            local harvest = target.components.pickable.product
            target.components.pickable:Pick(self.inst)
            local gained = items.InventoryCount(self.inst) - before
            if harvest and gained > 0 then logistics.Record(terminal, "produced", harvest, gained) end
            if self.inst.pal_species.id == "otter" and math.random() < 0.1 then
                local x, y, z = self.inst.Transform:GetWorldPosition()
                if TheWorld.Map:IsOceanAtPoint(x + 4, y, z) or TheWorld.Map:IsOceanAtPoint(x - 4, y, z)
                    or TheWorld.Map:IsOceanAtPoint(x, y, z + 4) or TheWorld.Map:IsOceanAtPoint(x, y, z - 4) then
                    local bonus = SpawnPrefab(math.random() < 0.5 and "kelp" or "fishmeat_small")
                    if bonus ~= nil then
                        logistics.Record(terminal, "produced", bonus.prefab, 1)
                        self.inst.components.inventory:GiveItem(bonus)
                    end
                end
            end
        end
    elseif kind == "haul" then
        local picked
        if job.outpost then picked = require("palcraft/outpost").Load(terminal, self.inst, target)
        else picked = self:Pickup(target) end
        if not picked then self:CancelJob() return end
    elseif kind == "deliver" then
        transported = terminal and self:Unload(terminal, target) or 0
        if transported <= 0 then self:CancelJob("storage_full") return end
    elseif kind == "chop" or kind == "mine" then
        if kind == "chop" then
            if terminal == nil then self:CancelJob("out_of_zone") return end
            local allowed, reason = forestry.Allowed(terminal, self.inst, target)
            if not allowed then self:CancelJob(reason or "out_of_zone") return end
        end
        if target.components.workable ~= nil and target.components.workable:CanBeWorked() then
            local tx, _, tz = target.Transform:GetWorldPosition()
            workWithLedger(terminal, self.inst, target, math.max(1, self:Level(kind)), kind == "chop")
            if kind == "chop" and self.inst.pal_species.id == "rook" and terminal ~= nil then
                local x, _, z = self.inst.Transform:GetWorldPosition()
                local dx, dz = tx - x, tz - z
                local length = math.sqrt(dx * dx + dz * dz)
                if length > 0 then
                    dx, dz = dx / length, dz / length
                    local hit = 0
                    for _, tree in ipairs(routes.Targets(terminal, routes.Zone(terminal, self.inst))) do
                        if tree:IsValid() and tree ~= target and tree:HasTag("tree") and tree.components.workable ~= nil
                            and tree.components.workable:GetWorkAction() == ACTIONS.CHOP
                            and terminal:CanReserve(tree) and forestry.Allowed(terminal, self.inst, tree) then
                            local px, _, pz = tree.Transform:GetWorldPosition()
                            local along, side = (px - x) * dx + (pz - z) * dz, math.abs((px - x) * dz - (pz - z) * dx)
                            if along > 0 and along < 8 and side < 1.5 and hit < 3 then
                                workWithLedger(terminal, self.inst, tree, tree.components.workable:GetWorkLeft(), true)
                                hit = hit + 1
                            end
                        end
                    end
                end
            end
            if kind == "chop" and forestry.Mature(target) and target.components.workable ~= nil
                and target.components.workable:GetWorkAction() == ACTIONS.CHOP and target.components.workable:CanBeWorked() then
                self.progress = 0
                return true
            end
        end
    elseif kind == "tend" then
        if target.components.farmplanttendable ~= nil then target.components.farmplanttendable:TendTo(self.inst) end
        target._pal_work_cooldown = GetTime() + 30
    elseif kind == "apiary" then
        local owner = self.inst.components.pal_companion.owner
        if target.components.harvestable ~= nil and target.components.harvestable:CanBeHarvested() then
            if not require("palcraft/economy").Spend(owner, { charcoal = 1 }, self.inst) then self:CancelJob("raw_materials") return end
            if career ~= nil then career:AddMetric("materials_consumed", 1) end
            local produced = target.components.harvestable.produce
            target.components.harvestable:Harvest(nil)
            require("palcraft/field_skills").Tick(self.inst)
            if career ~= nil then career:AddMetric("production", produced) end
        end
    elseif kind == "water" then
        local manager = TheWorld.components.farming_manager
        if manager ~= nil then
            local x, y, z = target.Transform:GetWorldPosition()
            manager:AddSoilMoistureAtPoint(x, y, z, 10)
            require("palcraft/field_skills").Tick(self.inst)
        end
        target._pal_work_cooldown = GetTime() + 30
    elseif kind == "extinguish" then
        if target.components.burnable ~= nil then target.components.burnable:Extinguish() end
        if target.components.propagator ~= nil then target.components.propagator:StopSpreading() end
    end
    if target:IsValid() and (kind == "plant" or kind == "guard") then
        target._pal_work_cooldown = GetTime() + 5
    end
    if career ~= nil then
        career:AddMetric("jobs", 1)
        if kind == "harvest" or kind == "gather" then career:AddMetric("production", math.max(0, items.InventoryCount(self.inst) - before)) end
        if kind == "deliver" then career:AddMetric("transported", transported) end
    end
    self:CancelJob()
end

function PalWorker:Step(dt)
    local job = self.job
    if job == nil then return false end
    local target = job.target
    local career = self.inst.components.pal_career
    if GetTime() > self.deadline then self:CancelJob("blocked") return false end
    if not self:CanWork() or not target:IsValid()
        or self.base == nil or not self.base:IsValid()
        or self.inst.components.combat.target ~= nil then self:CancelJob() return false end
    if job.kind == "guard" then
        local readiness = require("palcraft/readiness")
        local allowed, reason = readiness.CanPatrol(self.inst)
        if not allowed or (job.escort and readiness.Escort(self.inst) ~= job.escort) then
            self:CancelJob()
            if career and reason then career:SetStatus("resting", reason) end
            return false
        end
    end
    if career ~= nil and job.kind ~= "deliver" then
        local allowed, reason = career:JobAllowed(job.kind, target)
        if not allowed then self:CancelJob(reason) return false end
    end
    if self.inst.sg ~= nil and self.inst.sg:HasStateTag("busy") and not self.inst.sg:HasStateTag("palworking") then
        self.working = false
        if career ~= nil then career:AddMetric("wait", dt) end
        return true
    end
    if job.tree_source and not job.tree_source:IsValid() then job.tree_source = nil end
    local seed_source = job.tree_source or (job.kind == "plant" and job.seed == nil and job.source or nil)
    if seed_source ~= nil and not seed_source:IsValid() then self:CancelJob() return false end
    local point = seed_source ~= nil and seed_source:GetPosition() or job.point or target:GetPosition()
    local x, _, z = self.inst.Transform:GetWorldPosition()
    local distance = (x - point.x) ^ 2 + (z - point.z) ^ 2
    local reach = (seed_source or job.outpost or job.kind == "deliver") and 3 or 2.5
    if distance > reach ^ 2 then
        self.working = false
        if self.inst.sg.currentstate.name == "work" then self.inst.sg:GoToState("idle") end
        if self.lastdistance == nil or distance < self.lastdistance - 0.2 then
            self.lastdistance, self.lastmove = distance, GetTime()
            self.deadline = self.lastmove + tuning.JOB_TIMEOUT
        elseif GetTime() - self.lastmove > 20 then self:CancelJob("blocked") return false end
        if career ~= nil then
            local cargo = items.FirstCargo(self.inst)
            local heavy = cargo ~= nil and cargo.components.stackable ~= nil and cargo.components.stackable:StackSize() >= 10
            career:Commute(dt, heavy)
            career:SetStatus(seed_source ~= nil and "fetching" or (job.kind == "deliver" and "deliver" or "commute"),
                job.escort and "护送运输伙伴" or (job.tree_source and "出发前领取树种" or nil))
        end
        -- Reissuing GoToPoint every tick resets the engine's obstacle detour.
        local move = self.inst.components.locomotor
        local dest = job.destination
        if not dest or not move.dest or (dest.x - point.x) ^ 2 + (dest.z - point.z) ^ 2 > 1 then
            job.destination = point
            move:GoToPoint(point, nil, true)
        end
        return true
    end
    self.inst.components.locomotor:Stop()
    if job.tree_source then
        forestry.FetchSeed(self.base.components.pal_base_terminal, self.inst, job.tree_source, target)
        job.tree_source, self.lastdistance, self.lastmove = nil, nil, GetTime()
        return true
    end
    if job.escort then
        self.lastdistance, self.lastmove, self.deadline = nil, GetTime(), GetTime() + tuning.JOB_TIMEOUT
        if career then career:SetStatus("working", "护送运输伙伴") end
        return true
    end
    if career ~= nil and career.profile.adjust_left > 0 then
        self.working = false
        career:AddMetric("wait", dt)
        career:SetStatus("adjusting", require("palcraft/calendar").FormatSeconds(career.profile.adjust_left))
        return true
    end
    if career ~= nil and not career.stretched then
        career.stretched = true
        career:Emote("*伸了个懒腰，准备开工*", false)
        self.inst.sg:GoToState("pal_stretch")
        self.working = false
        return true
    end
    self.working = true
    if self.inst.sg.currentstate.name ~= "work" then self.inst.sg:GoToState("work") end
    if seed_source ~= nil then
        local seed = self.base.components.pal_base_terminal:TakeSeed(seed_source)
        if seed == nil then self:CancelJob() return false end
        self.inst.components.inventory:GiveItem(seed)
        job.seed = seed
        self.lastdistance, self.lastmove = nil, GetTime()
        return true
    end
    local mode = tuning.MODES[self:EffectiveMode()]
    local level = self:Level(job.kind == "deliver" and "haul" or job.kind)
    local speed = self.inst.components.pal_genetics:Multiplier("work")
        * (1 + math.max(0, level - 1) * 0.25)
    if career ~= nil then career:Work(job.kind, dt) speed = speed * career:Efficiency(job.kind) end
    if self.inst.components.pal_bond ~= nil then speed = speed * self.inst.components.pal_bond:WorkMultiplier() end
    local habitat = ecology.WorkMultiplier(self.inst)
    speed = math.min(tuning.WORK_SPEED_CAP, ecology.WorkCap(level), speed * math.max(1, habitat))
    local cap = mode.speed > 1 and tuning.OVERCLOCK_CAP_MULTIPLIER or 1
    speed = math.min(tuning.WORK_SPEED_CAP * cap, ecology.WorkCap(level) * cap, speed * mode.speed)
    local upkeep = self.inst.components.pal_upkeep
    local condition = math.min(1, habitat) * (upkeep ~= nil and upkeep:Efficiency() or 1)
    local unpenalized = speed
    speed = speed * condition
    if job.kind == "kindle" then
        if target.components.stewer == nil or not target.components.stewer:IsCooking() then
            self:CancelJob() return false
        end
        target.components.stewer:LongUpdate(dt * 0.5 * self:Level("kindle") / 3 * math.min(1, unpenalized) * condition)
    elseif job.kind == "smelt" then
        if not target.components.pal_furnace:Work(dt * speed, self.inst) then self:CancelJob("raw_materials") return false end
    elseif job.kind == "cool" then
        if self.cooler == nil then
            if target._pal_cooler ~= nil and target._pal_cooler ~= self.inst then self:CancelJob() return false end
            self.cooler, target._pal_cooler = target, self.inst
            if target.components.preserver == nil then
                target:AddComponent("preserver")
                self.added_preserver = true
            else self.old_preserve = target.components.preserver.perish_rate_multiplier end
        end
        local level = self:Level("cool")
        local best = level >= 3 and 0 or (level == 2 and 0.15 or 0.35)
        local upkeep = self.inst.components.pal_upkeep
        local effort = math.min(1, ecology.WorkMultiplier(self.inst)) * (upkeep ~= nil and upkeep:Efficiency() or 1)
        target.components.preserver:SetPerishRateMultiplier(best + (0.5 - best) * (1 - effort))
    elseif job.kind == "guard" then
        self:CancelJob()
        return false
    else
        self.progress = self.progress + dt * speed
        local required = career ~= nil and 2 / career:SkillMultiplier(job.kind) or 2
        if self.progress >= required then return self:Complete() == true end
    end
    return true
end

function PalWorker:ShadowStep(dt)
    if not self.inst.components.pal_sanity:IsShadow() then return false end
    local target = self.shadow_target
    if target == nil or not target:IsValid() or target.components.workable == nil
        or not target.components.workable:CanBeWorked() then
        if self.shadow_nextscan ~= nil and GetTime() < self.shadow_nextscan then return false end
        self.shadow_nextscan = GetTime() + 2
        target = nil
        local x, y, z = self.inst.Transform:GetWorldPosition()
        local nearby = TheSim:FindEntities(x, y, z, 20, nil, { "INLIMBO", "pal_companion", "player" }, { "_container", "stewer" })
        table.sort(nearby, function(a, b) return self.inst:GetDistanceSqToInst(a) < self.inst:GetDistanceSqToInst(b) end)
        for _, candidate in ipairs(nearby) do
            if candidate.components.workable ~= nil and candidate.components.workable:CanBeWorked()
                and candidate.components.workable:GetWorkAction() == ACTIONS.HAMMER
                and (candidate._pal_shadow_skipuntil or 0) <= GetTime() then
                target = candidate break
            end
        end
        self.shadow_target = target
        self.shadow_deadline = GetTime() + 20
    end
    if target == nil then return false end
    if GetTime() > (self.shadow_deadline or 0) then
        target._pal_shadow_skipuntil = GetTime() + 10
        self.shadow_target = nil
        return false
    end
    if self.inst:GetDistanceSqToInst(target) > 3 ^ 2 then
        self.inst.components.locomotor:GoToPoint(target:GetPosition(), nil, true)
    else
        self.inst.components.locomotor:Stop()
        self.shadow_progress = (self.shadow_progress or 0) + dt
        if self.shadow_progress >= 1 then
            self.shadow_progress = 0
            target.components.workable:WorkedBy(self.inst, 1)
        end
    end
    return true
end

function PalWorker:OnRemoveFromEntity() self:CancelJob() end
function PalWorker:OnSave()
    local base = self.base ~= nil and self.base:IsValid() and self.base.components.pal_base_terminal or nil
    return { followonly = self.followonly == true, standby = self.standby == true, returning = self.returning,
        base_id = base ~= nil and base.id or self.pending_base_id }
end
function PalWorker:OnLoad(data)
    if data ~= nil then
        self.followonly, self.standby = data.followonly == true, data.standby == true
        self.inst._pal_followonly:set(self.followonly)
        if not self.followonly and require("palcraft/career_data").ValidID(data.base_id) then
            self.pending_base_id = data.base_id
            self.inst:DoTaskInTime(0, function()
                if self.pending_base_id ~= data.base_id then return end
                self.pending_base_id = nil
                local base = registry.Base(data.base_id)
                local c = self.inst.components
                if base ~= nil and access.CanUse(base, c.pal_companion.owner) and not c.health:IsDead()
                    and not c.pal_sanity:IsShadow() and (c.pal_upkeep == nil or not c.pal_upkeep.data.deserted) then
                    self.base = base
                    base.components.pal_base_terminal.workers[self.inst] = true
                    if data.returning then self:ReturnHome() end
                    self:UpdateSimulation()
                elseif base == nil or not access.CanUse(base, c.pal_companion.owner) then
                    self.standby = true
                    c.pal_career:SetStatus("idle", "原基地不再可用，请重新安排")
                end
            end)
        end
    end
end
return PalWorker
