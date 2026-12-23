local logistics = require("palcraft/logistics")
local fields = { "losses", "order", "archive", "mutation_pity", "guide_seen", "guide_order", "boss_global", "boss_personal",
    "species_seen", "collection", "tribute_weeks", "tribute_crates", "tribute_redeemed", "mentors", "lessons", "duos", "ink_kills",
    "strays", "stray_days", "breeding_locks", "notifications", "invitations", "winter_records" }
local PalSociety = Class(function(self, inst)
    self.inst, self.revivals, self.stray_entities = inst, {}, {}
    for _, field in ipairs(fields) do self[field] = {} end
    self._player_listeners = {}
    self._onplayer = function(_, event)
        local player = event and (event.player or event.inst) or nil
        if event and event.userid then player = event end
        if player then self:ObservePlayer(player) end
    end
    inst:ListenForEvent("ms_playerspawn", self._onplayer)
    inst:ListenForEvent("entity_death", function(_, event)
        if event then require("palcraft/pal_world_loop").ObserveBossDeath(event.inst or event.victim, event.afflicter or event.killer) end
    end)
    inst:DoTaskInTime(0, function() for _, player in ipairs(AllPlayers or {}) do self:ObservePlayer(player) end end)
    self.seen_task = inst:DoPeriodicTask(10, function()
        local species, loop = logistics.Optional("species"), require("palcraft/pal_world_loop")
        if not species or not species.FromWild then return end
        for _, player in ipairs(AllPlayers or {}) do
            if player:IsValid() and player.userid and not player:HasTag("playerghost") then
                local x, y, z = player.Transform:GetWorldPosition()
                local found = TheSim:FindEntities(x, y, z, 30, nil, { "INLIMBO", "FX", "DECOR" })
                for i = 1, math.min(512, #found) do
                    local def = species.FromWild(found[i].prefab, found[i])
                    if def then loop.MarkSpeciesSeen(player.userid, def.id) end
                end
            end
        end
    end)
end)
function PalSociety:ObservePlayer(player)
    if self._player_listeners[player] or not player.ListenForEvent then return end
    local hit = function(_, event) if event and event.target then player._pal_boss_target = event.target end end
    local killed = function(_, event) require("palcraft/pal_world_loop").ObserveBossDeath(event and event.victim, player) end
    player:ListenForEvent("onattackother", hit)
    player:ListenForEvent("killed", killed)
    local inspect = function(_, event)
        local target = event and event.target
        local def = target and require("palcraft/species").FromWild(target.prefab, target)
        if def then require("palcraft/pal_world_loop").MarkSpeciesSeen(player.userid, def.id) end
    end
    player:ListenForEvent("oninspectother", inspect)
    local function built(_,event)
        local item=event and event.item
        if not item or (item.prefab~="boards" and item.prefab~="cutstone") then return end
        local site=require("palcraft/access").BaseFor(player,player.userid)
        if site then
            local material=item.prefab=="boards" and "log" or "rocks"
            require("palcraft/camp_progress").Process(site.components.pal_base_terminal,{[material]=true},item.prefab)
        end
    end
    player:ListenForEvent("builditem",built)
    self._player_listeners[player] = { hit = hit, killed = killed, inspect = inspect, built=built }
end
function PalSociety:RecordLoss(id)
    if type(id) ~= "string" or self.losses[id] then return end
    self.losses[id] = TheWorld.state.cycles or 0
    self.order[#self.order + 1] = id
end
function PalSociety:ClearLoss(id)
    self.losses[id] = nil
    for i = #self.order, 1, -1 do if self.order[i] == id then table.remove(self.order, i) end end
    for _, entry in ipairs(self.archive) do if entry.id == id then entry.returned = true end end
end
function PalSociety:RecordDeparture(career, owner, species, reason, cause)
    if not owner then return end
    local profile = career and (career.profile or career) or {}
    self.archive[#self.archive + 1] = { id = profile.id, name = profile.nickname, owner = owner, species = species,
        reason = reason, cause = type(cause) == "string" and cause or nil, day = TheWorld.state.cycles or 0 }
    while #self.archive > 256 do table.remove(self.archive, 1) end
end
function PalSociety:MutationMisses(owner) return self.mutation_pity[owner] or 0 end
function PalSociety:RecordMutation(owner, success)
    if type(owner) ~= "string" then return end
    self.mutation_pity[owner] = success and 0 or math.min(9, self:MutationMisses(owner) + 1)
end
function PalSociety:SetNotifications(userid, mode, palid, muted)
    if type(userid) ~= "string" then return false end
    self.notifications[userid] = self.notifications[userid] or { mode = "normal", muted = {} }
    local data = self.notifications[userid]
    if mode then
        if mode ~= "normal" and mode ~= "urgent" and mode ~= "silent" then return false end
        data.mode = mode
    end
    if type(palid) == "string" then data.muted[palid] = muted == true and true or nil end
    return true
end
function PalSociety:MayInvite(baseid, userid, palid)
    local settings = self.notifications[userid]
    return baseid ~= nil and (not settings or settings.mode == "normal"
        and not (settings.muted and settings.muted[palid]))
        and self.invitations[baseid] ~= (TheWorld.state.cycles or 0)
end
function PalSociety:CanInvite(baseid, userid, palid)
    if not self:MayInvite(baseid, userid, palid) then return false end
    self.invitations[baseid] = TheWorld.state.cycles or 0
    return true
end
function PalSociety:OnSave()
    local saved, refs = { version = 4, revivals = require("palcraft/revival").Save(self), stray_refs = {} }, {}
    for _, field in ipairs(fields) do saved[field] = logistics.Copy(self[field]) end
    for id, entity in pairs(self.stray_entities) do
        if entity:IsValid() then saved.stray_refs[id] = entity.GUID refs[#refs + 1] = entity.GUID end
    end
    return saved, refs
end
function PalSociety:OnLoad(saved)
    if type(saved) ~= "table" or saved.version ~= 4 then return end
    for _, field in ipairs(fields) do if type(saved[field]) == "table" then self[field] = logistics.Copy(saved[field]) end end
    self.revivals = require("palcraft/revival").Load(saved.revivals)
    self._stray_refs = saved.stray_refs
end
function PalSociety:LoadPostPass(ents)
    for id, guid in pairs(self._stray_refs or {}) do
        local entry = ents[guid]
        if entry and entry.entity then
            self.stray_entities[id] = entry.entity
            entry.entity._pal_stray_base = id
            entry.entity:AddTag("pal_stray")
            entry.entity:AddTag("notarget")
            if entry.entity.components.combat then
                entry.entity.components.combat:SetTarget(nil)
                entry.entity.components.combat:SetDefaultDamage(0)
                entry.entity.components.combat:SetRetargetFunction(2, function() return nil end)
                entry.entity.components.combat:SetKeepTargetFunction(function() return false end)
            end
            require("palcraft/pal_world_loop").ScheduleStrayExpiry(id, entry.entity)
        else self.strays[id] = nil end
    end
    self._stray_refs = nil
end
function PalSociety:OnRemoveFromEntity()
    if self.seen_task then self.seen_task:Cancel() self.seen_task = nil end
    for player, callbacks in pairs(self._player_listeners) do
        if player:IsValid() then
            player:RemoveEventCallback("onattackother", callbacks.hit)
            player:RemoveEventCallback("killed", callbacks.killed)
            player:RemoveEventCallback("oninspectother", callbacks.inspect)
            player:RemoveEventCallback("builditem", callbacks.built)
        end
    end
    self._player_listeners = {}
end
return PalSociety
