local registry = require("palcraft/registry")
local M = {}

local function terminal(base)
    if base == nil then return nil end
    return base.components ~= nil and base.components.pal_base_terminal or base
end

function M.Owner(inst)
    if inst == nil then return nil end
    if inst.userid ~= nil then return inst.userid end
    local components = inst.components or {}
    for _, name in ipairs({ "pal_companion", "pal_supply", "pal_base_terminal", "pal_nursery", "pal_storage_owner", "pal_rest" }) do
        local component = components[name]
        if component ~= nil and component.owner ~= nil then return component.owner end
    end
    local workplace = components.pal_workplace
    local base = workplace ~= nil and registry.Base(workplace.base) or nil
    return base ~= nil and base.components.pal_base_terminal.owner or nil
end

function M.CanUse(base, userid)
    local component = terminal(base)
    return type(userid) == "string" and component ~= nil
        and (component.owner == userid or (type(component.members) == "table" and component.members[userid] == true))
end

function M.BaseFor(inst, userid)
    if inst == nil or not inst:IsValid() or type(userid) ~= "string" then return nil end
    local best, distance
    for base in registry.Bases() do
        local component = base.components.pal_base_terminal
        if base:IsValid() and M.CanUse(component, userid) then
            local value = base:GetDistanceSqToInst(inst)
            if value <= component.radius ^ 2 and (distance == nil or value < distance
                or (value == distance and base.GUID < best.GUID)) then
                best, distance = base, value
            end
        end
    end
    return best
end

function M.CanShare(a, b)
    local first, second = M.Owner(a), M.Owner(b)
    if first == nil or second == nil then return false end
    if first == second then return true end
    for base in registry.Bases() do
        local component = base.components.pal_base_terminal
        if base:IsValid() and M.CanUse(component, first) and M.CanUse(component, second)
            and base:GetDistanceSqToInst(a) <= component.radius ^ 2
            and base:GetDistanceSqToInst(b) <= component.radius ^ 2 then return true end
    end
    return false
end

return M
