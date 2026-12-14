local data = require("palcraft/career_data")
local PalSociety = Class(function(self, inst)
    self.inst, self.losses, self.order, self.archive = inst, {}, {}, {}
    self.mutation_pity, self.mutation_order = {}, {}
    self.guide_seen, self.guide_order = {}, {}
    self.revivals = {}
end)
function PalSociety:RecordLoss(id)
    if not data.ValidID(id) or self.losses[id] ~= nil then return end
    self.losses[id] = TheWorld.state.cycles
    self.order[#self.order + 1] = id
    if #self.order > 256 then self.losses[table.remove(self.order, 1)] = nil end
end
function PalSociety:RecordDeparture(career, owner, species, reason, cause)
    if type(owner) ~= "string" then return end
    self.archive[#self.archive + 1] = { id = career.profile.id, name = career:Name(), owner = owner,
        species = species, reason = reason, cause = cause, day = TheWorld.state.cycles or 0 }
    while #self.archive > 32 do table.remove(self.archive, 1) end
end
function PalSociety:MutationMisses(owner) return self.mutation_pity[owner] or 0 end
function PalSociety:RecordMutation(owner, success)
    if type(owner) ~= "string" or #owner == 0 or #owner > 128 then return end
    if self.mutation_pity[owner] == nil then
        self.mutation_order[#self.mutation_order + 1] = owner
        if #self.mutation_order > 256 then self.mutation_pity[table.remove(self.mutation_order, 1)] = nil end
    end
    local limit = require("palcraft/tuning").MUTATION_PITY or 10
    self.mutation_pity[owner] = success and 0 or math.min(limit - 1, self:MutationMisses(owner) + 1)
end
function PalSociety:OnSave()
    return { losses = self.losses, order = self.order, archive = self.archive,
        revivals = require("palcraft/revival").Save(self),
        mutation_pity = self.mutation_pity, mutation_order = self.mutation_order,
        guide_seen = self.guide_seen, guide_order = self.guide_order }
end
function PalSociety:ClearLoss(id)
    self.losses[id] = nil
    for i = #self.order, 1, -1 do if self.order[i] == id then table.remove(self.order, i) end end
    for _, entry in ipairs(self.archive) do if entry.id == id and entry.reason == "deserted" then entry.returned = true end end
end
function PalSociety:OnLoad(saved)
    if type(saved) ~= "table" or type(saved.losses) ~= "table" or type(saved.order) ~= "table" then return end
    self.revivals = require("palcraft/revival").Load(saved.revivals)
    if type(saved.guide_order) == "table" and type(saved.guide_seen) == "table" then
        for _, id in ipairs(saved.guide_order) do
            if type(saved.guide_seen[id]) == "table" then
                for event, value in pairs(saved.guide_seen[id]) do
                    if value == true then require("palcraft/guidance").First(self, id, event) end
                end
            end
        end
    end
    for _, id in ipairs(saved.order) do
        if data.ValidID(id) and type(saved.losses[id]) == "number" and #self.order < 256 then
            self.losses[id] = saved.losses[id]
            self.order[#self.order + 1] = id
        end
    end
    if type(saved.archive) == "table" then
        for _, entry in ipairs(saved.archive) do
            if type(entry) == "table" and data.ValidID(entry.id) and type(entry.name) == "string" and #entry.name <= 64
                and type(entry.owner) == "string" and #entry.owner <= 128 and type(entry.day) == "number"
                and data.Events[entry.reason] ~= nil and #self.archive < 32 then
                self.archive[#self.archive + 1] = { id = entry.id, name = entry.name, owner = entry.owner,
                    species = type(entry.species) == "string" and entry.species:sub(1, 64) or "伙伴",
                    cause = type(entry.cause) == "string" and #entry.cause <= 120 and entry.cause or nil,
                    day = entry.day, reason = entry.reason, returned = entry.returned == true }
            end
        end
    end
    if type(saved.mutation_pity) == "table" and type(saved.mutation_order) == "table" then
        for _, owner in ipairs(saved.mutation_order) do
            local misses = saved.mutation_pity[owner]
            if type(owner) == "string" and #owner > 0 and #owner <= 128
                and type(misses) == "number" and misses == math.floor(misses) and misses >= 0 and misses < 1000
                and self.mutation_pity[owner] == nil and #self.mutation_order < 256 then
                self.mutation_pity[owner] = misses
                self.mutation_order[#self.mutation_order + 1] = owner
            end
        end
    end
end
return PalSociety
