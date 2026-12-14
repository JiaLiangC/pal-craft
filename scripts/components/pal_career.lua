local catalog = require("palcraft/career_data")
local registry = require("palcraft/registry")
local items = require("palcraft/items")
local ecology = require("palcraft/ecology")
local calendar = require("palcraft/calendar")
local PalCareer = Class(function(self, inst)
    self.inst = inst
    self.profile = catalog.New(inst.pal_species.id, "migrated")
    registry.IndexCareer(inst, self.profile.id)
    self.status, self.satisfaction, self.mood = "idle", 70, "安心"
    self.task = inst:DoPeriodicTask(5, function() self:Tick(5) end)
    inst:ListenForEvent("newcombattarget", function(_, event)
        if event ~= nil and event.target ~= nil and (self.last_battle == nil or GetTime() - self.last_battle > 30) then
            self.last_battle = GetTime()
            self:AddMetric("battles", 1)
        end
    end)
end)

function PalCareer:Name()
    return self.profile.nickname
end
function PalCareer:Log(event, detail)
    self.profile.journal[#self.profile.journal + 1] = { day = TheWorld.state.cycles or 0, event = event, detail = detail }
    while #self.profile.journal > 8 do table.remove(self.profile.journal, 1) end
    require("palcraft/activity_log").Journal(self.inst, event, detail)
end
function PalCareer:AddMetric(key, amount)
    self.profile.totals[key] = math.min(1000000000, (self.profile.totals[key] or 0) + amount)
    self.profile.daily[key] = math.min(1000000000, (self.profile.daily[key] or 0) + amount)
end
function PalCareer:SetStatus(code, detail)
    if code == "no_food" or self.inst.components.pal_worker.meal_missing then
        require("palcraft/guidance").Show(self.inst.components.pal_companion:GetOwnerPlayer(), "hungry")
    end
    if self.status == "blocked" and (self.status_until or 0) > GetTime()
        and (code == "idle" or code == "no_target" or code == "raw_materials") then return end
    if code ~= self.status then require("palcraft/activity_log").Status(self, code) end
    self.status, self.detail = code, detail
    if code == "blocked" then self.status_until = GetTime() + 10 end
    if self.inst._pal_status ~= nil then self.inst._pal_status:set(code) end
end
function PalCareer:StatusText()
    return (catalog.Status[self.status] or "等待派工") .. (self.detail ~= nil and "：" .. self.detail or "")
end
function PalCareer:Apply(saved)
    if saved ~= nil then self.profile = assert(catalog.Clean(saved), "invalid Pal-Craft career") end
    if self.inst.pal_species.id == "frostfirehound" then self.profile.adjust_left = 0 end
    if (self.inst.pal_species.skills[self.profile.preferred] or 0) <= 0 then self.profile.preferred = self.inst.pal_species.primary end
    if not ecology.IsFavorite(self.inst.pal_species.id, self.profile.favorite) then self.profile.favorite = self.inst.pal_species.ecology.foods[1] end
    registry.IndexCareer(self.inst, self.profile.id)
    if self.inst._pal_identity ~= nil then self.inst._pal_identity:set(self.profile.id) end
    if self.inst._pal_nickname ~= nil then self.inst._pal_nickname:set(self.profile.nickname) end
    self:ComputeSatisfaction()
end
function PalCareer:GetData() return self.incompatible or catalog.Clean(self.profile) end
function PalCareer:GetBase()
    local base = self.inst.components.pal_worker.base
    return base ~= nil and base:IsValid() and base.components.pal_base_terminal or nil
end
function PalCareer:GetStation()
    local station = registry.Station(self.profile.station)
    local base = self:GetBase()
    if station ~= nil and base ~= nil then
        local workplace = station.components.pal_workplace
        if workplace.base == base.id and (workplace:Contains(workplace.primary, self.profile.id)
            or workplace:Contains(workplace.reserve, self.profile.id)
            or workplace:Contains(workplace.haulers or {}, self.profile.id)) then return station end
    end
    return nil
end
function PalCareer:GetHome()
    local home = registry.Station(self.profile.home)
    if home == nil then return nil end
    local workplace = home.components.pal_workplace
    local base = self:GetBase()
    if base ~= nil and workplace.base ~= base.id then return nil end
    return workplace.role == "home" and workplace:Contains(workplace.residents, self.profile.id) and home or nil
end
function PalCareer:ClearArea()
    local station = registry.Station(self.profile.station)
    if not station or not station.components.pal_workplace.configurable then return false, "未指定工作范围。" end
    station.components.pal_workplace:Unassign(self.profile.id)
    self.profile.station = nil
    self.inst.components.pal_worker:CancelJob()
    self:SetStatus("idle")
    return true, "已解除工作范围。"
end
function PalCareer:SetDuty(role, mode)
    mode = mode or "only"
    if mode ~= "auto" and mode ~= "prefer" and mode ~= "only" then return false, "无效工作方式。" end
    if mode ~= "auto" and (catalog.RoleNames[role] == nil or role == "home" or role == "deliver"
        or self.inst.components.pal_worker:Level(role) <= 0) then return false, "伙伴不具备该工种适应性。" end
    self.profile.duty_role = mode ~= "auto" and role or nil
    self.profile.duty_mode = mode
    local old = registry.Station(self.profile.station)
    local workplace = old and old.components.pal_workplace
    if workplace and workplace.configurable then
        workplace:SyncHauler(self.profile)
    else
        if workplace then workplace:Unassign(self.profile.id) end
        self.profile.station = nil
    end
    self.inst.components.pal_worker:CancelJob()
    self:SetStatus("idle")
    if mode ~= "auto" then self:Log("assigned", catalog.RoleNames[role]) end
    return true, mode == "auto" and "已恢复自动分工。" or ("已安排" .. catalog.RoleNames[role] .. (mode == "only" and "专职。" or "优先。"))
end
function PalCareer:DutySnapshot()
    local station = self:GetStation()
    local workplace = station ~= nil and station.components.pal_workplace or nil
    local job = self.inst.components.pal_worker.job
    local target = job and (job.tree_source or (job.kind == "plant" and not job.seed and job.source) or job.target) or nil
    local fixed = workplace and not workplace.configurable
    local role = fixed and workplace.role or self.profile.duty_role
    local mode = fixed and "only" or (self.profile.duty_mode or "auto")
    local label = role ~= nil and ((catalog.RoleNames[role] or role) .. (mode == "prefer" and "优先" or "专职")) or "自动分工"
    return { role = role, mode = mode, label = label, status = self:StatusText(),
        carrying = items.InventoryCount(self.inst), capacity = require("palcraft/bond_data").Carry(self.inst),
        target = target ~= nil and target:IsValid() and (STRINGS.NAMES[string.upper(target.prefab)] or target.prefab) or nil,
        task = job ~= nil and catalog.RoleNames[job.kind] or nil,
        distance = target ~= nil and target:IsValid() and math.floor(math.sqrt(self.inst:GetDistanceSqToInst(target)) / 4 * 10) / 10 or nil,
        zone_id = workplace ~= nil and workplace.configurable and workplace.id or nil,
        zone_tiles = workplace ~= nil and workplace.configurable and workplace.radius_tiles or nil }
end
function PalCareer:FoodQuality(food)
    if food:HasTag("pal_feed") then return 1 end
    if ecology.CanMaterial(self.inst.pal_species.id, food.prefab) then
        return food.prefab == "gears" and 3 or (food.prefab == "nightmarefuel" and 2 or 1)
    end
    if food:HasTag("preparedfood") then return 3 end
    if food:HasTag("dried") or food.prefab:find("cooked", 1, true) ~= nil then return 2 end
    return 1
end
function PalCareer:OnMeal(prefab, quality)
    self.profile.meal_age, self.profile.meal_quality = 0, quality
    self.profile.liked_meal = prefab == self.profile.favorite
    self:AddMetric("meals", 1)
    if prefab == self.profile.favorite then
        self:Log("meal", prefab)
        if self.inst.components.pal_sanity.stage == "normal" then
            self.inst.components.pal_sanity:Calm(3 + self.inst.components.pal_genetics:Bonus("favorite_sanity"))
        end
        self:Emote("*满足地打了个嗝*", true)
    else self:Emote("*嚼嚼*", false) end
end
function PalCareer:OnRescued()
    self:AddMetric("rescues", 1)
    self:Log("rescue")
    self:Emote("*安心地蹭了蹭你*", true)
end
function PalCareer:Emote(text, important)
    if not important and self.next_emote ~= nil and GetTime() < self.next_emote then return end
    self.next_emote = GetTime() + 30
    if self.inst.components.talker ~= nil then self.inst.components.talker:Say(text) end
end
function PalCareer:WorkWindow()
    if self.profile.shift == "night" then
        return TheWorld.state.isnight and (self.inst.pal_species.ecology.nocturnal or self.inst.components.pal_genetics:Has("perpetual"))
    end
    return not TheWorld.state.isnight and not TheWorld.state.isdusk
end
function PalCareer:DutyAvailable()
    return self:WorkWindow() and self.profile.break_left <= 0
end
function PalCareer:JobAllowed(kind, target)
    if kind ~= "deliver" and self.inst.components.pal_worker:Level(kind) <= 0 then return false, "reserved" end
    if not ecology.AllowsTarget(self.inst, kind, target) then return false, "unsuitable" end
    if kind == "extinguish" then return true end
    local role = self.profile.duty_role
    if self.profile.duty_mode == "only" and role ~= nil and kind ~= role and kind ~= "deliver"
        and not (role == "chop" and kind == "haul" and require("palcraft/forestry").IsWood(target)) then return false, "other_role" end
    local personality = self.profile.personality
    local indoor = kind == "kindle" or kind == "cool" or kind == "smelt"
    if personality == "timid" and not indoor and (TheWorld.state.israining or TheWorld.state.isnight) then
        return false, "weather"
    end
    local home = self:GetHome()
    if personality == "homebody" and home ~= nil and home:GetDistanceSqToInst(target) > 36 ^ 2 then
        return false, "home_far"
    end
    local assigned = self:GetStation()
    if assigned ~= nil then
        local workplace = assigned.components.pal_workplace
        if workplace.configurable then
            if kind ~= "guard" and kind ~= "deliver" and not workplace:Includes(target) then return false, "out_of_zone" end
        else
            if workplace.role ~= kind then return false, "other_role" end
            if assigned ~= target then return false, "reserved" end
            if not workplace:Allows(self.inst) then return false, "standby" end
        end
    end
    local workplace = target.components.pal_workplace
    if workplace ~= nil and workplace.role == kind and not workplace:Allows(self.inst) then return false, "reserved" end
    return true
end
function PalCareer:Commute(dt, heavy)
    self:AddMetric("commute", dt)
    if heavy then self:Emote("*呼……这趟真沉*", false) end
end
function PalCareer:Work(kind, dt)
    local role = kind == "deliver" and "haul" or kind
    self:AddMetric("work", dt)
    self.profile.since_break = self.profile.since_break + dt
    local previous = catalog.SkillLevel(self.profile.xp[role] or 0)
    self.profile.xp[role] = math.min(10000000, (self.profile.xp[role] or 0) + dt)
    if catalog.SkillLevel(self.profile.xp[role]) > previous then self:Log("promotion", catalog.RoleNames[role]) end
    self:SetStatus("working", catalog.RoleNames[kind])
end
function PalCareer:SkillMultiplier(kind)
    return 1 + 0.1 * catalog.SkillLevel(self.profile.xp[kind == "deliver" and "haul" or kind] or 0)
end
function PalCareer:Buddy()
    local other = registry.Pal(self.profile.buddy)
    return other ~= nil and other.components.pal_companion.owner == self.inst.components.pal_companion.owner and other or nil
end
function PalCareer:Efficiency(kind)
    local value = self:SkillMultiplier(kind) * (0.9 + self.satisfaction * 0.002)
    local genes, needs = self.inst.components.pal_genetics, self.inst.components.pal_sanity
    if genes:Has("innate_worker") and needs.hunger >= 60 then value = value * 1.3 end
    if genes:Has("pretend_stable") and needs.sanity >= 50 then value = value * 1.15 end
    if genes:Has("coworker_dependent") then value = value * ((self.nearby or 0) > 0 and 1.1 or 0.85) end
    if self.profile.liked_meal and self.profile.meal_age < calendar.ToSeconds(1) then value = value * 1.05 end
    value = value * require("palcraft/trait_effects").Multiplier(self.inst, "work_when")
    local buddy = self:Buddy()
    if buddy ~= nil and buddy.components.pal_worker.working and self.inst:GetDistanceSqToInst(buddy) <= 8 ^ 2
        and buddy.components.pal_sanity:CanAct() then value = value * 1.1 end
    return value
end
function PalCareer:ComputeSatisfaction()
    local sanity = self.inst.components.pal_sanity
    if sanity == nil then return end
    local base, home = self:GetBase(), self:GetHome()
    local nearby, clutter = 0, 0
    if base ~= nil then
        for _, item in ipairs(base.candidates) do
            if item:IsValid() and item.components.inventoryitem ~= nil and item.components.inventoryitem.owner == nil
                and self.inst:GetDistanceSqToInst(item) <= 6 ^ 2 then clutter = clutter + 1 end
        end
    end
    for other in registry.Peers(self.inst) do
        if other ~= self.inst and other:IsValid() and not other.components.health:IsDead()
            and not other.components.pal_sanity:IsShadow() and self.inst:GetDistanceSqToInst(other) <= 8 ^ 2 then nearby = nearby + 1 end
    end
    self.nearby = nearby
    local environment = 0
    local sheltered = home ~= nil and home.components.pal_workplace.quality == 2 and self.inst:GetDistanceSqToInst(home) <= 5 ^ 2
    if TheWorld.state.israining then environment = environment - (sheltered and 0 or 8) end
    local temperature = TheWorld.state.temperature or 20
    if temperature < 0 or temperature > 65 then environment = environment - 6 end
    local light = TheWorld.state.isnight and self.inst.Light == nil
    if light then
        local x, y, z = self.inst.Transform:GetWorldPosition()
        if TheSim:GetLightAtPoint(x, y, z) < 0.1 then environment = environment - 6 end
    end
    local personality = self.profile.personality
    if personality == "hardy" then environment = environment * 0.5 end
    if personality == "tidy" then environment = environment - math.min(12, clutter * 2) end
    if personality == "gregarious" then environment = environment + (nearby > 0 and 6 or -8) end
    local habitat = ecology.WorkMultiplier(self.inst)
    environment = environment + (habitat > 1 and 4 or (habitat < 1 and -6 or 0))
    local meal = self.profile.meal_age < calendar.ToSeconds(1) and self.profile.meal_quality * 3 or -5
    if self.profile.liked_meal and self.profile.meal_age < calendar.ToSeconds(1) then meal = meal + 5 end
    if personality == "foodie" and self.profile.meal_quality < 3 then meal = meal - 8 end
    if base ~= nil and self.profile.meal_quality < base.rations then meal = meal - 4 end
    local commute = self.profile.daily.commute
    local work = self.profile.daily.work
    local travel_penalty = work + commute > 30 and math.min(15, commute / (work + commute) * 20) or 0
    local job = self.inst.components.pal_worker.job
    local matching = job ~= nil and job.kind == self.profile.preferred and 5 or 0
    local housing = home ~= nil and 8 + home.components.pal_workplace.quality * 3 or 0
    self.satisfaction = math.floor(math.max(0, math.min(100, 20 + sanity.hunger * 0.25 + sanity.sanity * 0.3
        + housing + meal + environment + matching + (base ~= nil and (base.rest_policy - 1) * 3 or 0)
        - travel_penalty - (self.profile.grief > 0 and 15 or 0))))
    self.mood = self.satisfaction >= 75 and "安心" or (self.satisfaction >= 45 and "疲惫" or "不满")
    if self.inst._pal_satisfaction ~= nil then self.inst._pal_satisfaction:set(self.satisfaction) end
end
function PalCareer:Social(dt)
    local society = TheWorld.components.pal_society
    if self.profile.buddy ~= nil and society ~= nil and society.losses[self.profile.buddy] ~= nil then
        self:LostBuddy()
    end
    if self.profile.buddy ~= nil or self.profile.grief > 0 then return end
    local base = self:GetBase()
    if base == nil then return end
    for i = #self.profile.bonds, 1, -1 do
        local bond = self.profile.bonds[i]
        local other = registry.Pal(bond.id)
        if other == nil or self.inst:GetDistanceSqToInst(other) > 6 ^ 2 then
            bond.time = math.max(0, bond.time - dt)
            if bond.time <= 0 then table.remove(self.profile.bonds, i) end
        end
    end
    for other in registry.Peers(self.inst) do
        if other ~= self.inst and other:IsValid() and not other.components.health:IsDead()
            and other.components.pal_career ~= nil and other.components.pal_career.profile.buddy == nil
            and other.components.pal_career.profile.grief <= 0
            and other.components.pal_companion.owner == self.inst.components.pal_companion.owner
            and other.components.pal_worker.base == self.inst.components.pal_worker.base
            and not other.components.pal_sanity:IsShadow() and self.inst:GetDistanceSqToInst(other) <= 6 ^ 2 then
            local entry
            for _, bond in ipairs(self.profile.bonds) do if bond.id == other.components.pal_career.profile.id then entry = bond break end end
            if entry == nil and #self.profile.bonds < 3 then
                entry = { id = other.components.pal_career.profile.id, time = 0 }
                self.profile.bonds[#self.profile.bonds + 1] = entry
            end
            if entry ~= nil then
                entry.time = entry.time + dt * self.inst.components.pal_genetics:Multiplier("social")
                if entry.time >= calendar.ToSeconds(1) then
                    self.profile.buddy, other.components.pal_career.profile.buddy = entry.id, self.profile.id
                    self:Log("buddy", other.components.pal_career:Name())
                    other.components.pal_career:Log("buddy", self:Name())
                    break
                end
            end
        end
    end
end
function PalCareer:LostBuddy()
    if self.profile.buddy == nil then return end
    self.profile.buddy, self.profile.bonds, self.profile.grief = nil, {}, calendar.ToSeconds(1)
    self.inst.components.pal_sanity.sanity = math.max(0, self.inst.components.pal_sanity.sanity - 10)
    self:Log("loss")
    self:Emote("*在寻找熟悉的身影*", true)
end
function PalCareer:RecordLoss(reason, event)
    if self.loss_recorded then return end
    self.loss_recorded = true
    if self.inst.components.pal_bond ~= nil then self.inst.components.pal_bond:DropAll() end
    reason = reason or "death"
    local cause = reason == "death" and require("palcraft/activity_log").DeathCause(event) or nil
    local last = self.profile.journal[#self.profile.journal]
    if reason == "death" or last == nil or last.event ~= reason then self:Log(reason, cause) end
    local buddy = self:Buddy()
    if TheWorld.components.pal_society ~= nil then
        TheWorld.components.pal_society:RecordLoss(self.profile.id)
        TheWorld.components.pal_society:RecordDeparture(self, self.inst.components.pal_companion.owner, self.inst.pal_species.name, reason, cause)
        if reason == "death" then require("palcraft/revival").Remember(TheWorld.components.pal_society, self.inst) end
    end
    if buddy ~= nil then buddy.components.pal_career:LostBuddy() end
end
function PalCareer:Tick(dt)
    local upkeep = self.inst.components.pal_upkeep
    if upkeep ~= nil and upkeep.data.deserted then self:SetStatus("deserted") return end
    if self.incompatible ~= nil or self.inst.components.health:IsDead() or self.inst.components.pal_sanity:IsShadow() then return end
    local day = TheWorld.state.cycles or 0
    if self.profile.today ~= day then
        self.profile.today = day
        for key in pairs(self.profile.daily) do self.profile.daily[key] = 0 end
        self.stretched = nil
    end
    self.profile.meal_age = math.min(10000000, self.profile.meal_age + dt)
    self.profile.grief = math.max(0, self.profile.grief - dt)
    self.profile.adjust_left = math.max(0, self.profile.adjust_left - dt)
    if (self.status == "resting" or self.status == "breaktime") and self.inst.components.combat.target == nil then
        self.profile.break_left = math.max(0, self.profile.break_left - dt)
    end
    local base = self:GetBase()
    local station = registry.Station(self.profile.station)
    if station ~= nil and not station.components.pal_workplace.configurable
        and self.inst.components.pal_worker:Level(station.components.pal_workplace.role) <= 0 then
        station.components.pal_workplace:Unassign(self.profile.id)
        self.profile.station = nil
        self.inst.components.pal_worker:CancelJob()
    end
    if base ~= nil and self.profile.since_break >= calendar.ToSeconds(0.5) and self.profile.break_left <= 0 then
        self.profile.break_left = calendar.BreakDuration(base.rest_policy)
            + calendar.ToSeconds(self.inst.components.pal_genetics:Bonus("break_days"))
        self.profile.since_break = 0
        if self.inst.components.pal_genetics:Has("paid_break") then
            if self.inst.components.pal_sanity.stage == "normal" then self.inst.components.pal_sanity:Calm(2) end
            self:Emote("*带薪处理一下人生大事*", true)
        end
    end
    if self.status == "resting" or self.status == "offshift" or self.status == "breaktime" then self:AddMetric("rest", dt) end
    local sanity = self.inst.components.pal_sanity
    if upkeep ~= nil and upkeep.state >= 2 then self:SetStatus("strike")
    elseif upkeep ~= nil and upkeep.state == 1 then self:SetStatus("shortage")
    elseif sanity.stage == "broken" then self:SetStatus("broken")
    elseif self.inst.components.combat.target ~= nil then self:SetStatus("combat")
    elseif self:GetBase() == nil and not self.inst.components.pal_worker.recovering and not self.inst.components.pal_worker.in_routine
        and not self.inst.components.pal_worker.standby and self.inst.components.pal_worker.quick == nil then self:SetStatus("follow") end
    self:Social(dt)
    self:ComputeSatisfaction()
end
function PalCareer:OnSave() return self:GetData() end
function PalCareer:OnLoad(saved)
    if catalog.Clean(saved) ~= nil then self:Apply(saved)
    else self.incompatible = saved self:SetStatus("idle", "个人档案等待迁移，原数据已保留") end
end
function PalCareer:OnRemoveFromEntity() if self.task ~= nil then self.task:Cancel() end end
return PalCareer
