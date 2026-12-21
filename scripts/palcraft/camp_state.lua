local M = {}
M.KIND = { furnace = 1, nursery = 2, terminal = 3, feeder = 4, bed = 5, improved = 6,
    spa = 7, workpost = 8, archive = 9, vein = 10, storage = 11, cooling = 12 }
M.MODE = { off = 0, idle = 1, active = 2, ready = 3, blocked = 4, low = 5, spent = 6 }
M.EVENT = { built = 1, hit = 2, collapse = 3, complete = 4, hatch = 5, upgrade = 6,
    transfer = 7, meal = 8, splash = 9, archive = 10, restore = 11, close = 12, open = 13, connect = 14 }
-- Literal paths checked against the official prefabs named here.
M.SOUND = {
    woodplace = "dontstarve/common/chest_craft", -- treasurechest
    stoneplace = "dontstarve/common/cook_pot_craft", -- cookpot
    hit = "dontstarve/common/together/catapult/hit", -- winona_battery_high
    woodbreak = "dontstarve/common/destroy_wood", -- propsign
    stonebreak = "dontstarve/common/destroy_stone", -- rock_light
    hearth = "dontstarve/common/campfire", -- campfirefire
    complete = "dontstarve/common/cookingpot_finish", -- cookpot
    chime = "dontstarve/common/telebase_gemplace", -- winona_battery_high
    open = "dontstarve/wilson/chest_open", -- treasurechest
    close = "dontstarve/wilson/chest_close", -- treasurechest
    meal = "dontstarve/wilson/eat", -- SGwilson
    splash = "turnoftides/common/together/water/hotspring/small_splash", -- hotspring
    water = "turnoftides/common/together/water/wave/LP", -- oceanwhirlportal
    archive = "grotto/common/archive_lockbox/use", -- archive_lockbox
}
local K, S = M.KIND, M.MODE
local function valid(inst) return inst and inst:IsValid() end
function M.Clock()
    local state = TheWorld.state
    return ((state.cycles or 0) + (state.time or 0)) * (TUNING.TOTAL_DAY_TIME or 480)
end
function M.Init(inst, kind, scale)
    inst._pc_camp_scale = scale or 1
    inst.entity:AddLight()
    inst.Light:SetFalloff(.7) inst.Light:SetIntensity(.45)
    inst.Light:SetRadius(.7) inst.Light:SetColour(1, .72, .4) inst.Light:Enable(false)
    inst._pc_camp_kind = net_byte(inst.GUID, "pc_camp.kind", "pc_camp_dirty")
    inst._pc_camp_mode = net_tinybyte(inst.GUID, "pc_camp.mode", "pc_camp_dirty")
    inst._pc_camp_tier = net_tinybyte(inst.GUID, "pc_camp.tier", "pc_camp_dirty")
    inst._pc_camp_night = net_bool(inst.GUID, "pc_camp.night", "pc_camp_dirty")
    inst._pc_camp_ready = net_bool(inst.GUID, "pc_camp.ready", "pc_camp_dirty")
    inst._pc_camp_event = net_byte(inst.GUID, "pc_camp.event", "pc_camp_pulse")
    inst._pc_camp_seq = net_ushortint(inst.GUID, "pc_camp.sequence", "pc_camp_pulse")
    inst._pc_camp_stamp = net_float(inst.GUID, "pc_camp.stamp", "pc_camp_pulse")
    for _, key in ipairs({ "from_x", "from_y", "from_z", "to_x", "to_y", "to_z" }) do
        inst["_pc_camp_" .. key] = net_float(inst.GUID, "pc_camp." .. key, "pc_camp_pulse")
    end
    inst._pc_camp_owner = net_entity(inst.GUID, "pc_camp.owner", "pc_camp_dirty")
    inst._pc_camp_kind:set(K[kind] or 0)
    inst._pc_camp_mode:set(S.idle) inst._pc_camp_tier:set(1)
    if not TheNet:IsDedicated() then require("palcraft/camp_visuals").Install(inst) end
end
function M.Set(inst, mode, tier, ready)
    if not valid(inst) or not inst._pc_camp_mode then return end
    inst._pc_camp_mode:set(inst._pc_camp_dead and S.off or S[mode] or mode)
    inst._pc_camp_tier:set(math.max(0, math.min(5, tier or 1)))
    inst._pc_camp_night:set(not TheWorld.state.isday)
    inst._pc_camp_ready:set(ready == true and not inst._pc_camp_dead)
    if not TheNet:IsDedicated() then require("palcraft/camp_visuals").Refresh(inst) end
end
function M.Pulse(inst, event, from, to)
    if not valid(inst) or not inst._pc_camp_seq or inst._pc_camp_dead
        or inst._pc_camp_loading or inst:IsAsleep() then return end
    if from and (not valid(from) or from.components.pal_worker and from.components.pal_worker.virtual) then return end
    if to and (not valid(to) or to.components.pal_worker and to.components.pal_worker.virtual) then return end
    local now = GetTime()
    -- Coalesce a stack or several pets arriving at one facility in the same beat.
    if event == "transfer" or event == "meal" or event == "archive" or event == "connect" or event == "splash" or event == "restore" then
        if now < (inst._pc_camp_next_transfer or 0) then return end
        inst._pc_camp_next_transfer = now + .35
    elseif event == "hit" then
        if now < (inst._pc_camp_next_hit or 0) then return end
        inst._pc_camp_next_hit = now + .12
    end
    local a, b = (from or inst):GetPosition(), (to or inst):GetPosition()
    inst._pc_camp_from_x:set(a.x) inst._pc_camp_from_y:set(a.y) inst._pc_camp_from_z:set(a.z)
    inst._pc_camp_to_x:set(b.x) inst._pc_camp_to_y:set(b.y) inst._pc_camp_to_z:set(b.z)
    inst._pc_camp_event:set(M.EVENT[event] or 0)
    inst._pc_camp_stamp:set(M.Clock())
    inst._pc_camp_seq:set(inst._pc_camp_seq:value() % 65535 + 1)
    if not TheNet:IsDedicated() then require("palcraft/camp_visuals").Pulse(inst) end
end
local function assigned(inst)
    for pet in pairs(inst._pc_camp_workers or {}) do
        local worker = valid(pet) and pet.components.pal_worker
        if worker and not worker.virtual and worker.job and worker.job.target == inst and worker:CanWork() then return true end
    end
    return false
end
local function workpost(inst)
    local site, active, blocked = inst.components.pal_workplace, false, false
    if not site then return "idle" end
    local registry = require("palcraft/registry")
    for _, list in ipairs({ site.primary, site.reserve, site.haulers }) do
        for _, id in ipairs(list) do
            local pet = registry.Pal(id)
            local w = valid(pet) and pet.components.pal_worker
            if w and not w.virtual then
                local paused = w.standby or w.followonly or w.pending_release
                active = active or not paused and w.job ~= nil and w:CanWork()
                blocked = blocked or paused or w.status == "blocked" or w.status == "storage_full"
            end
        end
    end
    return active and "active" or blocked and "blocked" or "idle"
end
function M.Pose(inst, state, force)
    if not inst.AnimState or inst._pc_camp_dead then return end
    if not force and GetTime() < (inst._pc_camp_hit_until or 0) then return end
    if force or inst._pal_pose ~= state then
        inst.AnimState:PlayAnimation(state, true)
        inst._pal_pose = state
    end
end
function M.Refresh(inst, force)
    if not valid(inst) or not TheWorld.ismastersim or not inst._pc_camp_mode or inst._pc_camp_dead then return end
    local c, kind = inst.components, inst._pc_camp_kind:value()
    local mode, tier, ready, pose = "idle", 1, false, inst._pal_open and "open" or "idle"
    if kind == K.furnace and c.pal_furnace then
        ready = c.pal_furnace:HasOutput()
        mode = (c.pal_furnace.progress > 0 or assigned(inst)) and "active" or ready and "ready" or "idle"
        if not inst._pal_open and mode == "active" then pose = "working" end
    elseif kind == K.nursery and c.pal_nursery then
        ready = c.container:GetItemInSlot(5) ~= nil
        mode = c.pal_nursery.offspring and "active" or ready and "ready" or "idle"
        pose = mode == "active" and "working" or (ready or inst._pal_open) and "open" or "idle"
    elseif kind == K.terminal and c.pal_base_terminal then tier = c.pal_base_terminal.level
    elseif kind == K.feeder and c.pal_feeder then
        tier = c.pal_feeder.food_state == "stocked" and 2 or c.pal_feeder.food_state == "low" and 1 or 0
        mode = tier == 0 and "spent" or tier == 1 and "low" or "idle"
    elseif (kind == K.bed or kind == K.improved or kind == K.spa) and c.pal_rest then
        tier = 0
        for pet in pairs(c.pal_rest.sleepers) do
            local w = valid(pet) and pet.components.pal_worker
            if valid(pet) and not (w and w.virtual) then tier = tier + 1 end
        end
        mode = tier > 0 and "active" or "idle"
        if tier > 0 then pose = "working" end
    elseif kind == K.workpost then
        mode = workpost(inst) pose = mode == "active" and "working" or "idle"
    elseif kind == K.archive then
        pose = GetTime() < (inst._pc_camp_open_until or 0) and "open" or "closed"
        mode = pose == "open" and "active" or "idle"
    elseif kind == K.storage then
        pose = (inst._pal_open or GetTime() < (inst._pc_camp_open_until or 0)) and "open" or "idle"
    elseif kind == K.vein then
        local rich = inst.core_built and c.workable:CanBeWorked()
        mode = not rich and "spent" or inst.durability <= 30 and "low" or "active"
        tier = math.ceil((inst.durability or 0) / 20)
        pose = rich and "idle" or "spent"
    end
    M.Set(inst, mode, tier, ready)
    M.Pose(inst, pose, force)
end
function M.Reaction(inst)
    if not valid(inst) then return end
    local kind = inst._pc_camp_kind and inst._pc_camp_kind:value()
    if kind == K.archive or kind == K.storage then
        inst._pc_camp_open_until = GetTime() + .45
        M.Refresh(inst)
        if inst._pc_camp_shutter_task then inst._pc_camp_shutter_task:Cancel() end
        inst._pc_camp_shutter_task = inst:DoTaskInTime(.45, function(item) item._pc_camp_shutter_task = nil M.Refresh(item) end)
    elseif inst.prefab == "treasurechest" and inst.components.container and not inst.components.container:IsOpen()
        and inst.AnimState:IsCurrentAnimation("closed") then
        -- Native player open/close callbacks can replace this queue at any time.
        inst.AnimState:PlayAnimation("open") inst.AnimState:PushAnimation("close", false) inst.AnimState:PushAnimation("closed", false)
    end
end
function M.Hit(inst)
    M.Pulse(inst, "hit")
    if inst._pc_camp_dead then return end
    inst._pc_camp_hit_until = GetTime() + .2
    -- Keep the fixed foundation untouched; only local falling chips mark contact.
    if inst._pc_camp_hit_task then inst._pc_camp_hit_task:Cancel() end
    inst._pc_camp_hit_task = inst:DoTaskInTime(.2, function(item)
        item._pc_camp_hit_task = nil M.Refresh(item)
    end)
end
function M.Stop(inst)
    inst._pc_camp_dead = true
    for _, field in ipairs({ "_pc_camp_poll", "_pc_camp_refresh_task", "_pc_camp_hit_task", "_pc_camp_shutter_task" }) do
        if inst[field] then inst[field]:Cancel() inst[field] = nil end
    end
    M.Set(inst, "off", 0)
    if valid(inst._pc_camp_proxy) then inst._pc_camp_proxy:Remove() inst._pc_camp_proxy = nil end
end
function M.Attach(inst)
    local function deferred(item)
        if not item._pc_camp_refresh_task and not item._pc_camp_dead then
            item._pc_camp_refresh_task = item:DoTaskInTime(0, function(entity)
                entity._pc_camp_refresh_task = nil M.Refresh(entity)
            end)
        end
    end
    inst:ListenForEvent("itemget", deferred) inst:ListenForEvent("itemlose", deferred)
    inst:ListenForEvent("onbuilt", function(item) M.Refresh(item) M.Pulse(item, "built") end)
    inst:ListenForEvent("onburnt", M.Stop)
    inst:ListenForEvent("burntup", M.Stop)
    inst:ListenForEvent("onremove", M.Stop)
    inst:WatchWorldState("isday", function(item) M.Refresh(item) end)
    inst._pc_camp_poll = inst:DoPeriodicTask(2, function(item) if not item:IsAsleep() then M.Refresh(item) end end)
    deferred(inst)
end
function M.Carrier(owner, kind)
    if owner._pc_camp_mode then return owner end
    if valid(owner._pc_camp_proxy) then return owner._pc_camp_proxy end
    local fx = SpawnPrefab("pc_camp_fx")
    if not fx then return end
    owner._pc_camp_proxy = fx
    fx.entity:SetParent(owner.entity)
    fx._pc_camp_owner:set(owner)
    fx._pc_camp_kind:set(K[kind] or K.storage)
    fx:ListenForEvent("onremove", function() if fx:IsValid() then fx:Remove() end end, owner)
    fx:ListenForEvent("onburnt", function() if fx:IsValid() then fx:Remove() end end, owner)
    fx:ListenForEvent("burntup", function() if fx:IsValid() then fx:Remove() end end, owner)
    M.Set(fx, "idle")
    return fx
end
function M.Transfer(station, from, to, event)
    if not valid(station) or station:IsAsleep() or station:HasTag("burnt") then return end
    for _, pet in ipairs({ from, to }) do
        if pet and pet.components.pal_worker and pet.components.pal_worker.virtual then return end
    end
    local carrier = M.Carrier(station, "storage")
    if not carrier then return end
    M.Reaction(station)
    M.Pulse(carrier, event or "transfer", from, to)
end
function M.Collapse(inst)
    if not inst:IsAsleep() then
        local fx = SpawnPrefab("pc_camp_fx")
        if fx then
            fx.Transform:SetPosition(inst.Transform:GetWorldPosition())
            fx._pc_camp_kind:set(inst._pc_camp_kind:value())
            -- A detached collapse carrier only owns its dust cue, never idle FX.
            M.Set(fx, "spent", 0)
            M.Pulse(fx, "collapse")
            fx:DoTaskInTime(1.2, fx.Remove)
        end
    end
    M.Stop(inst)
end
return M
