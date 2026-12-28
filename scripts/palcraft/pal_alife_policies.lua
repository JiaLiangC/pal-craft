local core = require("palcraft/pal_alife_core")
local species = require("palcraft/species")
local traits = require("palcraft/pal_traits")
local gear = require("palcraft/pal_gear")
local combat = require("palcraft/pal_combat")
local tuning = require("palcraft/tuning")
local P = { DAY = 480, HALF = 240 }
function P.RouteRate(history,day,bare)
    local samples,total = 0,0
    for _,entry in ipairs(history or {}) do
        if entry.complete and entry.day < day and entry.day >= day-3 then
            samples,total = samples+1,total+entry.received
        end
    end
    if samples == 3 then return total/3*core.EFFICIENCY_FACTOR, false end
    return math.max(0,bare or 0)*.7, true
end
local function effects(m)
    local def = gear.Gear[m.gear]
    local result = {}
    for k,v in pairs(m.modifiers or def and def.modifiers or {}) do result[k] = v end
    for key, value in pairs(m.abilities or m.traits or {}) do
        local id = type(key) == "number" and value or key
        local trait = traits.Abilities[id]
        if value and trait then
            for k,v in pairs(trait.effects) do
                if type(v) == "number" then result[k] = (result[k] or 1)*v else result[k] = v end
            end
        end
    end
    return result
end

local function lunar(w) return w.rift_lunar or w.lunar_rift or w.lunarrifts end
P.LunarActive = lunar
local function role(a) return a.role or (a.meta or {}).role end
local recipes = {
    stone = { cost={rocks=3,charcoal=1}, output="cutstone", seconds=12 },
    moon = { cost={moonglass=3,charcoal=1}, output="moonrocknugget", seconds=24 },
    ancient = { cost={thulecite_pieces=6,charcoal=1}, output="thulecite", seconds=36 },
    ley = { cost={nightmarefuel=2,livinglog=1,charcoal=4}, output="pc_ley_essence", seconds=36 },
    meatballs = { cost={smallmeat=1,berries=3}, output="meatballs", seconds=15 },
}
local function weed(target)
    return target:HasTag("weed") or (target.prefab or ""):match("^weed_") ~= nil
end

-- Repeat at completion: another player may have planted a reserved hole.
function P.FarmTarget(target, kind)
    -- A protected planting is not a harvestable resource for online or
    -- simulated jobs. Urgent non-farming work (e.g. firefighting) stays legal.
    if (kind == "gather" or kind == "harvest" or kind == "tend" or kind == "plant" or kind == "water")
        and target:HasTag("pc_garden_plant") then return false end
    local crop = target:HasTag("farm_plant")
    if kind == "gather" then return not crop and not weed(target) end
    if kind ~= "plant" and kind ~= "water" and kind ~= "tend" and kind ~= "harvest" then return true end
    if target:IsInLimbo() or weed(target) or target:HasTag("NOCLICK") then return false end
    local x, _, z = target.Transform:GetWorldPosition()
    local map = TheWorld and TheWorld.Map
    if not (map and map.GetTileAtPoint and WORLD_TILES and WORLD_TILES.FARMING_SOIL)
        or map:GetTileAtPoint(x, 0, z) ~= WORLD_TILES.FARMING_SOIL then return false end
    if kind == "plant" then
        if target.prefab ~= "farm_soil" or target:HasTag("soil_taken") or crop then return false end
        for _, other in ipairs(TheSim:FindEntities(x, 0, z, .6, nil, {"INLIMBO"})) do
            if other:HasTag("farm_plant") or weed(other) then return false end
        end
        return true
    end
    if not crop or target:HasTag("farm_plant_killjoy") or target:HasTag("rotten") or target:HasTag("withered") or target:HasTag("wilted") then return false end
    local c = target.components
    if kind == "harvest" then return c.pickable ~= nil and c.pickable:CanBePicked() end
    if kind == "tend" then return c.farmplanttendable ~= nil and target:HasTag("tendable_farmplant") end
    return TheWorld.components.farming_manager ~= nil
end

P.Stations = { smelt=true, kindle=true, plant=true, water=true, tend=true, cool=true }
local function recipe(a)
    if role(a) == "kindle" then return recipes.meatballs end
    if role(a) == "smelt" and a.recipe ~= "meatballs" then return recipes[a.recipe or "stone"] end
end
function P.EvaluateSchedule(a, w, m)
    m = m or a.meta or {}
    local d, mods = species.Get(m.species) or {}, effects(m)
    local phase = w.phase or (w.isnight and "night" or w.isdusk and "dusk" or "day")
    local night = m.nocturnal or mods.night_owl or d.ecology and d.ecology.nocturnal
        or d.activity == "all" or m.species == "spider_warrior"
    local cold = w.issnowing or w.blizzard or (w.temperature or 20) <= 0
    local hot = w.heatwave or (w.temperature or 20) >= 70
    local dual = m.species == "frostfirehound"
    local heat = dual or m.species == "firehound"
    local cool = dual or m.species == "icehound"
    a.thermal = heat and (cold or w.season == "winter") and "heat"
        or cool and (hot or w.season == "summer") and "cool" or nil
    a.acid_protected = mods.acid_immune == true
    local acid = (w.rift_shadow or w.shadow_rift or w.shadowrifts) and (w.israining or w.isacidrain)
    local storm_haul = m.species == "lightninggoat" and role(a) == "haul"
    local rest = m.spa and "spa" or "sleeping"
    if a.recovering or (m.health_percent or 1) < .35 or (m.mood or 100) < 20 then return rest end
    if cold and not (heat or cool or mods.cold_immune or m.cold_resistant)
        or hot and not (cool or heat or mods.heat_immune or m.heat_resistant)
        or (w.islightning or w.thunderstorm) and not (storm_haul or mods.thunder_fear_immune or m.lightning_resistant)
        or acid and not a.acid_protected then return "sheltering" end
    if (m.hunger or 100) < (phase == "dusk" and 65 or 20) then return "eating" end
    if phase == "night" and not night then return rest end
    if lunar(w) then
        if role(a) == "guard" and mods.faction == "shadow" then return "patrolling" end
        if role(a) == "gather" or d.rift_pickup then return "rush_harvest" end
    end
    return a.state or "working"
end

local function available(slot, n)
    return slot and (slot.count or 0) - (slot.reserve or 0) >= n
end

local function consume(slot, n)
    if not available(slot, n) then return false end
    slot.count = slot.count - n
    return true
end

local function feed(a, s, ctx, meal)
    local half = math.floor(s.time/P.HALF)
    if a.fed == half then return true end
    if ctx.feed then
        if not ctx.feed(a, meal) then return false end
    else
        local food = s.sinks and s.sinks[a.food or "pc_pal_ration"]
        if not consume(food, 1) then return false end
        if a.meta then
            a.meta.hunger = math.min(100, (a.meta.hunger or 100) + (food.hunger or tuning.HUNGER_PER_DAY/2))
            if food.aroma then a.meta.mood = math.min(100, (a.meta.mood or 0)+5) end
        end
    end
    a.fed, a.meals = half, (a.meals or 0)+1
    return true
end

function P.ProjectSchedule(a, ctx, s)
    if a.recovering and a.recovering <= s.time then a.recovering = nil end
    local w = ctx.world or ctx
    a.schedule = P.EvaluateSchedule(a, w)
    local m = a.meta or {}
    if a.schedule == "eating" and a.fed == math.floor(s.time/P.HALF) then a.schedule = a.state end
    local projected = ({ sleeping = m.bed, spa = m.spa, eating = m.feeder, sheltering = m.shelter or m.bed })[a.schedule]
    if projected then
        a.route_pos = a.route_pos or a.pos
        a.pos = projected
    elseif a.route_pos then a.pos, a.route_pos = a.route_pos, nil end
    return a.schedule
end

function P.select_schedule(a, ctx, s, dt)
    P.ProjectSchedule(a,ctx,s)
    local resting = a.schedule == "sleeping" or a.schedule == "spa"
    if ctx.rest then
        local w = ctx.world or ctx
        local night = w.phase == "night" or w.isnight
        local fraction = night and dt/(w.night_seconds or P.DAY/4) or a.schedule == "spa" and dt/P.DAY or 0
        ctx.rest(a,resting and (a.meta.spa or a.meta.bed),fraction)
    end
    if a.schedule == "eating" then
        feed(a,s,ctx,true)
        return false
    end
    if resting or a.schedule == "sheltering" then return false end
    if P.Stations[role(a)] then
        a.stationary = true
        local r = recipe(a)
        if r and not a.durations then a.durations = { working=r.seconds } end
    end
    if a.rate then a.credit = math.min(a.capacity or 40, (a.credit or 0)+a.rate*dt/P.DAY) end
    return role(a) ~= "guard"
end

local function canDeposit(slot, id, n)
    return slot and (not slot.item_id or slot.item_id == id) and (slot.count or 0)+n <= (slot.limit or math.huge)
end

local function produce(a, s, ctx, pay)
    local r, slots = recipe(a), s.sinks or {}
    if not r then return false end
    local dst = slots[a.destination or r.output]
    if not P.StorageMatches(dst, r.output) or not canDeposit(dst,r.output,1) then return false end
    for id,n in pairs(r.cost) do
        local src = slots[id]
        if not available(src,n) or src.item_id and src.item_id ~= id then return false end
    end
    if not pay() then return false end
    for id,n in pairs(r.cost) do consume(slots[id],n) end
    dst.item_id, dst.count = r.output, (dst.count or 0)+1
    local m, roll = a.meta or {}, ctx.random or math.random
    local frugal = a.frugal_recipe or m.frugal_recipe
    for _,skill in ipairs(m.skills or {}) do if skill == "frugal_recipe" then frugal = true end end
    local cooking = role(a) == "kindle"
    local chance = cooking and 0 or a.fuel_refund_chance or m.fuel_refund_chance or ctx.fuel_refund_chance or 0
    chance = math.max(chance,frugal and .2 or 0)
    if chance > 0 and roll() < chance then
        local refund = cooking and slots.berries or slots.charcoal
        refund.count = refund.count+1
    end
    if cooking and roll() < (a.aroma_chance or m.aroma_chance or ctx.aroma_chance or 0) then
        dst.aroma = true
    end
    return true
end

local function cultivate(a,s,pay)
    local farm = s.farm
    if not farm or farm.active == false or farm.tilled ~= true or farm.weed then return false end
    local kind = role(a)
    if kind == "plant" then
        local seeds = (s.sinks or {})[a.seed or "seeds"]
        if farm.crop or farm.occupied or farm.soil_taken or farm.noclick
            or not available(seeds,1) or not pay() or not consume(seeds,1) then return false end
        farm.crops_planted = (farm.crops_planted or 0)+1
        farm.occupied, farm.crop = true, true
    elseif not farm.crop then return false
    elseif kind == "water" then
        if (farm.moisture or 0) >= 100 or not pay() then return false end
        farm.moisture = math.min(100,(farm.moisture or 0)+10)
    elseif kind == "tend" then
        if farm.tended or not pay() then return false end
        farm.tended = true
    end
    return true
end

function P.StorageMatches(dst, item)
    if not dst then return false end
    if require("palcraft/logistics").IsLiveFish(item) then
        return dst.prefab == "fish_box" and dst.authorized == true
    end
    return dst.prefab ~= "fish_box"
end

-- Native ports use the same boundary decisions, with vanilla loot and
-- container operations replacing the in-memory source/sink transactions.
function P.resolve_work(a, next_id, s, ctx, elapsed)
    if a.state == "unloading" then
        if ctx.unload then return ctx.unload(a) end
        local dst = (a.to_relay and s.relays or s.sinks)[a.destination]
        if a.escrow and not P.StorageMatches(dst, a.escrow.item_id) then return false end
        return core.CommitEscrow(a,dst)
    end
    if a.state ~= "working" then return true end
    local function pay() return not (a.food or ctx.feed) or feed(a,s,ctx,false) end
    local kind = role(a)
    if P.Stations[kind] then
        if ctx.station then return ctx.station(a,(a.durations or {}).working or core.LOD1_TICK) end
        if kind == "cool" then return false end
        if kind == "smelt" or kind == "kindle" then return produce(a,s,ctx,pay) end
        return cultivate(a,s,pay)
    end
    if ctx.collect then return ctx.collect(a, pay) end
    local src = (a.from_relay and s.relays or s.sources)[a.source]
    local dst = (a.to_relay and s.relays or s.sinks)[a.destination]
    local n = a.batch or 1
    local seed = a.replant and s.sinks[a.seed or "pinecone"]
    if not src or not P.StorageMatches(dst, src.item_id) then return false end
    if kind == "fish" and not require("palcraft/logistics").IsLiveFish(src.item_id) then return false end
    if kind == "harvest" and not (src.tilled and src.crop and src.mature and not src.weed and not src.rotten) then return false end
    if kind == "gather" and (src.crop or src.weed) then return false end
    if a.escrow or not available(src,n) or not canDeposit(dst,src.item_id,n)
        or a.replant and not available(seed,1) or a.rate and a.credit < n then return false end
    if not pay() or not core.MoveToEscrow(src,a,n) then return false end
    if a.rate then a.credit = a.credit-n end
    if a.replant then
        consume(seed,1)
        s.saplings = s.saplings or {}
        s.saplings[#s.saplings+1] = { source = a.source, planted = s.time+elapsed, stage = 1 }
    end
    return true
end

local preservation = { icebox = .5, fridge = .5, saltbox = .25, brilliance = gear.Gear.pc_lunar_saddle.modifiers.perish }
local function perish(lot, dt, factor, cooled)
    local meta = lot and lot.meta
    if not meta or not meta.remaining or lot.count <= 0 then return end
    local rate = cooled and .25 or meta.rate or preservation[lot.storage] or 1
    meta.remaining = meta.remaining - dt * rate * factor * ((lot.aroma or meta.aroma) and .85 or 1)
    if meta.remaining <= 0 then lot.item_id, lot.meta = meta.spoiled or "spoiled_food", nil end
end
function P.resolve_decay(s, dt, ctx)
    local rate = ctx.perish_rate or 1
    -- Decay precedes work selection, so use this slice's weather, not the last schedule.
    local cold = {}
    for _,a in pairs(s.agents or {}) do
        if a.lod ~= 0 and role(a) == "cool" and a.destination and s.sinks
            and P.EvaluateSchedule(a,ctx.world or ctx) == "working" then
            cold[a.destination] = true
        end
    end
    for _, slots in ipairs({s.sources or {}, s.relays or {}, s.sinks or {}}) do
        for id, slot in pairs(slots) do perish(slot,dt,rate,slots == s.sinks and cold[id]) end
    end
    for _, a in pairs(s.agents or {}) do
        if a.lod ~= 0 and a.escrow then perish(a.escrow,dt,rate*(effects(a.meta or {}).perish or 1)) end
    end
    for _, v in pairs(s.veins or {}) do
        v.elapsed = (v.elapsed or 0)+dt
        while v.elapsed >= P.DAY*3 do
            v.elapsed = v.elapsed-P.DAY*3
            local essence = (s.sinks or {}).pc_ley_essence
            if v.durability <= 70 and consume(essence,1) then v.durability = v.durability+30 end
            if v.durability >= 10 then
                v.durability = v.durability-10
                local src = s.sources[v.source]
                src.count = src.count+(v.yield or 2)
            end
        end
    end
end

-- Explicit simulation only. A lunar portal and a crop are not an encounter.
-- Never send a simulated result to the host's inventory or health components.
function P.SimulateLunarDefense(s,w,event_id)
    if type(event_id) ~= "string" or event_id == "" or not lunar(w) or not s.farm
        or s.farm.active == false or s.simulated_defenses and s.simulated_defenses[event_id] then return end
    local best, power = nil, 0
    for id,a in pairs(s.agents) do
        if a.lod ~= 0 and a.schedule == "patrolling" then
            local m = a.meta
            local d, mods = species.Get(m.species) or {}, effects(m)
            local element = combat.Elements[m.element or d.element]
            local strength = d.can_fight and ((m.damage or d.damage or 0) * (element and element.strong.grass and 1.25 or 1)
                + (m.planar_damage or 0) * combat.FactionMultiplier(m.faction or mods.faction,"lunar")) or 0
            if strength > power or strength == power and tostring(id)<tostring(best) then best,power = id,strength end
        end
    end
    local threat = s.farm.threat or 22
    if not best or power < threat then return end
    local a = s.agents[best]
    local loss = math.max(1,math.ceil(5*threat/power))
    a.meta.health = math.max(1,(a.meta.health or 100)-loss)
    a.recovering = s.time+P.HALF
    a.schedule = P.EvaluateSchedule(a,w)
    local point = a.meta.spa or a.meta.bed
    if point then a.route_pos, a.pos = a.pos,point end
    s.simulated_defenses = s.simulated_defenses or {}
    s.simulated_defenses[event_id] = true
    return { id = event_id, guard = best, loss = loss, drop = "lunarplant_husk",
        pos = s.farm.pos, power = power }
end
local function treat(s,ctx)
    for _,healer in pairs(s.agents or {}) do
        local m = healer.meta
        if healer.lod ~= 0 and healer.schedule == "spa" and m and m.spa
            and (m.treat or m.species == "bee") and (healer.next_treat or 0) <= s.time then
            for _,patient in pairs(s.agents) do
                local p = patient.meta
                if patient ~= healer and patient.lod ~= 0 and patient.schedule == "spa"
                    and p and p.spa and p.spa.x == m.spa.x and p.spa.z == m.spa.z
                    and (patient.recovering or (p.health_percent or 1) < 1) then
                    local paid, actual
                    if ctx.treat then paid, actual = ctx.treat(healer,patient)
                    else paid = consume((s.sinks or {}).honey,1) end
                    if paid then
                        healer.next_treat = s.time+10
                        p.health_percent = actual or math.min(1,(p.health_percent or 1)+.15)
                        if patient.recovering then patient.recovering = math.max(s.time,patient.recovering-10) end
                    end
                    break
                end
            end
        end
    end
end
function P.resolve_event(s, dt, ctx)
    for _, tree in ipairs(s.saplings or {}) do
        tree.days = (s.time+dt-tree.planted)/P.DAY
        tree.stage = math.min(3,1+math.floor(tree.days))
    end
    treat(s,ctx)
end
function P.StepLedger(s,dt,ctx) return core.Step(s,dt,ctx,P) end
return P
