local camp = require("palcraft/camp_state")
local M = {}
local function pack(...) return { n = select("#", ...), ... } end
local function unpacked(result) return unpack(result, 1, result.n) end
local function wrap(object, name, fn)
    local previous = object[name]
    if previous then object[name] = function(...) return fn(previous, ...) end end
end
local function valid(inst) return inst and inst:IsValid() end
local function link(worker, station, enabled)
    if not valid(station) or not station._pc_camp_mode then return end
    if not station._pc_camp_workers then station._pc_camp_workers = setmetatable({}, { __mode = "k" }) end
    station._pc_camp_workers[worker.inst] = enabled and true or nil
    camp.Refresh(station)
end
local function dispatch(worker)
    local registry = require("palcraft/registry")
    local profile = worker.inst.components.pal_career and worker.inst.components.pal_career.profile
    local station = registry.Station(worker.plan and worker.plan.area or profile and profile.station)
    if valid(station) and station.prefab == "pc_pal_workpost" then camp.Refresh(station) end
end
local function installWorker(worker)
    wrap(worker, "Assign", function(previous, self, ...)
        local old = self.job and self.job.target
        local result = pack(previous(self, ...))
        if result[1] then
            if old then link(self, old, false) end
            link(self, self.job and self.job.target, true) dispatch(self)
        end
        return unpacked(result)
    end)
    wrap(worker, "CancelJob", function(previous, self, ...)
        local old = self.job and self.job.target
        local result = pack(previous(self, ...))
        link(self, old, false) dispatch(self)
        return unpacked(result)
    end)
    wrap(worker, "SetStatus", function(previous, self, ...)
        local result = pack(previous(self, ...))
        if self.job then camp.Refresh(self.job.target) end
        dispatch(self)
        return unpacked(result)
    end)
    wrap(worker, "Complete", function(previous, self, ...)
        local old = self.job and self.job.target
        local result = pack(previous(self, ...))
        if not self.job or self.job.target ~= old then link(self, old, false) end
        dispatch(self)
        return unpacked(result)
    end)
    wrap(worker, "Unload", function(previous, self, base, target, ...)
        local result = pack(previous(self, base, target, ...))
        if type(result[1]) == "number" and result[1] > 0 and not self.virtual then camp.Transfer(target, self.inst, target) end
        return unpacked(result)
    end)
    wrap(worker, "Step", function(previous, self, ...)
        local source = self.job and self.job.seed_source
        local before = source and self:LoadCount()
        local result = pack(previous(self, ...))
        if valid(source) and not self.virtual and self:LoadCount() > before then camp.Transfer(source, source, self.inst) end
        return unpacked(result)
    end)
    wrap(worker, "SetCooler", function(previous, self, ...)
        local old = self.cooler
        local result = pack(previous(self, ...))
        if old ~= self.cooler and valid(old) and valid(old._pc_camp_proxy) then camp.Set(old._pc_camp_proxy, "idle") end
        if valid(self.cooler) and self.virtual and valid(self.cooler._pc_camp_proxy) then camp.Set(self.cooler._pc_camp_proxy, "idle") end
        if valid(self.cooler) and not self.virtual and not self.cooler:HasTag("burnt") then
            local fx = camp.Carrier(self.cooler, "cooling")
            if fx then fx._pc_camp_kind:set(camp.KIND.cooling) camp.Set(fx, "active") end
        end
        return unpacked(result)
    end)
    wrap(worker, "StationStep", function(previous, self, kind, target, ...)
        local result = pack(previous(self, kind, target, ...))
        if result[1] and not self.virtual and valid(target) then
            link(self, target, true)
            if kind == "kindle" and GetTime() >= (target._pc_camp_next_link or 0) then
                target._pc_camp_next_link = GetTime() + 3
                camp.Transfer(target, self.inst, target, "connect")
            end
        end
        dispatch(self)
        return unpacked(result)
    end)
    worker.inst:ListenForEvent("onremove", function()
        link(worker, worker.job and worker.job.target, false)
        if valid(worker.cooler) and valid(worker.cooler._pc_camp_proxy) then camp.Set(worker.cooler._pc_camp_proxy, "idle") end
    end)
end
function M.Install(env)
    if M.installed then return end
    M.installed = true
    env.AddComponentPostInit("pal_worker", installWorker)
    local outpost = require("palcraft/outpost")
    wrap(outpost, "Load", function(previous, base, pet, target, ...)
        local worker = pet and pet.components.pal_worker
        local before = worker and worker:LoadCount() or 0
        local result = pack(previous(base, pet, target, ...))
        if worker and not worker.virtual and worker:LoadCount() > before then camp.Transfer(target, target, pet) end
        return unpacked(result)
    end)
    local world = require("palcraft/pal_world_loop")
    wrap(world, "SubmitTribute", function(previous, player, crate, ...)
        local item = valid(crate) and crate.components.inventoryitem
        local carrier = item and item:GetGrandOwner()
        local king
        if valid(carrier) then
            local x, y, z = carrier.Transform:GetWorldPosition()
            for _, inst in ipairs(TheSim:FindEntities(x, y, z, 8, { "king" })) do
                if inst.prefab == "pigking" then king = inst break end
            end
        end
        local result = pack(previous(player, crate, ...))
        if result[1] and valid(king) and not king:IsAsleep() then
            -- SGpigking's happy timeline supplies PigKingHappy; no reward event is fired.
            local function celebrate(inst, attempts)
                if not inst.sg or inst:IsAsleep() then return end
                local name = inst.sg.currentstate.name
                if name == "idle" or name == "happy" then
                    inst.sg:GoToState("happy")
                    inst.SoundEmitter:PlaySound("dontstarve/pig/PigKingThrowGold", nil, .5)
                elseif attempts > 0 then inst:DoTaskInTime(.6, function(entity) celebrate(entity, attempts - 1) end) end
            end
            celebrate(king, 3)
        end
        return unpacked(result)
    end)
end
return M
