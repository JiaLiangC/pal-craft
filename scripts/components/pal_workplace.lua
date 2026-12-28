local data = require("palcraft/career_data")
local registry = require("palcraft/registry")
local PalWorkplace = Class(function(self, inst)
    self.inst, self.id = inst, data.ID("station")
    self.configurable = inst.prefab == "pc_pal_workpost"
    self.role, self.capacity, self.priority, self.quality = "area", 1, 2, 1
    self.primary, self.reserve, self.residents, self.haulers = {}, {}, {}, {}
    self.radius_tiles, self.forest_mode = 8, "work"
    registry.AddStation(inst)
    inst:ListenForEvent("onbuilt", function(_, event)
        local builder = event ~= nil and event.builder or nil
        if self.configurable and builder ~= nil and self.builder == nil then self.builder = builder.userid end
    end)
    inst:ListenForEvent("onremove", function() self:OnRemoveFromEntity() end)
end)
function PalWorkplace:Contains(list, id)
    for _, value in ipairs(list) do if value == id then return true end end
    return false
end
function PalWorkplace:SetRadius(tiles)
    if not self.configurable or (tiles ~= 5 and tiles ~= 8 and tiles ~= 12 and tiles ~= 18) then return false end
    self.radius_tiles, self.route_scan = tiles, nil
    return true
end
function PalWorkplace:Includes(target)
    return target ~= nil and target:IsValid() and self.inst:GetDistanceSqToInst(target) <= (self.radius_tiles * 4) ^ 2
end
function PalWorkplace:Unassign(id)
    for _, list in ipairs({ self.primary, self.reserve, self.residents, self.haulers }) do
        for i = #list, 1, -1 do if list[i] == id then table.remove(list, i) end end
    end
end
function PalWorkplace:RoleFor(pet)
    if not self.configurable then return self.role end
    return pet.components.pal_career.profile.duty_role or pet.pal_species.primary
end
function PalWorkplace:SyncHauler(profile)
    for i, id in ipairs(self.haulers) do
        if id == profile.id then table.remove(self.haulers, i) break end
    end
    if profile.duty_role == "haul" and profile.duty_mode == "only" then
        self.haulers[#self.haulers + 1] = profile.id
    end
end
function PalWorkplace:Assign(pet, reserve)
    local career = pet.components.pal_career
    if self.role == "home" then
        if not self:Contains(self.residents, career.profile.id) and #self.residents >= self.capacity then return false, "住所已满" end
        local old = registry.Station(career.profile.home)
        if old ~= nil then old.components.pal_workplace:Unassign(career.profile.id) end
        self:Unassign(career.profile.id)
        self.residents[#self.residents + 1] = career.profile.id
        career.profile.home = self.id
        career:Log("home")
    else
        local list = not self.configurable and reserve and self.reserve or self.primary
        if not self.configurable then
            if not require("palcraft/work_preferences").Allowed(pet.components.pal_worker, self.role) then return false, "请先解除工种禁止" end
            if pet.components.pal_worker:Level(self.role) <= 0 then return false, "伙伴不具备该岗位适应性" end
            if not self:Contains(list, career.profile.id) and #list >= self.capacity then return false, "岗位编制已满" end
        end
        local old = registry.Station(career.profile.station)
        if old ~= nil then old.components.pal_workplace:Unassign(career.profile.id) end
        self:Unassign(career.profile.id)
        list[#list + 1] = career.profile.id
        career.profile.station = self.id
        if self.configurable then
            self:SyncHauler(career.profile)
        else
            career.profile.duty_role, career.profile.duty_mode = nil, "auto"
            career:Log("assigned", data.RoleNames[self.role])
        end
        pet.components.pal_worker:CancelJob()
    end
    return true
end
function PalWorkplace:Allows(pet)
    if self.configurable then return true end
    if self.role == "home" then return false end
    local id = pet.components.pal_career.profile.id
    if self:Contains(self.primary, id) or self:Contains(self.haulers, id) then return true end
    if #self.primary == 0 and #self.reserve == 0 then return true end
    if not self:Contains(self.reserve, id) then return false end
    local active = 0
    for _, primary in ipairs(self.primary) do
        local other = registry.Pal(primary)
        if other ~= nil and other.components.pal_worker:CanWork()
            and other.components.combat.target == nil and other.components.pal_career:JobAllowed(self.role, self.inst) then active = active + 1 end
    end
    local slots = self.capacity - active
    local rank = 0
    for _, reserve in ipairs(self.reserve) do
        local other = registry.Pal(reserve)
        if other ~= nil and other.components.pal_worker:CanWork() and other.components.combat.target == nil then
            rank = rank + 1
            if reserve == id then return rank <= slots end
        end
    end
    return false
end
function PalWorkplace:Clear()
    for _, list in ipairs({ self.primary, self.reserve, self.residents, self.haulers }) do
        for _, id in ipairs(list) do
            local pet = registry.Pal(id)
            if pet ~= nil then
                local career = pet.components.pal_career
                if career.profile.station == self.id then career.profile.station = nil pet.components.pal_worker:CancelJob() end
                if career.profile.home == self.id then career.profile.home = nil end
            end
        end
    end
    self.primary, self.reserve, self.residents, self.haulers = {}, {}, {}, {}
end
function PalWorkplace:OnSave()
    return { version = 4, id = self.id, base = self.base, role = self.role, capacity = self.capacity,
        priority = self.priority, quality = self.quality, primary = self.primary, reserve = self.reserve, residents = self.residents,
        configurable = self.configurable == true, radius_tiles = self.radius_tiles, forest_mode = self.forest_mode,
        builder = self.builder, route_name = self.route_name, destination = self.destination, source = self.source,
        unbound = self.unbound, haulers = self.haulers }
end
function PalWorkplace:OnLoad(saved)
    if type(saved) ~= "table" or saved.version ~= 4 or not data.ValidID(saved.id) then return end
    self.id = saved.id
    self.base = data.ValidID(saved.base) and saved.base or nil
    self.configurable = self.configurable or saved.configurable == true
    self.role = self.configurable and "area" or data.RoleNames[saved.role] ~= nil and saved.role or self.role
    local maxcapacity = self.inst.prefab == "pc_shadow_spa" and 3
        or (self.role == "cool" or self.role == "kindle" or self.role == "home") and 1 or 2
    self.capacity = self.inst.prefab == "pc_shadow_spa" and 3 or math.max(1, math.min(maxcapacity, math.floor(tonumber(saved.capacity) or maxcapacity)))
    self.priority = saved.priority == 1 and 1 or (saved.priority == 3 and 3 or 2)
    self.quality = saved.quality == 2 and 2 or 1
    self.radius_tiles = saved.radius_tiles == 5 and 5 or saved.radius_tiles == 12 and 12 or saved.radius_tiles == 18 and 18 or 8
    self.forest_mode = saved.forest_mode == "protect" and "protect" or "work"
    if self.configurable then
        self.builder = type(saved.builder) == "string" and #saved.builder <= 128 and saved.builder or nil
        self.route_name = require("palcraft/routes").CleanName(saved.route_name)
        require("palcraft/place_names").Sync(self)
        self.destination = data.ValidID(saved.destination) and saved.destination or nil
        self.source = data.ValidID(saved.source) and saved.source or nil
        self.unbound = saved.unbound == true
    end
    for _, name in ipairs({ "primary", "reserve", "residents", "haulers" }) do
        self[name] = {}
        if type(saved[name]) == "table" then
            for _, id in ipairs(saved[name]) do
                if data.ValidID(id) and (self.configurable or #self[name] < self.capacity) and not self:Contains(self[name], id) then
                    self[name][#self[name] + 1] = id
                end
            end
        end
    end
    if self.configurable then
        -- Legacy signs kept separate staff lists. Everyone now shares one area.
        for _, list in ipairs({ self.reserve, self.haulers }) do
            for _, id in ipairs(list) do
                if not self:Contains(self.primary, id) then self.primary[#self.primary + 1] = id end
            end
        end
        self.reserve = {}
    end
end
function PalWorkplace:OnRemoveFromEntity()
    local home = self.source and registry.Base(self.base) or nil
    if home and self.inst:IsValid() then require("palcraft/outpost").Disable(home.components.pal_base_terminal, self) end
    registry.RemoveStation(self.inst)
    self:Clear()
end
return PalWorkplace
