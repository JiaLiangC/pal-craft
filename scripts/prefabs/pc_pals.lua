local factory = require("palcraft/companion_factory")
local prefabs = {}
local species = require("palcraft/species")
assert(#species.Ordered == 27, "Pal-Craft requires the complete 27-species catalog")
for _, id in ipairs(species.Ordered) do
    local data = species.Get(id)
    -- pc_grassgekko.lua owns the remaining prefab; avoid registering it twice.
    if id ~= "grassgekko" then
        local prefab = factory.Make(data)
        local appearance = require("palcraft/appearance")
        if id == "beefalo" or appearance.IsHound(id) then
            -- Explicitly preload for caves, clients and UI before any wild cow exists.
            -- All native-rig skins preserve original geometry and contain no ANIM.
            for _, name in ipairs(appearance.NativeAssets) do
                prefab.assets[#prefab.assets + 1] = Asset("ANIM", "anim/" .. name .. ".zip")
            end
            local fn = prefab.fn
            prefab.fn = function(...)
                local inst = fn(...)
                if id == "beefalo" then appearance.BindBeefalo(inst) else appearance.BindHound(inst) end
                return inst
            end
        end
        prefabs[#prefabs + 1] = prefab
    end
end
return unpack(prefabs)
