local factory = require("palcraft/companion_factory")
local prefabs = {}
local species = require("palcraft/species")
assert(#species.Ordered == 27, "Pal-Craft requires the complete 27-species catalog")
for _, id in ipairs(species.Ordered) do
    local data = species.Get(id)
    -- pc_grassgekko.lua owns the remaining prefab; avoid registering it twice.
    if id ~= "grassgekko" then
        local prefab = factory.Make(data)
        if id == "beefalo" then
            -- Explicitly preload for caves, clients and UI before any wild cow exists.
            -- The only custom override is a build-only, vanilla-geometry antler skin.
            for _, name in ipairs({ "beefalo_basic", "beefalo_actions", "beefalo_build", "pc_beefalo_skin" }) do
                prefab.assets[#prefab.assets + 1] = Asset("ANIM", "anim/" .. name .. ".zip")
            end
            local fn = prefab.fn
            prefab.fn = function(...)
                local inst = fn(...)
                require("palcraft/appearance").BindBeefalo(inst)
                return inst
            end
        end
        prefabs[#prefabs + 1] = prefab
    end
end
return unpack(prefabs)
