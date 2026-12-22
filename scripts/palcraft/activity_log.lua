local catalog = require("palcraft/career_data")
local M = {}
local urgent = { hit=true, death=true, boss_aoe=true, danger=true, camp_alarm=true }
function M.Urgent(entry)
    return entry.urgent or urgent[entry.kind]
end
function M.Camp(entry)
    return entry.kind == "camp_alarm" or entry.kind == "camp_clear"
end
local namespace, serial = nil, 0
function M.CanNotify(pet, urgent)
    local owner = pet.components.pal_companion and pet.components.pal_companion.owner
    local player
    for _, candidate in ipairs(AllPlayers or {}) do if candidate.userid == owner then player = candidate break end end
    local settings = player and player._pc_ui_preferences
        or TheWorld.components.pal_society and TheWorld.components.pal_society.notifications[owner]
    if not settings then return true end
    local g = pet.components.pal_genetics
    return settings.mode ~= "silent" and not (g and settings.muted[g.id])
        and (settings.mode ~= "urgent" or urgent == true)
end

local causes = {
    pal_starvation = "饿死", hunger = "饿死", starvation = "饿死",
    fire = "被火烧死", burn = "被火烧死", burning = "被火烧死",
    cold = "冻死", hot = "过热死亡", freezing = "冻死", overheating = "过热死亡",
    drowning = "溺水死亡", darkness = "死于黑暗", lightning = "遭雷击死亡",
    explosion = "死于爆炸", poison = "中毒死亡",
}

local function displayName(entity, prefab)
    if entity then
        if entity.components and entity.components.pal_career then return entity.components.pal_career:Name() end
        if entity.GetDisplayName and entity:IsValid() then
            local name = entity:GetDisplayName()
            if type(name) == "string" and name ~= "" and #name <= 72 then return name end
        end
        prefab = entity.prefab or prefab
    end
    if type(prefab) == "string" and STRINGS and STRINGS.NAMES then
        local name = STRINGS.NAMES[prefab:upper()]
        if type(name) == "string" and #name <= 72 then return name end
    end
end

function M.DeathCause(event)
    local cause = event and event.cause
    local reason = type(cause) == "string" and causes[cause:lower()]
    if reason then return reason end
    local killer = displayName(event and event.afflicter, cause)
    return killer and ("被" .. killer .. "击杀") or "死因不明"
end

local function send(pet, kind, text, group)
    local c = pet.components
    local owner = c.pal_companion and c.pal_companion.owner
    if not namespace or not owner or not c.pal_career or not CLIENT_MOD_RPC or not CLIENT_MOD_RPC[namespace] then return end
    local rpc = CLIENT_MOD_RPC[namespace].PC_ACTIVITY
    if not group or not group.seq then
        serial = serial + 1
        if group then group.seq = tostring(serial) end
    end
    local x, _, z = pet.Transform:GetWorldPosition()
    SendModRPCToClient(rpc, owner, c.pal_career.profile.id, c.pal_career:Name(), kind, text,
        (TheWorld.state.cycles or 0) + 1, x, z, group and group.seq or tostring(serial),
        group and group.count or 1, pet.GUID)
end

function M.Learned(pet, event)
    local genes = pet.components.pal_genetics
    local skills = require("palcraft/pal_skills")
    local skill = event and skills.Skills[event.skill]
    if not genes or not skill or not skills.Knows(pet, skill.id) then return end
    local status = "当前未装"
    for i, id in ipairs(genes.skills or {}) do
        if id == skill.id then
            status = (skills.ActivePreset(pet) == "camp" and "营地" or "冒险") .. "第" .. i .. "槽"
            break
        end
    end
    send(pet, "learned", "学会" .. skill.name .. " · " .. status)
end

function M.Transformed(pet, event)
    if not event then return end
    if event.learned then return M.Learned(pet, { skill = event.learned }) end
    local form = require("palcraft/species").Form(pet.pal_species.id, event.form)
    local name = form and form.name or (event.stage == "ascended" and "裂隙升华" or "正式进化")
    send(pet, "growth", name .. " · 已学招式保留")
end

function M.Defense(base, player, text, active)
    local rpc = namespace and CLIENT_MOD_RPC and CLIENT_MOD_RPC[namespace] and CLIENT_MOD_RPC[namespace].PC_ACTIVITY
    if not rpc or not TheWorld.ismastersim or not player:IsValid() or not base:IsMember(player.userid) then return false end
    serial = serial + 1
    local x, _, z = base.inst.Transform:GetWorldPosition()
    SendModRPCToClient(rpc, player.userid, base.id, "营地", active and "camp_alarm" or "camp_clear", text,
        (TheWorld.state.cycles or 0) + 1, x, z, tostring(serial), 1, base.inst.GUID)
    return true
end

function M.Attacked(pet, event)
    local c = pet.components
    -- DST fires death before attacked for the killing blow.
    if not c.pal_career or c.pal_career.loss_recorded or c.health:IsDead() then return end
    local attacker, now = event and event.attacker, GetTime()
    local id = attacker and attacker.GUID or 0
    local group = pet._pc_hits
    if not group or group.source ~= id or now - group.time > 5 then
        group = {source = id, count = 0}
        pet._pc_hits = group
    end
    group.time, group.count = now, group.count + 1
    local name = displayName(attacker)
    local hp = math.ceil(c.health.currenthealth)
    local danger = hp <= c.health.maxhealth * .25 and "危急 " or ""
    send(pet, "hit", (name and ("遭" .. name .. "攻击") or "遭到攻击")
        .. " · " .. danger .. hp .. "/" .. math.ceil(c.health.maxhealth), group)
end

local warnings = {
    no_food = "找不到食物，检查食槽", storage_full = "无法交货，检查收货箱",
    blocked = "道路受阻，检查入口", shortage = "补给不足，检查补给箱",
    raw_materials = "缺少生产原料",
    no_home = "找不到空窝", home_far = "住所太远", protected = "树木在禁伐区",
    out_of_zone = "目标超出工作范围", wood_target = "木材已够，暂停伐木",
    no_target = "范围内没有工作目标",
}

function M.Status(career, code, detail)
    local message = code == "blocked" and detail or warnings[code]
    if not message or career.loss_recorded or (code == "no_target" and not career.profile.duty_role) then return end
    local now = GetTime()
    career.notices = career.notices or {}
    local key = code == "blocked" and message or code
    if now < (career.notices[key] or 0) then return end
    career.notices[key] = now + 60
    send(career.inst, code == "wood_target" and "info" or "warn", message)
end

function M.Needs(pet)
    local c = pet.components
    local needs = c.pal_sanity
    if not c.pal_career or c.pal_career.loss_recorded or c.health:IsDead() then return end
    local level = needs.hunger <= 0 and 2 or needs.hunger < 30 and 1 or 0
    if level > (needs.log_hunger or 0) then
        send(pet, "warn", level == 2 and "已经断粮，尽快喂食" or "饿了，检查食槽")
    end
    needs.log_hunger = level
    if needs.mood < 20 and not needs.log_mood then
        needs.log_mood = true
        send(pet, "warn", "心情低落，安排睡觉或温泉休息")
    elseif needs.mood >= 30 then needs.log_mood = nil end
    local low = c.health.currenthealth <= c.health.maxhealth * .25
    if low and not needs.log_health and (not pet._pc_hits or GetTime() - pet._pc_hits.time > 5) then
        send(pet, "warn", "生命不足四分之一，尽快救治")
    end
    if low then needs.log_health = true
    elseif c.health.currenthealth > c.health.maxhealth * .35 then needs.log_health = nil end
end

local alerts = { loss = true }
function M.Journal(pet, event, detail)
    if event == "death" then
        send(pet, "death", detail or "死因不明")
    elseif catalog.Events[event] and event ~= "meal" then
        send(pet, alerts[event] and "warn" or "info", catalog.Events[event] .. (detail and " · " .. detail or ""))
    end
end

function M.Install(env)
    namespace = env.modname
    env.AddClientModRPCHandler(namespace, "PC_ACTIVITY", function(id, name, kind, text, day, x, z, seq, count, guid)
        local controls = ThePlayer and ThePlayer.HUD and ThePlayer.HUD.controls
        if not controls or not controls.topright_root then return end
        if not controls.pc_eventlog then
            controls.pc_eventlog = controls.topright_root:AddChild(require("widgets/pceventlog")())
        end
        controls.pc_eventlog:Push({id = id, name = name, kind = kind, text = text, day = day,
            x = x, z = z, seq = seq, count = count, guid = guid})
    end)
end
return M
