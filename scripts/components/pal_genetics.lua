local traits = require("palcraft/pal_traits")
local growth = require("palcraft/pal_growth")
local skills = require("palcraft/pal_skills")
local gear = require("palcraft/pal_gear")
local record = require("palcraft/record")
local rules = require("palcraft/rules")
local function setnet(inst, key, value) if inst[key] then inst[key]:set(value) end end
local PalGenetics = Class(function(self, inst)
    self.inst, self.species = inst, inst.pal_species.id
    local roll = traits.RollWild(self.species, require("palcraft/ecology").Context(inst))
    self.id, self.nickname = record.NewID(), inst.pal_species.name
    self.nature, self.abilities, self.shiny = roll.nature, roll.abilities, roll.shiny
    local day = TheWorld and TheWorld.state.cycles or 0
    self.growth = { stage = "stage1", form = "base", everstone = false, level = 1, xp = 0, xp_today = 0, xp_day = day }
    local first_skill = skills.DefaultSkillFor(self.species, "stage1")
    self.skills, self.learned_skills, self.medals, self.bond = { first_skill }, { first_skill }, {}, 25
    self.career = { origin = "captured", created_day = day, favorite = inst.pal_species.ecology.foods[1], demonstrations = 0,
        aptitude_offset = require("palcraft/aptitude").RollOffset(self.id),
        preset = inst.pal_species.default_mode == "combat" and "adventure" or "camp" }
    if self.species == "butterfly" then require("palcraft/flowers").Normalize(self, self.career) end
    self.skill_cooldowns = {}
    self._init = inst:DoTaskInTime(0, function() self:InstallCombat() self:RefreshStats() end)
    self._task = inst:DoPeriodicTask(2, function() self:Tick() end)
end)
function PalGenetics:SetAbilities(list)
    local clean = traits.CleanAbilities(list)
    if not clean then return false, "ABILITIES" end
    self.abilities = clean
    self:RefreshStats()
    return true
end
function PalGenetics:Has(id)
    for _, value in ipairs(self.abilities) do if id == value then return true end end
    return false
end
function PalGenetics:Bonus(key)
    if key == "planar" or key == "planar_damage" or key == "armor_pierce" or key == "honey_save" or key == "mood_regen" then return traits.GetEffect(self.inst, key) end
    return 0
end
function PalGenetics:ApplyRecord(clean)
    self._defense, self.last_finisher = nil, nil
    for _, key in ipairs({ "id", "owner", "nickname", "species", "nature", "abilities", "shiny", "skills", "learned_skills", "gear", "medals", "career", "bond", "release_at" }) do self[key] = clean[key] end
    self.growth = {}
    for _, key in ipairs({ "stage", "form", "everstone", "rift_affinity", "level", "xp", "xp_today", "xp_day" }) do self.growth[key] = clean[key] end
    self.skill_cooldowns = {}
    for id, seconds in pairs(self.career.skill_cooldowns or {}) do self.skill_cooldowns[id] = GetTime() + seconds end
    self.inst._pal_synergy_after = GetTime() + (self.career.synergy_cooldown or 0)
    self.career.skill_cooldowns, self.career.synergy_cooldown = nil, nil
    self.invalid = nil
    self:RefreshStats()
end
function PalGenetics:RefreshStats()
    if self.invalid then return end
    local inst, c = self.inst, self.inst.components
    local stats = growth.GetStats(inst)
    if not stats then return end
    if c.health and not c.health:IsDead() then
        local percent = c.health:GetPercent()
        c.health:SetMaxHealth(stats.health)
        c.health:SetPercent(percent)
    end
    if c.combat then c.combat:SetDefaultDamage(stats.damage) end
    if c.locomotor then c.locomotor:SetExternalSpeedMultiplier(inst, "pal_genetics", stats.move) end
    if c.planardamage then c.planardamage:SetBaseDamage(stats.planar_damage) end
    if stats.planar_defense > 0 and not c.planardefense and inst.AddComponent then inst:AddComponent("planardefense") end
    if c.planardefense then c.planardefense:SetBaseDefense(stats.planar_defense) end
    -- A legacy save may restore cargo before its mode. Defer a shrink until
    -- those slots are clear instead of spilling their contents on the ground.
    if c.container and c.container.GetNumSlots and c.container:GetNumSlots() ~= stats.pack
        and skills.PackFits(c.container, stats.pack) then
        c.container:Close()
        -- WidgetSetup temporarily unlocks numslots; the property is otherwise read-only.
        local setslots = c.container.SetNumSlots
        if stats.pack < c.container:GetNumSlots() then
            c.container.SetNumSlots = function(container, count) container.numslots = count end
        end
        local success, err = pcall(c.container.WidgetSetup, c.container, "pc_pal_pack_" .. stats.pack)
        c.container.SetNumSlots = setslots
        if not success then error(err, 0) end
    end
    setnet(inst, "_pal_level", stats.level)
    setnet(inst, "_pal_nature", self.nature)
    setnet(inst, "_pal_bond", math.floor(self.bond))
    setnet(inst, "_pc_health", math.ceil(c.health:GetPercent() * 100))
    self:RefreshAppearance(stats)
end
function PalGenetics:RefreshAppearance(stats)
    local inst = self.inst
    local scene = inst._pc_evolution
    if self.invalid or scene and not scene.revealed then return end
    stats = stats or growth.GetStats(inst)
    if not stats then return end
    if not inst.ApplyPalAppearance and inst.Transform then inst.Transform:SetScale(stats.scale, stats.scale, stats.scale) end
    setnet(inst, "_pal_shiny", self.shiny)
    setnet(inst, "_pal_stage", self.growth.stage)
    local origin = self.career and self.career.ascended_from
    local visual = self.growth.form
    if self.growth.stage == "ascended" and origin then
        visual = require("palcraft/appearance").VisualForm(inst.pal_species,
            {stage="ascended", form=visual, ascended_from=origin}) or visual
    end
    -- The replicated field is for rendering; never replace the saved rift ID.
    setnet(inst, "_pal_form", visual)
    setnet(inst, "_pal_everstone", self.growth.everstone)
    setnet(inst, "_pal_visual_scale", math.floor(stats.scale * 100 + .5))
    setnet(inst, "_pal_gear", self.gear or "")
    setnet(inst, "_pal_faction", stats.faction or "")
    setnet(inst, "_pal_rift_affinity", self.growth.rift_affinity or "")
    setnet(inst, "_pal_hot", inst._pal_heated == true)
    if inst.ApplyPalAppearance then inst:ApplyPalAppearance({ species = self.species, stage = self.growth.stage, form = self.growth.form,
        everstone = self.growth.everstone, shiny = self.shiny, scale = stats.scale, gear = self.gear, ascended_from = origin,
        heated = inst._pal_heated == true, rift_affinity = self.growth.rift_affinity, faction = stats.faction }) end
    if inst.RefreshPalGear then inst:RefreshPalGear() end
end
function PalGenetics:InstallCombat()
    local inst, c = self.inst, self.inst.components
    local combat = require("palcraft/pal_combat")
    if self._installed or not c.combat then return end
    self._installed = true
    -- Current DST dispatches normal and area attacks straight to the internal
    -- method. The public method also delegates there, so wrap exactly one.
    local entry = c.combat.GetAttacked_Internal and "GetAttacked_Internal" or "GetAttacked"
    local attacked = c.combat[entry]
    c.combat[entry] = function(component, attacker, damage, weapon, stimuli, spdamage, ...)
        if not inst._pal_calculated_damage then
            local reduction, defense, heavy = combat.Defense(inst)
            if damage and heavy and damage >= c.health.maxhealth * 0.15 then
                damage = damage * (1 - heavy.value)
                inst._pal_combat_buffs[heavy.id].spent = true
            end
            damage = damage and damage * (1 - reduction) or damage
            local base_defense = growth.GetStats(inst).planar_defense
            if spdamage and spdamage.planar and defense > base_defense then
                local modified = {}
                for k, v in pairs(spdamage) do modified[k] = v end
                modified.planar = math.max(0, modified.planar - (defense - base_defense))
                spdamage = modified
            end
            if stimuli == "electric" then damage = damage and damage * traits.GetEffect(inst, "lightning_damage") end
            local item = gear.GetModifiers(inst)
            if stimuli == "fire" and (item.fire_immune or traits.GetEffect(inst, "light_burn_immune") and (damage or 0) <= c.health.maxhealth * 0.02) then damage = 0 end
            if stimuli == "acid" and (item.acid_immune or inst.pal_species.cleanse) then damage = 0 end
            for _, buff in pairs(inst._pal_combat_buffs or {}) do
                if buff.until_time > GetTime() and buff.projectile_dodge and weapon and weapon.HasTag and weapon:HasTag("projectile") then return false end
            end
        end
        return attacked(component, attacker, damage, weapon, stimuli, spdamage, ...)
    end
    local calc = c.combat.CalcDamage
    if calc then
        c.combat.CalcDamage = function(component, target, weapon, multiplier, ...)
            if not target then return calc(component, target, weapon, multiplier, ...) end
            if rules.Disengaged(inst) or growth.GetStats(inst).mode ~= "combat" or target:HasTag("alwaysblock")
                or inst._pal_defense and not combat.CanTarget(inst, target) then return 0, nil end
            if weapon then return calc(component, target, weapon, multiplier, ...) end
            local _, parts = combat.ComputeDamage(inst, target, inst.pal_species.damage, nil, multiplier)
            return parts.raw_physical, parts.raw_planar > 0 and { planar = parts.raw_planar } or nil
        end
    end
    inst:ListenForEvent("attacked", function(_, event) combat.OnAttacked(inst, event) end)
    inst:ListenForEvent("onhitother", function(_, event)
        if rules.Disengaged(inst) then return end
        local target = event and event.target
        if target and inst.pal_species.night_lifesteal then
            local ctx = require("palcraft/ecology").Context(inst)
            if ctx.night or ctx.cave then c.health:DoDelta((event.damage or 0) * inst.pal_species.night_lifesteal, true, "pal_bat_drain") end
        end
        if target and gear.GetModifiers(inst).ricochet and not inst._pal_ricochet then
            inst._pal_ricochet = true
            for _, enemy in ipairs(combat.EnemiesNear(inst, target, 3)) do
                if enemy ~= target then
                    local _, parts = combat.ComputeDamage(inst, enemy, inst.pal_species.damage * 0.3)
                    combat.DealDamage(inst, enemy, parts)
                    break
                end
            end
            inst._pal_ricochet = nil
        end
    end)
end
function PalGenetics:Tick()
    local inst, c = self.inst, self.inst.components
    if self.invalid or not c.health or c.health:IsDead() or inst:IsAsleep() then return end
    local combat = require("palcraft/pal_combat")
    self:WatchOwner()
    local ctx = require("palcraft/ecology").Context(inst)
    if inst.pal_species.temperature_forms then
        local heated = ctx.temperature >= 50 or ctx.near_heat == true
        if inst._pal_heated ~= heated then
            inst._pal_heated = heated
            inst:PushEvent("pal_temperature_form", { heated = heated, form = heated and "hot" or "cool" })
        end
    end
    if inst.pal_species.cleanse then
        for _, ally in ipairs(combat.Allies(inst, 4)) do combat.Cleanse(ally, true) end
    end
    combat.UpdateOrder(inst)
    local item = gear.GetModifiers(inst)
    if item.regeneration and c.health:GetPercent() < 1 then c.health:DoDelta(item.regeneration * 2, true, "pal_gear_regen") end
    local stats = growth.GetStats(inst)
    if inst.Light then
        local light = stats.ecology.light and (inst.pal_species.permanent_light or ctx.night or ctx.cave)
        inst.Light:Enable(light == true)
    end
    if stats.mode == "combat" and not (inst.pal_combat_order and inst.pal_combat_order.type == "retreat") then
        for _, id in ipairs(skills.AutoOrder(self)) do
            local d = skills.Skills[id]
            if d.category ~= "life" and d.trigger ~= "passive"
                and skills.RequestSkill(inst, id, c.combat and c.combat.target, { auto = true }) then break end
        end
    end
    self:RefreshStats()
end
function PalGenetics:OnSave()
    return record.FromInst(self.inst, nil, "unbound") or record.FromInst(self.inst, 1, "unbound")
end
function PalGenetics:OnLoad(data)
    local clean = record.Validate(data)
    if not clean then self.invalid = true return end
    self:ApplyRecord(clean)
    self.inst:DoTaskInTime(0, function() self:RefreshStats() end)
end
function PalGenetics:OnRemoveFromEntity()
    if self._synergy_owner then
        self.inst:RemoveEventCallback("onhitother", self._owner_attack, self._synergy_owner)
        self.inst:RemoveEventCallback("attacked", self._owner_attacked, self._synergy_owner)
    end
    if self._init then self._init:Cancel() end
    if self._task then self._task:Cancel() end
end
function PalGenetics:WatchOwner()
    local companion = self.inst.components.pal_companion
    local owner = companion and companion:GetOwnerPlayer()
    if owner == self._synergy_owner then return end
    if self._synergy_owner then
        self.inst:RemoveEventCallback("onhitother", self._owner_attack, self._synergy_owner)
        self.inst:RemoveEventCallback("attacked", self._owner_attacked, self._synergy_owner)
    end
    self._synergy_owner = owner
    if not owner then return end
    local combat = require("palcraft/pal_combat")
    self._owner_attack = function(_, event)
        if not event or not event.target then return end
        local time = GetTime()
        self._owner_combo = (self._owner_combo_time or 0) + 3 >= time and (self._owner_combo or 0) + 1 or 1
        self._owner_combo_time = time
        if self._owner_combo >= 2 then combat.TrySynergy(owner, event.target, "combo") end
        local weapon = event.weapon
        if weapon then
            owner.pal_weapon_element = weapon.pal_element or ({ firestaff = "fire", icestaff = "ice", nightstick = "thunder" })[weapon.prefab]
            if owner.pal_weapon_element then combat.TrySynergy(owner, event.target, "elemental") end
        end
    end
    self._owner_attacked = function(_, event)
        if event and (event.damage or 0) >= owner.components.health.maxhealth * 0.15 then combat.TrySynergy(owner, event.attacker, "heavy_hit") end
        if event and self:Has("loyal_guard") and owner.components.health:GetPercent() < 0.5 and combat.CanTarget(self.inst, event.attacker) then
            local c = self.inst.components
            if c.locomotor then c.locomotor:GoToPoint(owner:GetPosition()) end
            if c.combat then c.combat:SetTarget(event.attacker) end
            self.inst:PushEvent("pal_loyal_guard", { owner = owner, target = event.attacker })
        end
    end
    self.inst:ListenForEvent("onhitother", self._owner_attack, owner)
    self.inst:ListenForEvent("attacked", self._owner_attacked, owner)
end
return PalGenetics
