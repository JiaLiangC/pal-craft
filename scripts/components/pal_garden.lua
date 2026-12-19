local layout = require("palcraft/garden_layout")
local Garden = Class(function(self, inst)
    self.inst = inst
end)

local function shard()
    return TheShard and TheShard:GetShardId() or "local"
end
function Garden:Current()
    if self.bed and self.bed.shard == shard() then return self.bed end
end
function Garden:Register(plan, remember)
    self.bed = { plan = layout.Clean(plan), cursor = 1, shard = shard() }
    if remember then
        self.template = layout.Clean(plan)
        self.template.x, self.template.z = 0, 0
    end
    return self.bed
end
function Garden:OnSave()
    local data = { add_component_if_missing = true }
    if self.bed then
        data.bed = { plan = layout.Clean(self.bed.plan), cursor = self.bed.cursor, shard = self.bed.shard }
    end
    if self.template then data.template = layout.Clean(self.template) end
    return data
end
function Garden:OnLoad(data)
    self.bed, self.template = nil, nil
    if type(data) ~= "table" then return end
    self.template = layout.Clean(data.template)
    local bed = data.bed
    if type(bed) ~= "table" or type(bed.shard) ~= "string" or #bed.shard > 64 then return end
    local plan, cursor = layout.Clean(bed.plan), bed.cursor
    if not plan or type(cursor) ~= "number" or cursor % 1 ~= 0 or cursor < 1 or cursor > #layout.Points(plan) + 1 then return end
    self.bed = { plan = plan, cursor = cursor, shard = bed.shard }
end
return Garden
