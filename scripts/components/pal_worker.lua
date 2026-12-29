local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local access = require("palcraft/access")
local items = require("palcraft/items")
local forestry = require("palcraft/forestry")
local alife = require("palcraft/pal_alife")
local progress = require("palcraft/camp_progress")
local defense = require("palcraft/defense")
local aptitude = require("palcraft/aptitude")
local slots = require("palcraft/motion_slots")
local utility = require("palcraft/utility_ai")
local navigation = require("palcraft/work_navigation")
local leases = require("palcraft/work_leases")
local forget_events = { "death", "enterlimbo", "freeze", "pal_record_applied" }

local function headingTo(move, point)
    local dest = move.dest
    if not dest then return false end
    local x, z
    if dest.GetPoint then
        local px, _, pz = dest:GetPoint()
        x, z = px, pz
    else
        x, z = dest.x, dest.z
    end
    return x and z and (point.x - x) ^ 2 + (point.z - z) ^ 2 <= .25 ^ 2
end

local PalWorker = Class(function(self, inst)
    self.inst, self.working, self.status = inst, false, "idle"
    self.followonly, self.standby = false, false
    slots.BindCargo(inst)
    local sleepfn = inst.OnEntitySleep
    inst.OnEntitySleep = function(entity)
        if sleepfn then sleepfn(entity) end
        self:ForgetDecisions()
        defense.Stop(inst)
        if not self.virtual and self.base and self.base:IsValid() then alife.Tick(self.base,0) end
        if not self.virtual then self:CancelJob() self:ExitRoutine() end
    end
    self._forget = function()
        self:ForgetDecisions()
        if not self.virtual and self.in_routine then self:ExitRoutine() end
    end
    for _, event in ipairs(forget_events) do
        inst:ListenForEvent(event, self._forget)
    end
    self._cancel = function()
        if not self.virtual and self.job then self:CancelJob(nil, true) end
    end
    inst:ListenForEvent("death", self._cancel)
    inst:ListenForEvent("freeze", self._cancel)
    inst:ListenForEvent("enterlimbo", self._cancel)
end)
function PalWorker:Level(kind)
    return aptitude.Rank(self.inst, kind)
end
function PalWorker:SetStatus(state, text, action)
    self.status, self.status_text, self.fix_action = state, text, action
    local career = self.inst.components.pal_career
    if career and career.SetStatus then career:SetStatus(state, text) end
    if state == "wood_target" then require("palcraft/pal_growth").AddXp(self.inst, 0, { type = "time", completed = true }) end
end
function PalWorker:CanTakeOrder()
    local c = self.inst.components
    if c.health and c.health:IsDead() then return false, "伙伴已倒下，请到对应世界层监工台复活" end
    if self.inst._pal_defense or c.combat and c.combat.target then return false, "先撤离战斗再安排工作" end
    return true
end
function PalWorker:CanWork()
    if self.virtual then return false end
    local c = self.inst.components
    if self.standby or self.returning or self.followonly or self.scavenge or self.pending_base_id or self.in_routine then return false end
    if self.inst.IsAsleep and self.inst:IsAsleep() then return false end
    if not self:CanTakeOrder() then return false end
    if require("palcraft/pal_growth").GetStats(self.inst).mode ~= "work" and not (self.plan and self.plan.role == "guard") then return false end
    if c.pal_sanity and (c.pal_sanity.hunger or 100) <= 0 then return false end
    if self:NeedsRecovery() then return false end
    return not (self.inst.sg and self.inst.sg:HasStateTag("frozen"))
end
function PalWorker:HasRod()
    local tool = self.work_tool
    local c = tool and tool:IsValid() and tool.components
    return c and c.fishingrod and c.finiteuses and c.finiteuses:GetUses() >= 1
        and c.inventoryitem and c.inventoryitem:GetGrandOwner() == self.inst
end
local tools = { chop = true, mine = true }
local function reach(inst, job)
    local target = job.target
    if not tools[job.kind] then return job.kind == "deliver" and target.prefab == "fish_box" and 4.5 or 3 end
    local body = inst.GetPhysicsRadius and inst:GetPhysicsRadius(.5) or .5
    local obstacle = target.GetPhysicsRadius and target:GetPhysicsRadius(0) or 0
    return math.max(1.4, body + obstacle + .35)
end

local function currentTicket(worker,job)
    return not job or not (job.production_goal or job.production_token)
        or worker.base and worker.base:IsValid()
            and require("palcraft/production_ledger").CurrentJob(worker.base.components.pal_base_terminal,job)
end

local function availableRod(base,box,prefab)
    for _, item in pairs(box.components.container.slots) do
        if (not prefab or item.prefab == prefab) and logistics.CanWithdrawItem(box,item)
            and item.components.fishingrod and item.components.finiteuses and item.components.finiteuses:GetUses() >= 1
            and logistics.Available(base,box,item.prefab) > 0 then return item end
    end
end

function PalWorker:Assign(job)
    if not currentTicket(self,job) then return false end
    if job and not require("palcraft/work_preferences").Allowed(self, job.kind) then return false end
    if job and job.kind ~= "guard" and require("palcraft/pal_growth").GetStats(self.inst).mode ~= "work" then return false end
    self:CancelJob()
    if not job or not job.target or not job.target:IsValid() then return false end
    if job.kind == "fish" then
        if not self:HasRod() then
            self.work_tool = nil
            for _, item in pairs(self.inst.components.inventory.itemslots) do
                if item.components.fishingrod and item.components.finiteuses and item.components.finiteuses:GetUses() >= 1 then self.work_tool = item break end
            end
            if not self.work_tool and self.base then
                local base = self.base.components.pal_base_terminal
                for _, box in ipairs(logistics.Warehouses(base)) do
                    local rod = availableRod(base,box)
                    if rod then
                        job.seed_source, job.seed_name = box, rod.prefab
                        break
                    end
                end
            end
            if not self.work_tool and not job.seed_source then
                if self.base then self.base.components.pal_base_terminal:ReleaseTarget(job.target, self.inst) end
                self:SetStatus("blocked", "钓竿耗尽，请在授权箱中放一根可用钓竿", "warehouse") return false
            end
        end
    end
    if job.kind == "chop" and self.base and self.base:IsValid() then
        local base = self.base.components.pal_base_terminal
        local ready, source, name = forestry.ReplantSupply(base,self.inst,job.target)
        if not ready then
            base:ReleaseTarget(job.target, self.inst)
            self:SetStatus("blocked", "没有可取的补种树种，请检查种子箱与保留量", "warehouse")
            return false
        end
        job.seed_source, job.seed_name = source, name
    end
    if not leases.Acquire(self, job, reach(self.inst, job)) then
        if self.base and self.base:IsValid() then self.base.components.pal_base_terminal:ReleaseTarget(job.target, self.inst) end
        if job.kind == "deliver" then
            self:SetStatus("blocked", "收货位暂不可用，保留货物等待卸货", "warehouse")
        else
            utility.Failed(self, job.target)
            self:SetStatus("blocked", "工作位置或取料暂不可用，稍后重试")
        end
        return false
    end
    self.job, self.progress, self.deadline = job, 0, GetTime() + 120
    self.lastmove, self.lastdistance = GetTime(), nil
    self:SetStatus("departed", "已出发干活")
    return true
end
function PalWorker:SetCooler(target)
    if self.cooler == target then return true end
    if self.cooler and self.cooler:IsValid() and self.cooler.components.preserver and self.cooler._pal_cooler == self.inst then
        self.cooler.components.preserver:SetPerishRateMultiplier(self.old_preserve or 0.5)
        self.cooler._pal_cooler = nil
    end
    self.cooler, self.old_preserve = nil, nil
    if target then
        if target._pal_cooler and target._pal_cooler ~= self.inst then return false end
        if not target.components.preserver then target:AddComponent("preserver") end
        self.cooler, self.old_preserve = target, target.components.preserver.perish_rate_multiplier
        target._pal_cooler = self.inst
        target.components.preserver:SetPerishRateMultiplier(0.25)
    end
    return true
end
function PalWorker:CancelJob(reason, recovering)
    local path, move = self._work_path, self.inst.components.locomotor
    if path and move and path.dest and path.dest == move.dest then move:Stop() end
    leases.Release(self)
    self._work_path = nil
    if self.job and not self.job.leased and self.base and self.base:IsValid() then
        self.base.components.pal_base_terminal:ReleaseTarget(self.job.target, self.inst)
    end
    self:SetCooler(nil)
    self.job, self.progress, self.working = nil, 0, false
    if reason then self:SetStatus(reason) end
    if not recovering and self.inst.sg and self.inst.sg.currentstate.name == "work" then self.inst.sg:GoToState("idle") end
end
function PalWorker:FindBase()
    if self.base and not self.base:IsValid() then defense.Release(self.inst) self:CancelJob() self.base = nil self.standby = true end
end
function PalWorker:UpdateSimulation()
    -- All companions retain the engine's normal EntitySleep behavior.
    return self.inst.IsAsleep and self.inst:IsAsleep() or false
end
function PalWorker:CanChop(target)
    if not forestry.Mature(target) then return false end
    for baseinst in registry.Bases() do
        if baseinst:IsValid() then
            local base = baseinst.components.pal_base_terminal
            if forestry.Protected(base, target) then return false end
        end
    end
    return not self.base or not self.base:IsValid() or logistics.InRange(self.base.components.pal_base_terminal, self.inst, target)
end
function PalWorker:SetStandby(value)
    if value and not alife.Detach(self.inst) then return false end
    if value then defense.Stop(self.inst) end
    self:ForgetDecisions()
    self:CancelJob() self:ExitRoutine()
    self.standby, self.quick, self.scavenge, self.returning = value == true, nil, nil, nil
    if value then self.inst.pal_combat_order = nil end
    if self.inst.components.locomotor then self.inst.components.locomotor:Stop() end
    if value and self.inst.components.combat then self.inst.components.combat:SetTarget(nil) end
    self:SetStatus(value and "idle" or "departed", value and "原地待命" or "已出发干活")
    return true
end
function PalWorker:FollowerLimit()
    return registry.FollowerLimit(self.inst.components.pal_companion.owner)
end
function PalWorker:SetFollowOnly(enabled, requested_base, requested_mode)
    local owner, destination = self.inst.components.pal_companion.owner, nil
    if enabled then
        local count = 0
        for pet in registry.Owned(owner) do
            local worker = pet.components.pal_worker
            if pet ~= self.inst and pet:IsValid() and not pet.components.health:IsDead() and worker and not worker.standby
                and (worker.followonly or not worker.base) then count = count + 1 end
        end
        if count >= self:FollowerLimit() then return false, "FOLLOWER_LIMIT" end
    else
        destination = requested_base or access.BaseFor(self.inst, owner)
        local base = destination and destination:IsValid() and destination.components.pal_base_terminal
        if not base or not base:IsMember(owner) then return false, "NO_BASE" end
        if self.inst._pal_defense and destination == self.base then return false, "BUSY" end
        local count = 0
        for pet in pairs(base.workers) do if pet ~= self.inst and pet:IsValid() and not pet.components.health:IsDead() then count = count + 1 end end
        if count >= base:WorkerLimit() then return false, "BASE_FULL" end
        if self.base ~= destination and self.inst:GetDistanceSqToInst(destination) > base.radius ^ 2 then return false, "TOO_FAR" end
    end
    if self.base then
        local ok, reason = alife.Detach(self.inst, nil, requested_mode)
        if not ok then return false, reason or "CARGO_BLOCKED" end
    end
    if enabled or self.base ~= destination then defense.Release(self.inst)
    elseif self.guard == false then self.guard = nil end
    if not enabled or self.inst.pal_combat_order and self.inst.pal_combat_order.type == "retreat" then
        self.inst.pal_combat_order = nil
        if self.inst.components.combat then self.inst.components.combat:SetTarget(nil) end
    end
    require("palcraft/pal_skills").SetPreset(self.inst, enabled and "adventure" or "camp")
    self:CancelJob() self:ExitRoutine()
    if self.base and self.base:IsValid() then self.base.components.pal_base_terminal.workers[self.inst] = nil end
    self:ForgetDecisions()
    self.base, self.followonly, self.standby = destination, enabled == true, false
    self.quick, self.scavenge, self.pending_base_id, self.returning = nil, nil, nil, nil
    if self.inst._pal_followonly then self.inst._pal_followonly:set(self.followonly) end
    if destination then destination.components.pal_base_terminal.workers[self.inst] = true end
    self.inst.components.pal_companion:RefreshOwner()
    return true
end
function PalWorker:StartScavenge()
    local useful = false
    for _, kind in ipairs({ "chop", "gather", "harvest", "haul", "plant", "mine" }) do if self:Level(kind) > 0 then useful = true end end
    if not useful then return false, "生活伙伴才能跟着拾荒" end
    local ok, reason = require("palcraft/quick").PrepareField(self.inst)
    if not ok then return false, reason end
    if not self.inst.components.container then self.inst:AddComponent("container") end
    self.inst.components.container:WidgetSetup("pc_pal_pack_" .. require("palcraft/pal_growth").GetStats(self.inst).pack)
    self.scavenge, self.quick = true, { kind = "scavenge" }
    self:SetStatus("scavenging", "跟着拾荒：主人周围10格，遇敌后退")
    return true
end
function PalWorker:Retreat(threat)
    self:CancelJob()
    if self.in_routine or self.rest_reservation then self:ExitRoutine() end
    if self.inst.components.combat then self.inst.components.combat:SetTarget(nil) end
    local player = self.inst.components.pal_companion:GetOwnerPlayer()
    if not player then return false end
    local p, t = player:GetPosition(), threat and threat:GetPosition()
    local dx, dz = t and p.x - t.x or 1, t and p.z - t.z or 0
    local length = math.max(0.1, math.sqrt(dx * dx + dz * dz))
    local point = Vector3(p.x + dx / length * 4, p.y, p.z + dz / length * 4)
    if require("palcraft/rules").SafeGround(point.x, point.y, point.z) then self.inst.components.locomotor:GoToPoint(point, nil, true) end
    self.retreat_until = GetTime() + 3
    return true
end
function PalWorker:ReturnHome()
    if not self.base or not self.base:IsValid() then return false, "请先加入营地" end
    if not alife.Detach(self.inst) then return false,"CARGO_BLOCKED" end
    defense.Stop(self.inst)
    self:ExitRoutine()
    self:CancelJob() self.returning, self.standby = true, false
    return true
end
function PalWorker:HoldStep()
    if self.returning and self.base and self.base:IsValid() and self.inst:GetDistanceSqToInst(self.base) > 3 ^ 2 then
        self.inst.components.locomotor:GoToPoint(self.base:GetPosition(), nil, true)
    else self.returning, self.standby = nil, true self.inst.components.locomotor:Stop() end
    return true
end
function PalWorker:NightRestDue()
    if self.inst.components.pal_genetics:Has("night_owl") then return false end
    local nocturnal = self.inst.pal_species and self.inst.pal_species.ecology and self.inst.pal_species.ecology.nocturnal
    return not self.followonly and not nocturnal and (TheWorld.state.isdusk or TheWorld.state.isnight)
end
function PalWorker:NeedsRecovery()
    if self.inst._pal_defense or self.inst.components.health:IsDead() or self.standby then return false end
    local needs = self.inst.components.pal_sanity
    return self.rest_requested or needs and (needs.hunger or 100) < 20
        or self.base and not self.followonly and self.inst.components.health:GetPercent() < .3
        or self:NightRestDue()
end
function PalWorker:RequestRest()
    local ok, reason = self:CanTakeOrder()
    if not ok then return false, reason end
    if not alife.Detach(self.inst) then return false,"CARGO_BLOCKED" end
    self:ForgetDecisions()
    self:CancelJob() self.rest_requested, self.standby = true, false
    return true, "已安排回窝吃饭休息，恢复后继续工作"
end
function PalWorker:InterruptRest() self.rest_requested = nil self:ExitRoutine() end
function PalWorker:ClearApproach()
    local station = self.rest_reservation
    local rest = station and station:IsValid() and station.components.pal_rest
    if rest then rest:CancelReservation(self.inst) end
    local move = self.inst.components.locomotor
    if move and self.recovery_dest and move.dest == self.recovery_dest and not self.virtual then
        move:Stop()
    end
    self.recovery_dest = nil
    self.rest_reservation, self.recovery_goal, self.recovery_distance, self.recovery_moved = nil, nil, nil, nil
end
function PalWorker:ForgetDecisions()
    self.last_bids = nil
    self:ClearApproach()
    self._failed_paths, self.decision, self.invite_until = nil, nil, nil
end
function PalWorker:ExitRoutine()
    self:ClearApproach()
    local rest = self.rest_target and self.rest_target:IsValid() and self.rest_target.components.pal_rest
    if rest then rest:Release(self.inst) end
    if self.in_routine and (self.status == "resting" or self.status == "blocked" and self.fix_action == "facilities") then
        local career = self.inst.components.pal_career
        if career then career.status_until = nil end
        self:SetStatus(self.followonly and "follow" or "idle")
    end
    self.in_routine, self.rest_target, self.inst._pal_sleeping = nil, nil, nil
    local needs = self.inst.components.pal_sanity
    if needs then needs.sleeping = false end
    if self.inst.sg and self.inst.sg.currentstate.name == "pal_resting" then self.inst.sg:GoToState("idle") end
end
function PalWorker:RecoveryStep(station, purpose)
    local pet, c = self.inst, self.inst.components
    if self.virtual then return false end
    if not purpose then
        -- The offscreen handoff can request immediate recovery before the next brain tick.
        if not self:NeedsRecovery() then self:ExitRoutine() return false end
        station = utility.Recovery(self)
    end
    local needs = c.pal_sanity
    if purpose and self.rest_requested and needs.hunger >= 70 and needs.mood >= 75 and c.health:GetPercent() >= .5 then
        self.rest_requested = nil
        if not self:NeedsRecovery() then self:ExitRoutine() return false end
    end
    if (self.recovery_goal and self.recovery_goal ~= station)
        or (self.rest_target and self.rest_target ~= station) then
        self:ExitRoutine()
    end
    if not station then
        if self.job or self.working then self:CancelJob() end
        self.in_routine = true
        c.locomotor:Stop()
        self:SetStatus("blocked", "请在营地补充食槽和空窝", "facilities")
        return true
    end
    if not utility.StationAllowed(self, station) then self:ExitRoutine() return false end
    local rest, feeder = station.components.pal_rest, station.components.pal_feeder
    local dist = pet:GetDistanceSqToInst(station)
    if self.rest_target and dist > 3 ^ 2 then self:ExitRoutine() end
    if (rest and not rest:Reserve(pet)) or (not rest and not (feeder and feeder:HasFoodFor(pet))) then
        self:ExitRoutine()
        return false
    end
    if self.job or self.working then self:CancelJob() end
    self.in_routine, self.recovery_goal = true, station
    if dist > 3 ^ 2 then
        if not self.recovery_distance or dist < self.recovery_distance - .2 then
            self.recovery_distance, self.recovery_moved = dist, GetTime()
        elseif GetTime() - self.recovery_moved >= utility.STALL then
            utility.Failed(self, station)
            self:ExitRoutine()
            c.locomotor:Stop()
            return false
        end
        local point = station:GetPosition()
        if not headingTo(c.locomotor, point) then
            c.locomotor:GoToPoint(point, nil, true)
            self.recovery_dest = c.locomotor.dest
        end
        return true
    end
    self.recovery_distance, self.recovery_moved, self.recovery_dest = nil, nil, nil
    c.locomotor:Stop()
    if rest then
        if self.rest_target ~= station then
            if not rest:Claim(pet) then self:ExitRoutine() return false end
            self.rest_target = station
        end
        if pet.sg and pet.sg.currentstate.name ~= "pal_resting" then pet.sg:GoToState("pal_resting") end
        self:SetStatus("resting", rest.spa and "温泉休养" or "窝里休息，暂停饥饿掉血")
    else
        -- The feeder owns consumption and inventory accounting.
        self:SetStatus("resting", "在食槽等候进食")
    end
    return true
end
function PalWorker:FindThreat()
    if self.standby or self.inst._pal_defense or not (self.scavenge or self.followonly) or self.inst.components.health:IsDead() then return end
    local x, y, z = self.inst.Transform:GetWorldPosition()
    for _, target in ipairs(TheSim:FindEntities(x, y, z, 12, { "_combat" }, { "INLIMBO", "player", "pal_companion" })) do
        if self.scavenge and target:HasTag("hostile") then self:Retreat(target) return end
        if self.followonly and self:Level("guard") > 0 and target.components.combat and target.components.combat.target == self.inst.components.pal_companion:GetOwnerPlayer() then
            self.inst.components.pal_companion:Assist(target) return
        end
    end
end
function PalWorker:MayInvite()
    if self.invite_until and GetTime() < self.invite_until then return true end
    local society = TheWorld.components.pal_society
    local genes = self.inst.components.pal_genetics
    local owner = self.inst.components.pal_companion.owner
    local baseid = self.base and self.base:IsValid() and self.base.components.pal_base_terminal.id or owner
    return society and genes and genes.id and society:MayInvite(baseid, owner, genes.id)
end
function PalWorker:LeisureStep()
    local owner = self.inst.components.pal_companion:GetOwnerPlayer()
    if not owner or self.standby or self.inst.components.health:IsDead() or self.inst.components.combat.target
        or self.inst:GetDistanceSqToInst(owner) > 12 ^ 2 then self.invite_until = nil return false end
    if self.invite_until and GetTime() < self.invite_until then return true end
    self.invite_until = nil
    local society, record = TheWorld.components.pal_society, self.inst.components.pal_companion:GetRecord()
    if not society or not record then return false end
    local baseid = self.base and self.base:IsValid() and self.base.components.pal_base_terminal.id or record.owner
    if not society:CanInvite(baseid, record.owner, record.id) then return false end
    self.inst.components.locomotor:Stop()
    self.invite_until = GetTime() + 8
    self.inst:PushEvent("pal_daily_invitation", { owner = owner, expires = self.invite_until, nature = record.nature })
    owner:PushEvent("pal_daily_invitation", { pal = self.inst, expires = self.invite_until })
    return true
end
local empty = {}
local function cargo(self, count)
    -- Dispatch stops at the first parcel; rendering sums the same eligible stacks.
    local c = self.inst.components
    for _, item in pairs(c.inventory and c.inventory.itemslots or empty) do
        if item:IsValid() and item ~= self.work_tool then
            if not count then return item end
            count = count + logistics.Quantity(item)
        end
    end
    local id = c.pal_genetics and c.pal_genetics.id
    for _, item in pairs(id and c.container and c.container.slots or empty) do
        if item:IsValid() and item._alife_route == id then
            if not count then return item end
            count = count + logistics.Quantity(item)
        end
    end
    return count
end
function PalWorker:Cargo() return cargo(self) end
function PalWorker:CargoCount() return cargo(self, 0) end
function PalWorker:LoadCount()
    local count = items.InventoryCount(self.inst)
    return count
end
function PalWorker:Capacity()
    return require("palcraft/pal_growth").GetStats(self.inst).cargo
end
function PalWorker:HasRoom()
    if self.scavenge then
        local pack = self.inst.components.container
        for slot = 1, pack:GetNumSlots() do
            local item = pack:GetItemInSlot(slot)
            if not item or item.components.stackable and not item.components.stackable:IsFull() then return true end
        end
        return false
    end
    return self:LoadCount() < self:Capacity()
end
function PalWorker:CanPickup(target)
    local c = target and target:IsValid() and target.components
    return c and c.inventoryitem and not c.inventoryitem.owner and c.inventoryitem.canbepickedup ~= false
        and not c.container and not target:HasTag("pal_sphere") and not target:HasTag("irreplaceable")
        and not c.equippable and not target:HasTag("pal_gear") and not target:HasTag("backpack") and (target._pal_player_drop_until or 0) <= GetTime()
end
function PalWorker:Pickup(target)
    if not self:CanPickup(target) or not self:HasRoom() then return false end
    local destination = self.scavenge and self.inst.components.container or self.inst.components.inventory
    local count = self.scavenge and destination:CanAcceptCount(target, logistics.Quantity(target))
        or math.min(logistics.Quantity(target), self:Capacity() - self:LoadCount())
    if count < 1 then self:SetStatus("storage_full", "随身驮包已满，打开驮包取货", "bag") return false end
    local part = items.TakeAmount(target, count)
    if not part then return false end
    if destination:GiveItem(part) then return true end
    if part:IsValid() then items.Drop(part, self.inst) end
    return false
end
function PalWorker:StowScavenge()
    if not self.scavenge then return end
    local pack, pending = self.inst.components.container, {}
    for _, item in pairs(self.inst.components.inventory.itemslots) do if item ~= self.work_tool then pending[#pending + 1] = item end end
    for _, item in ipairs(pending) do
        local count = pack:CanAcceptCount(item, logistics.Quantity(item))
        if count > 0 then
            local part = items.TakeAmount(item, count)
            if part and not pack:GiveItem(part) then items.Drop(part, self.inst) end
        end
        if item:IsValid() and self.inst.components.inventory:GetItemSlot(item) then
            items.Drop(item, self.inst)
            self:SetStatus("storage_full", "随身驮包已满，余物留在脚下", "bag")
        end
    end
end
local function deliveryRoom(worker, base, target, cargo)
    local pet = worker.inst
    if not base or worker.base ~= base.inst or not base.inst:IsValid() or not target or not target:IsValid()
        or not base:IsMember(pet.components.pal_companion.owner) then return 0 end
    if logistics.IsLiveFish(cargo) then
        local _, _, id = base:DeliveryRoute(pet)
        if id and id ~= "" and logistics.ID(target) ~= id then return 0,nil,logistics.FISH_HINT end
        local _, room, reason = logistics.Accepts(base, target, cargo)
        return room, nil, reason
    end
    local zone, relay, id = base:DeliveryRoute(pet)
    if relay then
        if not require("palcraft/outpost").IsDrop(base, pet, target) then return 0 end
        local _, room = logistics.FieldAccepts(base, zone.inst, target, cargo)
        return room, zone
    end
    if id and id ~= "" and logistics.ID(target) ~= id then return 0 end
    local room = leases.DeliveryRoom(base, target, cargo, pet)
    return room
end
local function transferParcel(self, base, target, cargo, count, zone)
    local job, pack = self.job, self.inst.components.container
    local fromPack = pack and pack:GetItemSlot(cargo)
    local origin = fromPack and pack or self.inst.components.inventory
    local slot = fromPack or origin:GetItemSlot(cargo)
    local route = cargo._alife_route
    local part = items.DetachFrom(origin, cargo, count)
    if not part then return 0 end
    -- Removing an item raises synchronous callbacks. A revoked route must
    -- return the detached parcel, not commit it to the old destination.
    local delivered = 0
    if logistics.Quantity(part) == count and not part.components.inventoryitem.owner and self.job == job
        and leases.Valid(self, part == cargo and cargo or nil) then
        local remaining, relay = deliveryRoom(self, base, target, part)
        if relay == zone and remaining >= count then
            -- Only cargo still carried by the worker belongs to its virtual route.
            part._alife_route = nil
            if target.components.container:GiveItem(part, nil, nil, false) then return count end
            delivered = count - logistics.Quantity(part)
        end
    end
    if part:IsValid() and not part.components.inventoryitem.owner then
        local stack = cargo ~= part and cargo:IsValid() and cargo.components.stackable
        if stack and origin:GetItemSlot(cargo) and (not stack.CanStackWith or stack:CanStackWith(part)) then
            part = stack:Put(part)
        end
        if part then
            origin:GiveItem(part, slot, nil, false)
            if part:IsValid() and part.components.inventoryitem.owner == self.inst and origin:GetItemSlot(part) then
                part._alife_route = part._alife_route or route
            elseif part:IsValid() and not part.components.inventoryitem.owner then
                part._alife_route = nil
                items.Drop(part,self.inst)
            end
        end
    end
    return delivered
end
function PalWorker:Unload(base, target)
    if self._unloading or self._loading_relay or not leases.Valid(self) then return 0 end
    local cargo = self:Cargo()
    if not cargo then return 0 end
    local room, zone, reason = deliveryRoom(self, base, target, cargo)
    if room <= 0 then
        if target and logistics.IsLiveFish(cargo) then
            self:SetStatus("blocked", reason or (target.prefab == "fish_box" and logistics.FISH_FULL or logistics.FISH_HINT), "warehouse")
        end
        return 0
    end
    local lease = self._work_lease
    if lease and lease.cargo then
        if lease.job.target ~= target or lease.cargo ~= cargo or lease.amount <= 0 then return 0 end
        room = math.min(room, lease.amount)
    end
    local prefab, source = cargo.prefab, self.haul_source_id or self.inst.components.pal_genetics.id
    self._unloading = true
    local ok, count = pcall(transferParcel, self, base, target, cargo, math.min(room, logistics.Quantity(cargo)), zone)
    self._unloading = nil
    if not ok then error(count, 0) end
    if count > 0 then
        if lease and lease.cargo then lease.amount = 0 end
        if zone then require("palcraft/outpost").RecordDrop(base, self.inst, zone, target, prefab, count)
        else
            logistics.Record(base, "received", prefab, count)
            base:RecordRoute(source .. ":" .. prefab, count)
            if not self:Cargo() then self.haul_source_id = nil end
            base:MarkActivity("delivered", base.inst, self.inst)
            require("palcraft/field_skills").Cooperate(self.inst, "delivered", base.inst)
            if self.inst.pal_species.id == "catcoon" or self.inst.pal_species.id == "rabbit" then require("palcraft/field_skills").Cooperate(self.inst, "sorted", base.inst) end
        end
        if self.base == base.inst and not self.pending_release then self.route_open = true end
        slots.RefreshCargo(self.inst)
        if not self.virtual and self.base == base.inst then alife.RecordOnlineStep(base,self.inst,true) end
    end
    return count
end
function PalWorker:NoteActivity(kind, anchor)
    self.activity_serial = (self.activity_serial or 0) + 1
    self.last_activity = { kind = kind, site = anchor.GUID, time = GetTime(), serial = self.activity_serial }
end
local function workLoot(worker, target, amount)
    local dropper, captured = target.components.lootdropper, {}
    local tool = target.components.workable
    local before = tool.GetWorkLeft and tool:GetWorkLeft()
    local original = dropper and dropper.SpawnLootPrefab
    if original then dropper.SpawnLootPrefab = function(component, ...)
        local item = original(component, ...)
        if item then captured[#captured + 1] = item end
        return item
    end end
    local ok, failure = pcall(tool.WorkedBy, tool, worker.inst, amount)
    if dropper then dropper.SpawnLootPrefab = original end
    for _, item in ipairs(captured) do
        if item:IsValid() and (not worker.alife_harvest or item.prefab == worker.alife_harvest.prefab) then
            local cargo
            for _, other in pairs(worker.inst.components.inventory.itemslots) do
                if other.prefab == item.prefab then cargo = other break end
            end
            if cargo and cargo.prefab == item.prefab and cargo.components.stackable and worker.alife_harvest then
                cargo.components.stackable:Put(item)
            else worker:Pickup(item) end
        end
    end
    if not ok then worker:SetStatus("blocked", tostring(failure), "work_plan") end
    -- Native work multipliers can reduce a successful call to zero work.
    return ok and (not before or not target:IsValid() or target:HasTag("stump")
        or target.components.workable ~= tool or tool:GetWorkLeft() < before)
end

local single = { gather = true, harvest = true, plant = true, tend = true, water = true, haul = true, deliver = true, fish = true }
local function units(kind) return kind == "fish" and 8 or 2 end

local function timedJob(job)
    return job and (tools[job.kind] or single[job.kind])
end

local function jobSpeed(worker, job)
    local base = worker.base and worker.base:IsValid() and worker.base.components.pal_base_terminal
    local growth = require("palcraft/pal_growth")
    local stats = growth.GetStats(worker.inst, job.kind)
    local bonus = base and (job.kind == "deliver" or job.outpost)
        and require("palcraft/pal_district").GetBonus(base, "loading_speed") or 0
    return growth.WorkSpeed(stats, 1 + bonus), stats.mode
end

local function workable(job)
    local target = job.target
    if not target:IsValid() or target:IsInLimbo() or target:IsAsleep() then return end
    local tool = target.components.workable
    local action = job.kind == "chop" and ACTIONS.CHOP or ACTIONS.MINE
    if tool and tool:CanBeWorked() and tool:GetWorkAction() == action then return tool end
end

-- State memory belongs to this one swing. Nothing is queued outside the
-- graph, persisted to saves, or carried into an A-Life proxy.
function PalWorker:BeginSwing(mem)
    local job = self.job
    if not timedJob(job) then return end
    if not leases.Valid(self) or not leases.InPosition(self) then return false end
    local target = job.target
    if job.seed_source or job.alife_path or self.virtual or not target:IsValid() or target:IsInLimbo()
        or self.inst:GetDistanceSqToInst(target) > reach(self.inst, job) ^ 2 then return false end
    local tool = tools[job.kind] and workable(job)
    if tools[job.kind] and not tool then return false end
    local speed, mode = jobSpeed(self, job)
    if mode ~= "work" then return false end
    mem.single = single[job.kind]
    if job.kind == "fish" then mem.rod = self.work_tool end
    mem.job, mem.kind, mem.target, mem.workable = job, job.kind, target, tool
    mem.base, mem.quick, mem.plan, mem.role = self.base, self.quick, self.plan, self.plan and self.plan.role
    if not job.field and self.base and self.base:IsValid() then
        mem.claim = self.base.components.pal_base_terminal.reservations[target]
    end
    self.working = true
    return math.max(.5, units(job.kind) / speed)
end

function PalWorker:OwnsSwing(mem)
    local job = self.job
    if not currentTicket(self,job) then return false end
    if not job or job ~= mem.job or not leases.Valid(self) or not self.working or self.virtual or job.seed_source or job.alife_path
        or self.base ~= mem.base or self.base and not self.base:IsValid()
        or self.plan ~= mem.plan or self.quick ~= mem.quick or (self.plan and self.plan.role) ~= mem.role
        or job.kind ~= mem.kind or job.target ~= mem.target then return false end
    if not job.field and self.base then
        local claim = self.base.components.pal_base_terminal.reservations[job.target]
        return claim == mem.claim and (not claim or claim.pet == self.inst and claim.expires > GetTime())
    end
    return true
end

local function canStrike(worker, mem)
    local inst, job = worker.inst, worker.job
    -- An awake harvester can reach a dormant crop outside the player bubble.
    -- Complete revalidates the plot and pickability; tools still require an
    -- awake workable. Never use a crop's sleep flag as a proxy for the worker.
    if not worker:OwnsSwing(mem) or not leases.InPosition(worker) or inst:IsAsleep() or GetTime() > worker.deadline
        or not job.target:IsValid() or job.target:IsInLimbo()
        or job.target:IsAsleep() and not job.target:HasTag("farm_plant")
        or mem.workable and workable(job) ~= mem.workable
        or inst:GetDistanceSqToInst(job.target) > reach(inst, job) ^ 2 then return false end
    if (job.kind == "deliver" or job.outpost or job.kind == "plant") and not worker.base then return false end
    if job.kind == "fish" and (mem.rod ~= worker.work_tool or not worker:HasRod()) then return false end
    if job.field then
        if worker.standby or worker.returning or worker.in_routine or not worker:CanTakeOrder() then return false end
    else
        local career = inst.components.pal_career
        -- Hauling includes opportunistic pickup and delivery across work zones.
        if not worker:CanWork() or career and job.kind ~= "haul" and job.kind ~= "deliver"
            and not career:JobAllowed(job.kind, job.target) then return false end
    end
    return require("palcraft/pal_growth").GetStats(inst).mode == "work"
end

function PalWorker:SwingImpact(mem)
    local sg = self.inst.sg
    if not sg or sg.statemem ~= mem or not mem.hit or mem.applied or self.job ~= mem.job then return false end
    mem.applied = true
    if not canStrike(self, mem) then
        self:CancelJob("blocked")
        return false
    end
    return self:Complete(true)
end

local function complete(self, recovering)
    local job = self.job
    if not job or not job.target:IsValid() then self:CancelJob() return false end
    local target, kind = job.target, job.kind
    local base = self.base and self.base:IsValid() and self.base.components.pal_base_terminal
    if not leases.Valid(self) or base and not base:CanUseFacility(self.inst, target, kind) then
        self:CancelJob("blocked")
        return false
    end
    if job.field and self.quick and (kind == "haul" or kind == "gather" or kind == "chop")
        and not require("palcraft/quick").InField(self.inst, target) then
        self:CancelJob("blocked")
        return false
    end
    -- Another worker may have filled the order in transit. Manual field
    -- actions and deliveries of existing goods are not production orders.
    if not currentTicket(self,job) or job.production_goal and not job.field and not base:NeedsProduct(job.production_goal) then
        self:CancelJob("resting")
        return false
    end
    if not require("palcraft/pal_alife_policies").FarmTarget(target, kind)
        or not require("palcraft/ecology").AllowsTarget(self.inst, kind, target) then self:CancelJob("blocked") return false end
    if kind == "fish" then
        local bin, reason
        if base then bin, reason = base:FishStorage(logistics.CatchPrefab(target),nil,self.inst) end
        if not bin then
            self:CancelJob()
            self:SetStatus("blocked", reason or logistics.FISH_HINT, "warehouse")
            return false
        end
    end
    local c, completed = target.components, true
    local origin = kind == "harvest" and not self.alife_harvest and target:GetPosition()
    local before=progress.Before(base,kind,self.inst)
    local plot=base and (kind=="plant" or kind=="harvest") and progress.Plot(target)
    if kind == "tribute" then
        local delivery, crate = self.tribute_delivery, nil
        for _, item in pairs(self.inst.components.inventory.itemslots) do if item._pal_tribute and delivery and item._pal_tribute.id == delivery.id then crate = item break end end
        local player = self.inst.components.pal_companion:GetOwnerPlayer()
        completed = require("palcraft/pal_world_loop").SubmitTribute(player, crate)
        if completed then self.tribute_delivery = nil end
    elseif kind == "deliver" then completed = self:Unload(base, target) > 0
    elseif kind == "haul" then
        if job.outpost then completed = require("palcraft/outpost").Load(base, self.inst, target) else completed = self:Pickup(target) end
    elseif kind == "chop" or kind == "mine" then
        if kind == "chop" and not self:CanChop(target) then completed = false
        elseif c.workable and c.workable:CanBeWorked() then
            local x, _, z = target.Transform:GetWorldPosition()
            local prefab = target.prefab
            local amount = math.max(1, self:Level(kind))
            if kind == "chop" and self.axe_target ~= target and require("palcraft/field_skills").Has(self.inst, "timber_combo") then amount, self.axe_target = amount + 2, target end
            completed = workLoot(self, target, self.alife_harvest and self.alife_harvest.amount or amount)
            local finished = not target:IsValid() or target:HasTag("stump") or c.workable and not c.workable:CanBeWorked()
            if not self.alife_harvest and kind == "mine" and finished and require("palcraft/field_skills").Has(self.inst, "ore_scent") and math.random() < 0.15 then
                local bonus = SpawnPrefab("rocks")
                if bonus and not self.inst.components.inventory:GiveItem(bonus) then items.Drop(bonus, self.inst) end
            end
            if kind == "chop" and base and finished then
                if not self.alife_harvest and target:IsValid() and c.workable and c.workable:GetWorkAction() == ACTIONS.DIG and require("palcraft/field_skills").Has(self.inst, "timber_combo") then workLoot(self, target, c.workable:GetWorkLeft()) end
                if require("palcraft/field_skills").Replant(base, self.inst, prefab, x, z) then require("palcraft/field_skills").Cooperate(self.inst, "replant", base.inst) end
            end
            if kind == "chop" and completed and not finished then
                if self.job == job then self.progress = 0 end
                return true
            end
        else completed = false end
    elseif kind == "fish" then completed = require("palcraft/field_skills").Fish(self.inst, target, self.work_tool)
    elseif kind == "gather" or kind == "harvest" then
        completed = c.pickable ~= nil and not target:HasTag("pc_garden_plant")
            and c.pickable:CanBePicked() and c.pickable:Pick(self.inst) ~= false
    elseif kind == "plant" and base then
        completed = require("palcraft/field_skills").PlantSeed(base, self.inst, target)
    elseif kind == "tend" then if c.farmplanttendable then c.farmplanttendable:TendTo(self.inst) end
    elseif kind == "water" then
        if TheWorld.components.farming_manager then
            local x, y, z = target.Transform:GetWorldPosition()
            TheWorld.components.farming_manager:AddSoilMoistureAtPoint(x, y, z, 10)
        end
    elseif kind == "apiary" then
        completed = require("palcraft/field_skills").HarvestBee(self.inst, target)
        if completed then
            if base then base:MarkActivity("apiary", target, self.inst) end
            require("palcraft/field_skills").TendGarden(self.inst, target)
            require("palcraft/field_skills").Cooperate(self.inst, "apiary", target)
        end
    elseif kind == "extinguish" then
        completed = require("palcraft/battle_supply").Extinguish(self.inst, target)
    end
    if completed then progress.After(base,kind,self.inst,before,plot) end
    self:StowScavenge()
    if completed then
        local cargo = self:Cargo()
        if cargo and kind ~= "deliver" and kind ~= "tribute" and not self.scavenge then
            cargo._alife_route = self.inst.components.pal_genetics.id
        end
        if kind ~= "deliver" and kind ~= "haul" and kind ~= "tribute" then self.productive_role = kind end
        if kind ~= "deliver" and kind ~= "apiary" then
            require("palcraft/field_skills").Cooperate(self.inst, (kind == "plant" or kind == "tend" or kind == "harvest") and "farm" or kind,
                base and (kind == "mine" or kind == "plant" or kind == "tend" or kind == "harvest") and base.inst or target)
        end
        self.inst.components.pal_companion:AddBond("work", 2)
        local growth = logistics.Optional("pal_growth")
        if growth and growth.AddXp then growth.AddXp(self.inst, 2, "contribution") end
        require("palcraft/talents").AfterWork(self.inst, kind, target, base, origin)
        self.inst:PushEvent("pal_work_completed", { kind = kind, target = target })
    end
    if target:IsValid() then target._pal_work_cooldown = GetTime() + ((kind == "tend" or kind == "water") and 30 or 1) end
    if self.job ~= job then return completed end
    if completed or (kind == "deliver" and self.status == "blocked" and self.status_text) then
        self:CancelJob(nil, recovering)
    else self:CancelJob("blocked") end
    return completed
end
function PalWorker:Complete(recovering)
    if self._committing or self._unloading or self._loading_relay then return false end
    -- Native work and reward listeners run synchronously and may reassign us.
    local job = self.job
    self._committing = true
    local ok, completed = pcall(complete, self, recovering)
    self._committing = nil
    if not ok then
        if self.job == job then self:CancelJob("blocked") end
        error(completed, 0)
    end
    return completed
end
function PalWorker:StationStep(kind, target, dt)
    local base = self.base.components.pal_base_terminal
    if not base:CanUseFacility(self.inst, target, kind) then self:CancelJob("blocked") return false end
    local growth = require("palcraft/pal_growth")
    local stats = growth.GetStats(self.inst, kind)
    self.productive_role = kind
    if kind == "kindle" then
        local pot = target.components.stewer
        if not pot:IsCooking() and not (pot.IsDone and pot:IsDone()) and not base:NeedsProduct("meatballs") then
            self:CancelJob()
            return false
        end
        return require("palcraft/field_skills").Cook(self.inst,target,dt*stats.work)
    elseif kind == "smelt" then
        local storage = target.components.pal_storage_owner
        local furnace = target.components.pal_furnace
        if storage and (storage.reserve > 0 or storage.limit > 0) then
            local recipe = furnace:Recipe()
            local stock = target.components.container
            if not recipe or storage.limit > 0 and items.Count(stock,recipe.output) >= storage.limit then
                self:CancelJob("blocked")
                return false
            end
            -- The furnace consumes its own slots before authorized warehouse stock.
            for id,n in pairs(recipe.cost) do
                local count = items.Count(stock,id)
                if count > 0 and count-n < storage.reserve and storage.reserve > 0 then
                    self:CancelJob("blocked")
                    return false
                end
            end
        end
        local bonus = require("palcraft/pal_district").GetBonus(base,"smelt_time_reduction")
        local worked = furnace:Work(dt * growth.WorkSpeed(stats, 1 / (1 - bonus)), self.inst)
        if not worked then self:CancelJob("blocked") end
        return worked
    elseif kind == "cool" then
        if self:SetCooler(target) then return true end
        self:CancelJob()
        return false
    end
    return self:Complete()
end

function PalWorker:Step(dt)
    if self.virtual then return false end
    local job = self.job
    if not job then return false end
    if job.kind == "deliver" and self.base and self.base:IsValid() then alife.RecordOnlineStep(self.base,self.inst) end
    if job.kind ~= "guard" and require("palcraft/pal_growth").GetStats(self.inst).mode ~= "work" then self:CancelJob("mode_changed") return false end
    require("palcraft/field_skills").Tick(self.inst, true, self.inst.components.pal_companion:GetOwnerPlayer())
    if self.job ~= job then return false end
    if self.inst.IsAsleep and self.inst:IsAsleep() then self:CancelJob() return false end
    if not job.target:IsValid() or job.target:IsInLimbo() or GetTime() > self.deadline or self.inst.components.health:IsDead()
        or self.inst.components.combat.target then self:CancelJob("blocked") return false end
    if not job.field and not self:CanWork() then self:CancelJob() return false end
    if not leases.Valid(self) then self:CancelJob("blocked") return false end
    local target, move = job.seed_source or job.target, self.inst.components.locomotor
    if not target:IsValid() then self:CancelJob("blocked") return false end
    local sg = self.inst.sg
    local timed = sg and sg.SetTimeout and not job.seed_source and timedJob(job)
    if timed and job.kind == "fish" and not self:HasRod() then self:CancelJob("blocked") return false end
    if timed and tools[job.kind] and not workable(job) then self:CancelJob("blocked") return false end
    local boatDelivery = job.kind == "deliver" and target == job.target and target.prefab == "fish_box"
    local point = not timed and not boatDelivery and not job.seed_source and job.point or target:GetPosition()
    point = alife.RoutePoint(self,job,point)
    local slot = not job.alife_path and not job.seed_source and leases.Approach(self)
    if slot then point = slot end
    local here = self.inst:GetPosition()
    local distance = (here.x - point.x) ^ 2 + (here.z - point.z) ^ 2
    local range = timed and not job.alife_path and reach(self.inst, job)
        or boatDelivery and not job.alife_path and 4.5 or 3
    local arrival = slot and self._work_lease.arrival or range
    if distance > arrival ^ 2 or slot and self.inst:GetDistanceSqToInst(target) > range ^ 2 then
        if timed and sg.currentstate.name == "work" then sg:GoToState("idle") end
        if not navigation.Advancing(self, target, point, here, distance) then
            utility.Failed(self, target)
            self:CancelJob("blocked")
            return false
        end
        -- Follow can leave a valid but unrelated destination in the locomotor.
        if not headingTo(move, point) then
            move:GoToPoint(point, nil, true)
            if self._work_path then self._work_path.dest = move.dest end
            -- The native locomotor stops between half-second brain visits.
            -- Each new GoToPoint resets arrive_dist, including the return trip.
            if slot or timed and tools[job.kind] and not job.alife_path then move.arrive_dist = arrival end
        end
        return true
    end
    navigation.Arrived(self)
    if timed and sg.currentstate.name == "work" and sg.statemem.job == job then return true end
    move:Stop()
    if job.seed_source then
        local base = self.base and self.base.components.pal_base_terminal
        if job.leased and not leases.TakeSource(self) then self:CancelJob("blocked") return false end
        local source = job.seed_source
        local selected
        if base and source.components.container and currentTicket(self,job) then
            if job.kind == "fish" then selected = availableRod(base,source,job.seed_name)
            else selected = forestry.AvailableSeed(base,source,job.seed_name) end
        end
        local escrow = selected and logistics.Extract({{inst=source, component=source.components.container,
            base=base, item=selected}}, {[job.seed_name]=1})
        if not escrow or self.job ~= job or not leases.Valid(self) or not job.target:IsValid() or not currentTicket(self,job) then
            if escrow then logistics.Rollback(escrow) end
            if self.job == job then self:CancelJob("blocked") end
            return false
        end
        local seed = escrow[1] and escrow[1].item
        if not seed or not self.inst.components.inventory:GiveItem(seed)
            or self.job ~= job or not leases.Valid(self) or not job.target:IsValid()
            or not seed:IsValid() or seed.components.inventoryitem.owner ~= self.inst
            or self.base ~= base.inst or not currentTicket(self,job) or not logistics.SourceStillValid(escrow[1])
            or job.kind == "fish" and (not seed.components.finiteuses or seed.components.finiteuses:GetUses() < 1) then
            logistics.Rollback(escrow, self.inst)
            if self.job == job then self:CancelJob("blocked") end
            return false
        end
        if job.kind == "fish" then self.work_tool = seed end
        job.seed_source, self.lastdistance, self.lastmove = nil, nil, GetTime()
        return true
    end
    if sg and sg:HasStateTag("busy") and not sg:HasStateTag("palworking") then return true end
    self.working = true
    if timed then
        sg:GoToState("work")
        return true
    end
    if sg and sg.currentstate.name ~= "work" then sg:GoToState("work") end
    if job.kind == "kindle" or job.kind == "smelt" or job.kind == "cool" then
        return self:StationStep(job.kind,target,dt)
    end
    self.progress = self.progress + dt * jobSpeed(self, job)
    if self.progress >= units(job.kind) then self:Complete() end
    return true
end
function PalWorker:OnSave()
    local delivery = self.tribute_delivery
    local king = delivery and delivery.king and delivery.king:IsValid() and delivery.king
    local tool = self.work_tool and self.work_tool:IsValid() and self.work_tool
    local refs = {}
    local post = self.guard_anchor and self.guard_anchor:IsValid() and self.guard_anchor.GUID
    if post then refs[#refs + 1] = post end
    local cargo = self:Cargo()
    local marked = cargo and cargo._alife_route == self.inst.components.pal_genetics.id and cargo.GUID
    if marked then refs[#refs+1] = marked end
    if king then refs[#refs + 1] = king.GUID end
    if tool then refs[#refs + 1] = tool.GUID end
    return { version = 4, followonly = self.followonly, standby = self.standby, scavenge = self.scavenge,
        base_id = self.base and self.base:IsValid() and self.base.components.pal_base_terminal.id or self.pending_base_id,
        plan = logistics.Copy(self.plan), last_plan = logistics.Copy(self.last_plan), route_open = self.route_open,
        guard = self.guard, guard_anchor = post,
        activity_serial = self.activity_serial, productive_role = self.productive_role,
        route_cargo = marked, pending_release = self.pending_release,
        work_tool = tool and tool.GUID, tribute_delivery = king and { id = delivery.id, king = king.GUID } }, refs
end
local function restoreParcel(worker)
    local item, genes = worker._loaded_parcel, worker.inst.components.pal_genetics
    if genes and item and item:IsValid() and item.components.inventoryitem and item.components.inventoryitem.owner == worker.inst then
        item._alife_route = genes.id
        slots.RefreshCargo(worker.inst)
    end
end

function PalWorker:OnLoad(saved)
    self:ForgetDecisions()
    if not saved or saved.version ~= 4 then return end
    self.followonly, self.standby, self.scavenge = saved.followonly == true, saved.standby == true, saved.scavenge == true
    self.plan, self.last_plan, self.route_open = saved.plan, saved.last_plan, saved.route_open == true
    if not self.followonly and saved.base_id and type(saved.guard) == "boolean" then
        self.guard, self._loaded_post = saved.guard, saved.guard_anchor
    end
    self.activity_serial = saved.activity_serial or 0
    self.productive_role = saved.productive_role
    self._loaded_delivery = saved.tribute_delivery
    self._loaded_tool = saved.work_tool
    self._loaded_cargo = saved.route_cargo
    self.pending_release = saved.pending_release
    if self.scavenge then self.quick = { kind = "scavenge" } end
    self.pending_base_id = saved.base_id
    local pending = self.pending_base_id or self._loaded_cargo
    local function restoreBase()
        if not pending then return end
        pending = nil
        self.inst:RemoveEventCallback("pal_record_applied", restoreBase)
        -- LoadPostPass can precede restoration of the pet's saved identity.
        restoreParcel(self)
        self._loaded_parcel = nil
        if not self.pending_base_id then return end
        local base = registry.Base(self.pending_base_id)
        local owner = self.inst.components.pal_companion.owner
        self.pending_base_id = nil
        if base and owner and (self.pending_release or access.CanUse(base, owner)) and not self.followonly then
            self.base = base
            base.components.pal_base_terminal.workers[self.inst] = true
            alife.Rebind(base.components.pal_base_terminal, self.inst)
        end
    end
    -- The owner record also loads at time zero. Bind on validated identity,
    -- with a bounded fallback for already-applied or missing records.
    if pending then self.inst:ListenForEvent("pal_record_applied", restoreBase) end
    self.inst:DoTaskInTime(0, function()
        if pending then
            if self.inst.components.pal_companion.owner then restoreBase()
            else self.inst:DoTaskInTime(0, restoreBase) end
        end
        if self.inst._pal_followonly then self.inst._pal_followonly:set(self.followonly) end
        slots.RefreshCargo(self.inst)
    end)
end
function PalWorker:LoadPostPass(ents)
    ents = ents or empty
    if self._loaded_post then
        local post = ents[self._loaded_post]
        self.guard_anchor, self._loaded_post = post and post.entity, nil
        if not self.guard_anchor then self.guard = false end
    end
    local parcel = self._loaded_cargo and ents[self._loaded_cargo]
    self._loaded_parcel = parcel and parcel.entity
    restoreParcel(self)
    self._loaded_cargo = nil
    local saved = self._loaded_delivery
    if saved and ents[saved.king] and ents[saved.king].entity then self.tribute_delivery = { id = saved.id, king = ents[saved.king].entity } end
    self._loaded_delivery = nil
    if self._loaded_tool and ents[self._loaded_tool] then self.work_tool = ents[self._loaded_tool].entity end
    self._loaded_tool = nil
end
function PalWorker:OnRemoveFromEntity()
    self.inst:RemoveEventCallback("death", self._cancel)
    self.inst:RemoveEventCallback("freeze", self._cancel)
    self.inst:RemoveEventCallback("enterlimbo", self._cancel)
    for _, event in ipairs(forget_events) do
        self.inst:RemoveEventCallback(event, self._forget)
    end
    self:ForgetDecisions()
    slots.UnbindCargo(self.inst)
    defense.Release(self.inst)
    self:CancelJob()
    self:ExitRoutine()
end
return PalWorker
