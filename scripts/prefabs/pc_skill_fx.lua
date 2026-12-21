-- Replicated native presentation only; no damage, physics or gameplay components.
local assets = {}
for _, name in ipairs({ "slash", "slash_shadow", "slash_lunar", "burst", "fire", "ice", "bolt",
    "shadow", "lunar", "heal", "ground", "ground_fire", "ground_ice", "ground_bolt",
    "ground_shadow", "ground_lunar", "ground_heal", "scatter_anim",
    "chips", "shards", "petal", "ember", "frost", "splash", "shadow_wisp", "spark" }) do
    assets[#assets + 1] = Asset("ANIM", "anim/pc_fx_" .. name .. ".zip")
end

local builds = { pc_fx_slash = "pc_fx_slash", pc_fx_slash_shadow = "pc_fx_slash",
    pc_fx_slash_lunar = "pc_fx_slash", pc_fx_burst = "pc_fx_burst", pc_fx_ground = "pc_fx_ground" }
for _, name in ipairs({ "fire", "ice", "bolt", "shadow", "lunar", "heal" }) do
    builds["pc_fx_" .. name] = "pc_fx_" .. name
    builds["pc_fx_ground_" .. name] = "pc_fx_ground"
end
for _, name in ipairs({ "chips", "shards", "petal", "ember", "frost", "splash", "shadow_wisp", "spark" }) do
    builds["pc_fx_" .. name] = "pc_fx_scatter"
end
local scatter = { burst1 = true, burst2 = true, fall = true, fountain = true, vortex = true,
    orbit_pre = true, orbit_loop = true, orbit_pst = true }
local ground = { shock = true, rune_pre = true, rune_loop = true, rune_pst = true }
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
    inst.entity:SetPristine()
    if not TheWorld or not TheWorld.ismastersim then return inst end

    function inst:FinishFX(pst_clip)
        if not self._pc_loop or self._pc_phase == "pst" then return false end
        local clip = pst_clip or self._pc_pst
        if clip ~= self._pc_pst then return false end
        cancel(self._pc_autofinish)
        self._pc_phase = "pst"
        self.AnimState:PlayAnimation(clip, false)
        self._pc_pst_timeout = self:DoTaskInTime(.5, self.Remove)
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
        self.AnimState:SetBank(bank)
        self.AnimState:SetBuild(build)
        self.AnimState:PlayAnimation(clip, self._pc_phase == "loop")
        local scale = math.max(.1, math.min(3, tonumber(opts.scale) or 1))
        self.Transform:SetScale(opts.flip and -scale or scale, scale, scale)
        self.Transform:SetRotation(opts.rotation or 0)
        local x, y, z = self.Transform:GetWorldPosition()
        self.Transform:SetPosition(x, y - (self._pc_y_offset or 0) + (opts.y_offset or 0), z)
        self._pc_y_offset = opts.y_offset or 0
        if ANIM_ORIENTATION and self.AnimState.SetOrientation then
            local orientation = opts.ground and ANIM_ORIENTATION.OnGround or ANIM_ORIENTATION.BillBoard
            if orientation then self.AnimState:SetOrientation(orientation) end
            local layer = opts.ground and LAYER_BACKGROUND or LAYER_WORLD
            if self.AnimState.SetLayer and layer then self.AnimState:SetLayer(layer) end
            if self.AnimState.SetSortOrder then self.AnimState:SetSortOrder(opts.ground and 3 or 0) end
        end
        if self.AnimState.SetBloomEffectHandle then
            if opts.bloom then self.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
            elseif self.AnimState.ClearBloomEffectHandle then self.AnimState:ClearBloomEffectHandle() end
        end
        if self.AnimState.SetLightOverride then
            self.AnimState:SetLightOverride(opts.bloom and math.max(.45, math.min(.65, opts.light or .55)) or 0)
        end
        self._pc_timeout = self:DoTaskInTime(looping and 6 or 2.5, self.Remove)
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
            self.AnimState:PlayAnimation(self._pc_loop_clip, true)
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
