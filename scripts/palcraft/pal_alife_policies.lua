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
    if samples == 3 then return total/3*core.EFFICIENCY_FACTOR end
    return math.max(0,bare or 0)*.7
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
    local rest = m.spa and "spa" or "sleeping"
    if a.recovering or (m.health_percent or 1) < .35 or (m.mood or 100) < 20 then return rest end
    if cold and not (heat or cool or mods.cold_immune or m.cold_resistant)
        or hot and not (cool or heat or mods.heat_immune or m.heat_resistant)
        or (w.islightning or w.thunderstorm) and not (mods.thunder_fear_immune or m.lightning_resistant)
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
    return slot and slot.count - (slot.reserve or 0) >= n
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

function P.select_schedule(a, ctx, s, dt)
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
    if a.schedule == "eating" then
        feed(a,s,ctx,true)
        return false
    end
    if a.schedule == "sleeping" or a.schedule == "spa" or a.schedule == "sheltering" then return false end
    if a.rate then a.credit = math.min(a.capacity or 40, (a.credit or 0)+a.rate*dt/P.DAY) end
    return role(a) ~= "guard"
end

local function canDeposit(slot, id, n)
    return slot and (not slot.item_id or slot.item_id == id) and (slot.count or 0)+n <= (slot.limit or math.huge)
end

-- Native ports use the same boundary decisions, with vanilla loot and
-- container operations replacing the in-memory source/sink transactions.
function P.resolve_work(a, next_id, s, ctx, elapsed)
    if a.state == "unloading" then
        if ctx.unload then return ctx.unload(a) end
        local dst = (a.to_relay and s.relays or s.sinks)[a.destination]
        return core.CommitEscrow(a,dst)
    end
    if a.state ~= "working" then return true end
    local function pay() return not (a.food or ctx.feed) or feed(a,s,ctx,false) end
    if ctx.collect then return ctx.collect(a, pay) end
    local src = (a.from_relay and s.relays or s.sources)[a.source]
    local dst = (a.to_relay and s.relays or s.sinks)[a.destination]
    local n = a.batch or 1
    local seed = a.replant and s.sinks[a.seed or "pinecone"]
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

local preservation = { icebox = .5, saltbox = .25, brilliance = gear.Gear.pc_lunar_saddle.modifiers.perish }
local function perish(lot, dt, factor)
    local meta = lot and lot.meta
    if not meta or not meta.remaining or lot.count <= 0 then return end
    local rate = meta.rate or preservation[lot.storage] or 1
    meta.remaining = meta.remaining - dt * rate * factor
    if meta.remaining <= 0 then lot.item_id, lot.meta = meta.spoiled or "spoiled_food", nil end
end
function P.resolve_decay(s, dt, ctx)
    local rate = ctx.perish_rate or 1
    for _, slots in ipairs({s.sources or {}, s.relays or {}, s.sinks or {}}) do
        for _, slot in pairs(slots) do perish(slot,dt,rate) end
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

local function defend(s,w)
    if not lunar(w) or not s.farm or s.farm.defended or s.farm.active == false then return end
    local best, power = nil, 0
    for id,a in pairs(s.agents) do
        if a.lod ~= 0 and a.schedule == "patrolling" then
            local m = a.meta
            local d, mods = species.Get(m.species) or {}, effects(m)
            local element = combat.Elements[m.element or d.element]
            local strength = ((m.damage or d.damage or 0)+(mods.planar_damage or 0))
                * combat.FactionMultiplier(mods.faction,"lunar") * (element and element.strong.grass and 1.25 or 1)
            if strength > power or strength == power and tostring(id)<tostring(best) then best,power = id,strength end
        end
    end
    local threat = s.farm.threat or 22
    if not best or power < threat then return end
    local a = s.agents[best]
    local loss = math.max(1,math.ceil(5*threat/power))
    a.meta.health = math.max(1,(a.meta.health or 100)-loss)
    a.recovering, s.farm.defended = s.time+P.HALF, true
    a.schedule = P.EvaluateSchedule(a,w)
    local point = a.meta.spa or a.meta.bed
    if point then a.route_pos, a.pos = a.pos,point end
    s.events = s.events or {}
    s.events[#s.events+1] = { guard = best, loss = loss, drop = "lunarplant_husk",
        pos = s.farm.pos, power = power }
end
function P.resolve_event(s, dt, ctx)
    for _, tree in ipairs(s.saplings or {}) do
        tree.days = (s.time+dt-tree.planted)/P.DAY
        tree.stage = math.min(3,1+math.floor(tree.days))
    end
    defend(s,ctx.world or ctx)
end
function P.StepLedger(s,dt,ctx) return core.Step(s,dt,ctx,P) end
return P
