local M = {}
local species = require("palcraft/species")
local traits = require("palcraft/traits")
local careers = require("palcraft/career_data")
local balance = require("palcraft/balance")
local calendar = require("palcraft/calendar")
local tuning = require("palcraft/tuning")
local bond = require("palcraft/bond_data")

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function M.Validate(data)
    if type(data) ~= "table" or (data.version ~= 1 and data.version ~= 2 and data.version ~= 3) or species.Get(data.species) == nil
        or not finite(data.health) or data.health <= 0 or data.health > 1
        or type(data.owner) ~= "string" or #data.owner == 0 or #data.owner > 128
        or type(data.tail) ~= "boolean" then
        return nil
    end
    local clean_traits = traits.Clean(data.traits)
    if clean_traits == nil then return nil end
    local hunger = data.hunger == nil and 100 or data.hunger
    local sanity = data.sanity == nil and 100 or data.sanity
    if not finite(hunger) or hunger < 0 or hunger > 100
        or not finite(sanity) or sanity < 0 or sanity > 100 then return nil end
    local breakdown = data.breakdown
    if breakdown ~= nil and (not finite(breakdown) or breakdown < 0 or breakdown > tuning.BREAKDOWN_TIME) then return nil end
    local strike = data.strike
    if strike ~= nil and (not finite(strike) or strike < 0 or strike > calendar.ToSeconds(0.125)) then return nil end
    local overwork = data.overwork or 0
    if not finite(overwork) or overwork < 0 or overwork > 1000
        or (data.shadow_risk ~= nil and type(data.shadow_risk) ~= "boolean") then return nil end
    local career = data.career ~= nil and careers.Clean(data.career) or nil
    if data.career ~= nil and career == nil then return nil end
    local upkeep = balance.Clean(data.upkeep)
    if upkeep == nil or upkeep.deserted then return nil end
    local saved_bond = bond.Clean(data.bond)
    if saved_bond == nil then return nil end
    if data.release_at ~= nil and (not finite(data.release_at) or data.release_at < 0) then return nil end
    return {
        version = 3,
        species = data.species,
        health = data.health,
        owner = data.owner,
        tail = data.tail,
        traits = clean_traits,
        hunger = hunger,
        sanity = sanity,
        breakdown = breakdown,
        strike = strike,
        overwork = overwork,
        shadow_risk = data.shadow_risk == true,
        career = career,
        upkeep = upkeep,
        bond = saved_bond,
        release_at = data.release_at,
    }
end

function M.Snapshot(target, userid)
    local kind = species.FromWild(target.prefab)
    if kind == nil then return nil end
    return M.Validate({
        version = 3,
        species = kind.id,
        health = target.components.health:GetPercent(),
        owner = userid,
        tail = target.hasTail ~= false,
        traits = traits.Roll(),
        career = careers.New(kind.id),
    })
end

function M.Chance(health, status, base, cap)
    health = math.max(0, math.min(1, health))
    return math.max(0, math.min(cap, base * (1 + (1 - health) * 2.5) * status))
end

return M
