local factory = require("palcraft/companion_factory")
local prefabs = {}
local species = require("palcraft/species")
assert(#species.Ordered == 27, "Pal-Craft requires the complete 27-species catalog")
for _, id in ipairs(species.Ordered) do
    local data = species.Get(id)
    -- pc_grassgekko.lua owns the remaining prefab; avoid registering it twice.
    if id ~= "grassgekko" then
        prefabs[#prefabs + 1] = factory.Make(data)
    end
end
return unpack(prefabs)
