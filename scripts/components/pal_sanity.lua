local tuning = require("palcraft/tuning")
local calendar = require("palcraft/calendar")
local ecology = require("palcraft/ecology")
local traits = require("palcraft/pal_traits")
local growth = require("palcraft/pal_growth")
local PalSanity = Class(function(self, inst)
    self.inst, self.hunger, self.mood = inst, 100, 100
    self.stage, self.mode = "normal", 1
    self._nightwatch = function(_, isnight)
        if not self.sleeping then return end
        if isnight then self.sleep_progress = 0
        else self:UpdateSleep(1) self.sleep_progress = nil end
    end
    self._task = inst:DoPeriodicTask(2, function() self:Tick(2) end)
end)
local function clamp(n) return math.max(0, math.min(100, n)) end
function PalSanity:Crisis()
    if self.hunger <= 0 then return "hungry" end
    if self.hunger < 30 or self.mood < 20 then return "warning" end
    return "normal"
end
function PalSanity:CanAct()
    local health = self.inst.components.health
    return not self.invalid and self.hunger > 0 and (not health or not health:IsDead())
end
function PalSanity:Sync()
    if self.inst._pal_hunger then self.inst._pal_hunger:set(math.floor(self.hunger)) end
    local field = self.inst._pal_mood
    if field then field:set(math.floor(self.mood)) end
    if self.inst._pal_state then self.inst._pal_state:set(0) end
end
function PalSanity:Calm(amount)
    self.mood = clamp(self.mood + amount)
    self:Sync()
end
local function sleepRecovery(inst, station)
    if not station or not station:IsValid() or not station.components.pal_rest or inst:GetDistanceSqToInst(station) > 25
        or not require("palcraft/access").CanShare(station, inst) then return 50 end
    if station.components.pal_rest.spa then return 75 end
    local workplace = station.components.pal_workplace
    return workplace and workplace.quality == 2 and 65 or 55
end
function PalSanity:UpdateSleep(progress)
    local previous = self.sleep_progress
    if not self.sleeping or previous == nil or progress <= previous then return end
    self.sleep_progress = math.min(1, progress)
    local c = self.inst.components
    if c.health and c.health:IsDead() or c.combat and c.combat.target or c.pal_worker and c.pal_worker.working then return end
    local amount = (math.min(1, progress) - previous) * sleepRecovery(self.inst, self.sleep_station) * traits.GetEffect(self.inst, "rest")
    self:Calm(amount)
    if c.health then c.health:DoDelta(c.health.maxhealth * amount / 100, true, "pal_sleep") end
end
function PalSanity:BeginSleep()
    if self.sleeping then return end
    require("palcraft/evolution_scene").Cancel(self.inst)
    self.sleeping = true
    local worker = self.inst.components.pal_worker
    self.sleep_station = worker and worker.rest_target
    self.sleep_progress = TheWorld.state.isnight and TheWorld.state.timeinphase or nil
    self.inst:WatchWorldState("isnight", self._nightwatch)
end
function PalSanity:EndSleep()
    if not self.sleeping then return end
    self:UpdateSleep(TheWorld.state.isnight and TheWorld.state.timeinphase or 1)
    self.inst:StopWatchingWorldState("isnight", self._nightwatch)
    self.sleeping, self.sleep_progress, self.sleep_station = nil, nil, nil
end
function PalSanity:FoodValues(item)
    if not item or not item:IsValid() then return nil, "ITEM" end
    local values = ecology.FoodValues(self.inst, item)
    if not values then return nil, "DIET" end
    if traits.GetEffect(self.inst, "iron_gut") then
        values.mood, values.health = math.max(0, values.mood), math.max(0, values.health)
    end
    return values
end
function PalSanity:Feed(item, doer, manual)
    if self.invalid then return false end
    local c = self.inst.components
    if manual and (not doer or not c.pal_companion or c.pal_companion.owner ~= doer.userid
        or self.inst:GetDistanceSqToInst(doer) > 64) then return false end
    local values = self:FoodValues(item)
    if not values or c.health and c.health:IsDead() then return false end
    local prefab = item.prefab
    local favorite = ecology.IsFavorite(self.inst.pal_species.id, prefab)
    local g = c.pal_genetics
    if g and g.career.favorite == prefab then favorite = true end
    local nourished = values.hunger > 0 and self.hunger < 100
    local aroma = item._pal_camp_aroma == true or item:HasTag("pal_camp_aroma")
    local food = require("palcraft/items").TakeOne(item)
    if not food then return false end
    food:Remove()
    self.hunger = clamp(self.hunger + values.hunger)
    self:Calm(values.mood + (favorite and 5 or 0) + (aroma and 5 or 0))
    if c.health then c.health:DoDelta(values.health, true, "pal_food") end
    if g and (favorite or aroma) then g.career.meal_day = TheWorld.state.cycles or 0 end
    if nourished and c.pal_bond then c.pal_bond:OnMeal(favorite) end
    self.inst:PushEvent("pal_fed", { food = prefab, favorite = favorite, aroma = aroma, nourished = nourished })
    self:Sync()
    return true
end
function PalSanity:Tick(dt)
    if self.invalid or self.inst:IsAsleep() then return end
    local c = self.inst.components
    if c.health and c.health:IsDead() then return end
    if self.sleeping and self.sleep_progress ~= nil then self:UpdateSleep(TheWorld.state.isnight and TheWorld.state.timeinphase or 1) end
    local stats = growth.GetStats(self.inst)
    local days = calendar.ToDays(dt)
    self.hunger = clamp(self.hunger - tuning.HUNGER_PER_DAY * stats.hunger * days)
    local working = c.pal_worker and c.pal_worker.working == true
    local change = working and -tuning.WORK_MOOD_PER_DAY * stats.mood_drain or 4
    change = change + traits.GetEffect(self.inst, "mood_regen")
    if self.hunger <= 0 and not self.sleeping then
        if c.health then c.health:DoDelta(-math.max(5, c.health.maxhealth * 0.2) * days, true, "pal_starvation") end
        change = change - 12
    end
    local ctx = ecology.Context(self.inst)
    local profile = ecology.Get(self.inst.pal_species.id)
    if profile.moonlight and ctx.fullmoon then self.hunger = clamp(self.hunger + tuning.HUNGER_PER_DAY * days) end
    if profile.heat_food and (ctx.temperature >= 50 or ctx.near_heat) then self.hunger = clamp(self.hunger + tuning.HUNGER_PER_DAY * days) end
    self.mood = clamp(self.mood + change * days)
    self:Sync()
    require("palcraft/activity_log").Needs(self.inst)
end
function PalSanity:LongUpdate(dt)
    if self.invalid or self.inst:IsAsleep() or dt <= 0 then return end
    local x, y, z = self.inst.Transform:GetWorldPosition()
    local feeders = {}
    for _, inst in ipairs(TheSim:FindEntities(x, y, z, 8, nil, { "INLIMBO" })) do
        if inst.components.pal_feeder then feeders[#feeders + 1] = inst end
    end
    -- Preserve the ordinary feed threshold during native time jumps, without
    -- letting an entire skipped day starve a pet before the feeder can run.
    while dt > 0 and not self.inst.components.health:IsDead() do
        local step = math.min(5, dt)
        self:Tick(step)
        for _, feeder in ipairs(feeders) do
            if feeder:IsValid() then feeder.components.pal_feeder:FeedNearby() end
        end
        dt = dt - step
    end
end
function PalSanity:Apply(saved)
    if type(saved) ~= "table" or type(saved.hunger) ~= "number" or saved.hunger ~= saved.hunger or saved.hunger < 0 or saved.hunger > 100
        or type(saved.mood) ~= "number" or saved.mood ~= saved.mood or saved.mood < 0 or saved.mood > 100 then self.invalid = true return false end
    self.invalid, self.hunger, self.mood = nil, saved.hunger, saved.mood
    self:Sync()
    return true
end
function PalSanity:OnSave() return { version = 4, hunger = self.hunger, mood = self.mood } end
function PalSanity:OnLoad(saved)
    if not saved or saved.version ~= 4 then self.invalid = true return end
    self:Apply(saved)
end
function PalSanity:OnRemoveFromEntity()
    if self._task then self._task:Cancel() end
    if self.sleeping then self.inst:StopWatchingWorldState("isnight", self._nightwatch) end
end
return PalSanity
