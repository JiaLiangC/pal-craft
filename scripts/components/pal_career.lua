local catalog = require("palcraft/career_data")
local registry = require("palcraft/registry")
local items = require("palcraft/items")
local ecology = require("palcraft/ecology")
local calendar = require("palcraft/calendar")
local PalCareer = Class(function(self, inst)
    self.inst = inst
    self.profile = catalog.New(inst.pal_species.id, "captured")
    local g = inst.components.pal_genetics
    if g then self.profile.id, self.profile.nickname, self.profile.nature = g.id, g.nickname, g.nature end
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
    if code ~= self.status or (code == "blocked" and detail ~= self.detail) then
        require("palcraft/activity_log").Status(self, code, detail)
    end
    self.status, self.detail = code, detail
    if code == "blocked" then self.status_until = GetTime() + 10 end
    if self.inst._pal_status ~= nil then self.inst._pal_status:set(code) end
end
function PalCareer:StatusText()
    if self.status == "blocked" and self.detail then return self.detail end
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
    if mode ~= "auto" and not require("palcraft/work_preferences").Allowed(self.inst.components.pal_worker, role) then
        return false, "请先解除工种禁止"
    end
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
    if not require("palcraft/activity_log").CanNotify(self.inst, false) then return end
    if not important and self.next_emote ~= nil and GetTime() < self.next_emote then return end
    self.next_emote = GetTime() + 30
    if self.inst._pc_bubble then self.inst._pc_bubble:set(text or "") end
    if self.inst.components.talker ~= nil then self.inst.components.talker:Say(text) end
end
function PalCareer:WorkWindow()
    if self.profile.shift == "night" then
        return TheWorld.state.isnight and (self.inst.pal_species.ecology.nocturnal or self.inst.components.pal_genetics:Has("night_owl"))
    end
    return not TheWorld.state.isnight and not TheWorld.state.isdusk
end
function PalCareer:DutyAvailable()
    return self:WorkWindow() and self.profile.break_left <= 0
end
function PalCareer:JobAllowed(kind, target)
    if not require("palcraft/work_preferences").Allowed(self.inst.components.pal_worker, kind) then return false, "other_role" end
    if kind ~= "deliver" and self.inst.components.pal_worker:Level(kind) <= 0 then return false, "reserved" end
    if not ecology.AllowsTarget(self.inst, kind, target) then return false, "unsuitable" end
    if kind == "extinguish" then return true end
    local role = self.profile.duty_role
    if self.profile.duty_mode == "only" and role ~= nil and kind ~= role and kind ~= "deliver"
        and not (role == "chop" and kind == "haul" and require("palcraft/forestry").IsWood(target)) then return false, "other_role" end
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
    self:SetStatus("working", catalog.RoleNames[kind])
end
function PalCareer:SkillMultiplier(kind)
    return 1
end
function PalCareer:Buddy()
    local other = registry.Pal(self.profile.buddy)
    return other ~= nil and other.components.pal_companion.owner == self.inst.components.pal_companion.owner and other or nil
end
function PalCareer:Efficiency(kind)
    return 1
end
function PalCareer:ComputeSatisfaction()
    local needs = self.inst.components.pal_sanity
    if needs then
        self.satisfaction = math.floor(needs.mood)
        self.mood = needs.mood >= 75 and "安心" or needs.mood >= 45 and "疲惫" or "想休息"
    end
end
function PalCareer:Social()
    local society = TheWorld.components.pal_society
    if self.profile.buddy and society and society.losses[self.profile.buddy] then self:LostBuddy() end
end
function PalCareer:LostBuddy()
    if self.profile.buddy == nil then return end
    self.profile.buddy, self.profile.grief = nil, calendar.ToSeconds(1)
    self.inst.components.pal_sanity:Calm(-10)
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
    if self.invalid or self.inst.components.health:IsDead() or self.inst:IsAsleep() then return end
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
    end
    if self.status == "resting" or self.status == "offshift" or self.status == "breaktime" then self:AddMetric("rest", dt) end
    local sanity = self.inst.components.pal_sanity
    if self.inst.components.combat.target ~= nil then self:SetStatus("combat")
    elseif self:GetBase() == nil and not self.inst.components.pal_worker.recovering and not self.inst.components.pal_worker.in_routine
        and not self.inst.components.pal_worker.standby and self.inst.components.pal_worker.quick == nil then self:SetStatus("follow") end
    self:Social(dt)
    self:ComputeSatisfaction()
end
function PalCareer:OnSave() return self:GetData() end
function PalCareer:OnLoad(saved)
    if catalog.Clean(saved) ~= nil then self:Apply(saved)
    else self.invalid = true end
end
function PalCareer:OnRemoveFromEntity() if self.task ~= nil then self.task:Cancel() end end
return PalCareer
