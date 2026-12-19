local logistics = require("palcraft/logistics")
local M = {}
local function finite(value) return type(value) == "number" and value == value and math.abs(value) < 100000 end
function M.ValidPoint(player, x, z, radius)
    if not player or not finite(x) or not finite(z) or radius ~= 2 and radius ~= 4 and radius ~= 6 and radius ~= 8 then return false end
    local px, _, pz = player.Transform:GetWorldPosition()
    return (px - x) ^ 2 + (pz - z) ^ 2 <= 24 ^ 2 and require("palcraft/rules").SafeGround(x, 0, z)
end
function M.Apply(player, order, target_or_pos)
    if not player or not player:IsValid() or player:HasTag("playerghost") or not player.userid then return false, "NO_PLAYER" end
    if order ~= "protect" and order ~= "hold" and order ~= "focus" and order ~= "retreat" then return false, "INVALID_ORDER" end
    if order == "hold" then
        if type(target_or_pos) ~= "table" or not M.ValidPoint(player, target_or_pos.x, target_or_pos.z, 8) then return false, "INVALID_POINT" end
    elseif order == "focus" then
        if not target_or_pos or not target_or_pos.IsValid or not target_or_pos:IsValid() or not target_or_pos.components.combat
            or target_or_pos:HasTag("player") or target_or_pos:HasTag("pal_companion") or target_or_pos:GetDistanceSqToInst(player) > 40 ^ 2 then return false, "INVALID_TARGET" end
    end
    local combat = logistics.Optional("pal_combat")
    if not combat or not combat.ApplyOrder then return false, "COMBAT_UNAVAILABLE" end
    return combat.ApplyOrder(player.userid, order, target_or_pos)
end
function M.SetScavenge(player, palid, enabled)
    local pal = require("palcraft/registry").Pal(palid)
    if not pal or pal.components.pal_companion.owner ~= player.userid or pal:GetDistanceSqToInst(player) > 6 ^ 2 then return false end
    if enabled then return pal.components.pal_worker:StartScavenge() end
    return pal.components.pal_worker:SetFollowOnly(true)
end
function M.Install(env)
    local ns = env.modname
    local json = require("json")
    env.AddModRPCHandler(ns, "PC_GARDEN", function(player, id, payload)
        if not player or type(id) ~= "string" or #id > 96 or type(payload) ~= "string" or #payload > 2048
            or (player._pc_field_next or 0) > GetTime() then return end
        player._pc_field_next = GetTime() + .25
        local ok, request = pcall(json.decode, payload)
        if not ok or type(request) ~= "table" then return end
        local _, message = require("palcraft/gardening").Start(player, require("palcraft/registry").Pal(id), request)
        if player.components.talker then player.components.talker:Say(message) end
    end)
    M.OpenGarden = function(data)
        TheFrontEnd:PushScreen(require("screens/pcgarden")(data, function(request)
            SendModRPCToServer(MOD_RPC[ns].PC_GARDEN, data.id, json.encode(request))
        end))
    end
    env.AddModRPCHandler(ns, "PC_COMBAT_ORDER", function(player, order, guid, x, z)
        if not player or type(order) ~= "string" or (player._pc_combat_order_next or 0) > GetTime() then return end
        player._pc_combat_order_next = GetTime() + 0.25
        local target = order == "hold" and { x = x, z = z } or type(guid) == "number" and Ents[guid] or nil
        local ok, reason = M.Apply(player, order, target)
        if not ok and player.components.talker then player.components.talker:Say(reason or "指令未执行") end
    end)
    env.AddModRPCHandler(ns, "PC_FIELD_ORDER", function(player, id, kind, x, z, radius)
        if not player or type(id) ~= "string" or #id > 128 or (player._pc_field_next or 0) > GetTime() then return end
        player._pc_field_next = GetTime() + 0.25
        local pet = require("palcraft/registry").Pal(id)
        if not M.ValidPoint(player, x, z, radius) then return end
        local message = require("palcraft/quick").StartAt(player, pet, kind, x, z, radius)
        if player.components.talker then player.components.talker:Say(message) end
    end)
    require("palcraft/network").PickArea = function(data)
        TheFrontEnd:PushScreen(require("screens/pcfieldpicker")(function(x, z, radius)
            SendModRPCToServer(MOD_RPC[ns].PC_FIELD_ORDER, data.id, data.area_kind or "chop", x, z, radius)
        end))
    end
    -- The HUD wheel owns the configurable key and its lifecycle.
end
return M
