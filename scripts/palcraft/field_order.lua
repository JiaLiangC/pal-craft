local M = {}
local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < 100000
end
function M.ValidPoint(player, x, z, radius)
    if not finite(x) or not finite(z) or not (radius == 2 or radius == 4 or radius == 6 or radius == 8) then return false end
    local px, _, pz = player.Transform:GetWorldPosition()
    return (px - x)^2 + (pz - z)^2 <= 24^2 and require("palcraft/rules").SafeGround(x, 0, z)
end
function M.Install(env)
    local ns = env.modname
    require("palcraft/network").PickArea = function(data)
        TheFrontEnd:PushScreen(require("screens/pcfieldpicker")(function(x, z, radius)
            SendModRPCToServer(MOD_RPC[ns].PC_FIELD_ORDER, data.id, data.area_kind or "chop", x, z, radius)
        end))
    end
    env.AddModRPCHandler(ns, "PC_FIELD_ORDER", function(player, id, kind, x, z, radius)
        if not require("palcraft/rules").AlivePlayer(player) or not require("palcraft/career_data").ValidID(id)
            or (player._pc_field_next or 0) > GetTime() then return end
        player._pc_field_next = GetTime() + .25
        local pet = require("palcraft/registry").Pal(id)
        local message
        if not pet or pet.components.pal_companion.owner ~= player.userid or pet:GetDistanceSqToInst(player) > 36 then
            message = "请靠近自己的伙伴，再选工作地点。"
        elseif not M.ValidPoint(player, x, z, radius) then
            message = "请选择离你 6 格内的陆地。"
        elseif (kind == "chop" or kind == "haul") and pet.components.pal_worker:Level(kind) > 0 then
            message = require("palcraft/quick").StartAt(player, pet, kind, x, z, radius)
        end
        if type(message) == "string" and player.components.talker then player.components.talker:Say(message) end
    end)
end
return M
