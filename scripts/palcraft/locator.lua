local registry = require("palcraft/registry")
local M = {}

function M.Snapshot(player)
    local result = {}
    for pet in registry.Owned(player.userid) do
        local career = pet.components.pal_career
        if pet:IsValid() and not pet.components.health:IsDead() and career ~= nil then
            local x, _, z = pet.Transform:GetWorldPosition()
            result[#result + 1] = { id = career.profile.id, guid = pet.GUID, name = career:Name(),
                species = pet.pal_species.name, x = x, z = z,
                distance = math.floor(math.sqrt(player:GetDistanceSqToInst(pet)) / 4 * 10) / 10,
                status = career:StatusText(), duty = career:DutySnapshot().label }
        end
    end
    table.sort(result, function(a, b) return a.distance < b.distance or (a.distance == b.distance and a.id < b.id) end)
    return result
end

local function marker(x, z, scale, protect)
    local ring = SpawnPrefab("reticule")
    if ring ~= nil then
        ring.Transform:SetPosition(x, 0, z)
        ring.Transform:SetScale(scale, scale, scale)
        ring.AnimState:SetMultColour(protect and 1 or .45, protect and .35 or .93, protect and .3 or .83, .8)
        ring:DoTaskInTime(20, ring.Remove)
    end
end

function M.Preview(entry)
    if ThePlayer == nil or type(entry.x) ~= "number" or type(entry.z) ~= "number" then return end
    marker(entry.x, entry.z, .5, entry.forest_mode == "protect")
    if entry.configurable and entry.radius_tiles ~= nil then
        for i = 0, 39 do
            local angle = i * math.pi / 20
            marker(entry.x + math.cos(angle) * entry.radius_tiles * 4,
                entry.z + math.sin(angle) * entry.radius_tiles * 4, .08, entry.forest_mode == "protect")
        end
    end
end

function M.Track(entry)
    local player = ThePlayer
    if player == nil or player.HUD == nil then return end
    if player.HUD.pc_locator ~= nil then player.HUD.pc_locator:Kill() end
    player.HUD.pc_locator = player.HUD:AddChild(require("widgets/pc_locator")(entry))
    marker(entry.x, entry.z, .6, false)
end
return M
