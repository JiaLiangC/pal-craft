local factory = require("palcraft/companion_factory")
local prefabs = {}
local species = require("palcraft/species")
for _, id in ipairs(species.Ordered) do
    local data = species.Get(id)
    if id ~= "grassgekko" then prefabs[#prefabs + 1] = factory.Make(data) end
end
return unpack(prefabs)
