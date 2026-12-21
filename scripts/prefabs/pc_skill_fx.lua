-- Replicated native presentation only; no damage, physics or gameplay components.
local assets = {}
for _, name in ipairs({ "slash", "slash_shadow", "slash_lunar", "burst", "fire", "ice", "bolt",
    "shadow", "lunar", "heal", "ground", "ground_fire", "ground_ice", "ground_bolt",
    "ground_shadow", "ground_lunar", "ground_heal", "scatter_anim",
    "chips", "shards", "shards_lunar", "petal", "ember", "frost", "splash", "shadow_wisp", "spark" }) do
    assets[#assets + 1] = Asset("ANIM", "anim/pc_fx_" .. name .. ".zip")
end

local builds = { pc_fx_slash = "pc_fx_slash", pc_fx_slash_shadow = "pc_fx_slash",
    pc_fx_slash_lunar = "pc_fx_slash", pc_fx_burst = "pc_fx_burst", pc_fx_ground = "pc_fx_ground" }
for _, name in ipairs({ "fire", "ice", "bolt", "shadow", "lunar", "heal" }) do
    builds["pc_fx_" .. name] = "pc_fx_" .. name
    builds["pc_fx_ground_" .. name] = "pc_fx_ground"
end
for _, name in ipairs({ "chips", "shards", "shards_lunar", "petal", "ember", "frost", "splash", "shadow_wisp", "spark" }) do
    builds["pc_fx_" .. name] = "pc_fx_scatter"
end
local scatter = { burst1 = true, burst2 = true, fall = true, fountain = true, vortex = true,
    orbit_pre = true, orbit_loop = true, orbit_pst = true, work_chips = true, work_chips_light = true,
    work_shards = true, soil_clods = true, water_drop = true, watering = true, side_sparks = true,
    handoff = true, trail = true, smoke_drift = true, steam_drift = true, snow_fall = true, pollen = true }
local ground = { shock = true, rune_pre = true, rune_loop = true, rune_pst = true, crack = true, ripple = true }
local directional = { work_chips = true, work_chips_light = true, work_shards = true,
    side_sparks = true, burst2 = true, trail = true }
local owner_events = { "onremove", "death", "entitysleep" }

local function allowed(bank, build, clip)
    return type(bank) == "string" and type(build) == "string" and builds[build] == bank
        and (bank == "pc_fx_scatter" and scatter[clip]
        or bank == "pc_fx_ground" and ground[clip]
        or bank ~= "pc_fx_scatter" and bank ~= "pc_fx_ground" and clip == "burst") or false
end

local function cancel(task)
    if task then task:Cancel() end
end

local function detach(inst)
    if inst._pc_owner then
        for _, event in ipairs(owner_events) do
            inst:RemoveEventCallback(event, inst._pc_owner_cleanup, inst._pc_owner)
        end
    end
    inst._pc_owner = nil
end

local function renderDirty(inst)
    local anim = inst.AnimState
    local bank, build, clip = inst._pc_bank:value(), inst._pc_build:value(), inst._pc_clip:value()
    if not allowed(bank, build, clip) then return end
    local selected = clip
    if bank == "pc_fx_scatter" and inst._pc_directional:value() and directional[clip] then
        local a = math.rad(inst._pc_heading:value())
        local dx, dz = math.cos(a), -math.sin(a)
        local right, down = { x = 1, z = 0 }, { x = 0, z = 1 }
        if TheCamera and TheCamera.GetRightVec and TheCamera.GetDownVec then
            right, down = TheCamera:GetRightVec(), TheCamera:GetDownVec()
        end
        local pitch = (clip == "side_sparks" or clip == "trail") and .45 or 1
        local angle = math.atan2((dx*down.x+dz*down.z)*pitch, dx*right.x+dz*right.z)
        selected = clip .. "_d" .. tostring(math.floor(angle/(math.pi/4)+.5)%8)
    end
    anim:SetBuild(build)
    if inst._pc_selected ~= selected or inst._pc_selected_bank ~= bank then
        anim:SetBankAndPlayAnimation(bank, selected, inst._pc_looping:value() and clip:sub(-5) == "_loop")
        inst._pc_selected, inst._pc_selected_bank = selected, bank
    end
    local isground = inst._pc_ground:value()
    if ANIM_ORIENTATION and anim.SetOrientation then
        anim:SetOrientation((isground or inst._pc_plane:value()) and ANIM_ORIENTATION.OnGround or ANIM_ORIENTATION.Default)
    end
    anim:SetLayer(isground and LAYER_BACKGROUND or LAYER_WORLD)
    anim:SetSortOrder(isground and 3 or 0)
    if inst._pc_bloom:value() then
        if anim.SetBloomEffectHandle then anim:SetBloomEffectHandle("shaders/anim.ksh") end
        anim:SetLightOverride(.55)
    else anim:ClearBloomEffectHandle() anim:SetLightOverride(0) end
    anim:SetMultColour(1, 1, 1, inst._pc_opacity:value())
    anim:SetScale(inst._pc_flip:value() and -1 or 1, 1)
end

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    -- SetFX selects bank, build and clip together before replication. Starting
    -- burst here makes SetBank look it up again in ground/scatter banks.
    inst.AnimState:SetFinalOffset(2)
    inst.AnimState:ClearBloomEffectHandle()
    inst.AnimState:SetLightOverride(0)
    inst._pc_ground = net_bool(inst.GUID, "pc_skill_fx.ground", "_pc_render_dirty")
    inst._pc_plane = net_bool(inst.GUID, "pc_skill_fx.plane", "_pc_render_dirty")
    inst._pc_bloom = net_bool(inst.GUID, "pc_skill_fx.bloom", "_pc_render_dirty")
    inst._pc_opacity = net_float(inst.GUID, "pc_skill_fx.opacity", "_pc_render_dirty")
    inst._pc_flip = net_bool(inst.GUID, "pc_skill_fx.flip", "_pc_render_dirty")
    inst._pc_bank = net_string(inst.GUID, "pc_skill_fx.bank", "_pc_render_dirty")
    inst._pc_build = net_string(inst.GUID, "pc_skill_fx.build", "_pc_render_dirty")
    inst._pc_clip = net_string(inst.GUID, "pc_skill_fx.clip", "_pc_render_dirty")
    inst._pc_looping = net_bool(inst.GUID, "pc_skill_fx.loop", "_pc_render_dirty")
    inst._pc_directional = net_bool(inst.GUID, "pc_skill_fx.directional", "_pc_render_dirty")
    inst._pc_heading = net_float(inst.GUID, "pc_skill_fx.heading", "_pc_render_dirty")
    inst:ListenForEvent("_pc_render_dirty", renderDirty)
    inst.entity:SetPristine()
    if not TheWorld or not TheWorld.ismastersim then return inst end

    function inst:FinishFX(pst_clip)
        if not self._pc_loop or self._pc_phase == "pst" then return false end
        local clip = pst_clip or self._pc_pst
        if clip ~= self._pc_pst then return false end
        cancel(self._pc_autofinish)
        self._pc_phase = "pst"
        self._pc_clip:set(clip)
        renderDirty(self)
        self._pc_pst_timeout = self:DoTaskInTime(.7, self.Remove)
        return true
    end

    function inst:SetFX(bank, build, clip, opts)
        opts = opts or {}
        if not allowed(bank, build, clip) then return false end
        local looping = opts.loop == true
        if looping and not ((bank == "pc_fx_ground" and (clip == "rune_pre" or clip == "rune_loop"))
            or (bank == "pc_fx_scatter" and (clip == "orbit_pre" or clip == "orbit_loop"))) then return false end
        detach(self)
        cancel(self._pc_timeout)
        cancel(self._pc_autofinish)
        cancel(self._pc_pst_timeout)
        self._pc_loop = looping
        self._pc_phase = looping and (clip:sub(-4) == "_pre" and "pre" or "loop") or "one"
        self._pc_loop_clip = bank == "pc_fx_ground" and "rune_loop" or "orbit_loop"
        self._pc_pst = bank == "pc_fx_ground" and "rune_pst" or "orbit_pst"
        self._pc_bank:set(bank)
        self._pc_build:set(build)
        self._pc_clip:set(clip)
        self._pc_looping:set(looping)
        self._pc_heading:set(tonumber(opts.rotation) or 0)
        self._pc_directional:set(opts.directional == true)
        local scale = math.max(.1, math.min(3, tonumber(opts.scale) or 1))
        self.Transform:SetScale(scale, scale, scale)
        self._pc_flip:set(opts.flip == true)
        self.Transform:SetRotation(bank == "pc_fx_scatter" and 0 or opts.rotation or 0)
        local x, y, z = self.Transform:GetWorldPosition()
        self.Transform:SetPosition(x, y - (self._pc_y_offset or 0) + (opts.y_offset or 0), z)
        self._pc_y_offset = opts.y_offset or 0
        self._pc_ground:set(opts.ground == true)
        self._pc_plane:set(opts.directional == true and bank ~= "pc_fx_scatter")
        self._pc_bloom:set(opts.bloom == true)
        self._pc_opacity:set(math.max(0, math.min(1, tonumber(opts.alpha) or 1)))
        renderDirty(self)
        self._pc_timeout = self:DoTaskInTime(looping and 6 or 3, self.Remove)
        if looping then
            self._pc_autofinish = self:DoTaskInTime(math.max(.3, math.min(5.4, opts.duration or 5.4)),
                function() self:FinishFX() end)
        end
        if opts.owner then
            self._pc_owner = opts.owner
            self._pc_owner_cleanup = function() self:Remove() end
            for _, event in ipairs(owner_events) do
                self:ListenForEvent(event, self._pc_owner_cleanup, opts.owner)
            end
        end
        return true
    end
    inst:ListenForEvent("animover", function(self)
        if self._pc_phase == "pre" then
            self._pc_phase = "loop"
            self._pc_clip:set(self._pc_loop_clip)
            renderDirty(self)
        elseif self._pc_phase ~= "loop" then self:Remove() end
    end)
    inst:ListenForEvent("onremove", function(self)
        detach(self)
        cancel(self._pc_timeout)
        cancel(self._pc_autofinish)
        cancel(self._pc_pst_timeout)
    end)
    inst._pc_timeout = inst:DoTaskInTime(2.5, inst.Remove)
    return inst
end

return Prefab("pc_skill_fx", fn, assets)
