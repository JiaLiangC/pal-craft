local catalog = require("palcraft/career_data")
local balance = require("palcraft/balance")
local M = {}

local jobs = {
    going_rest = "bed", resting = "bed", breaktime = "bed", food = "ration", eating = "ration",
    combat = "guard", follow = "paw", deliver = "cargo", fetching = "plant",
}
local notices = {
    broken = { "brain", "我有点撑不住了……", "用高理智料理安抚，或安排温泉休养。", "好多了，谢谢你。" },
    injured = { "heart", "伤得不轻，我想歇一会儿。", "生命不足三成。先脱离危险，补充食物。", "伤好些了。" },
    starving = { "ration", "饿得走不动了……", "拿食物右键投喂，或给食槽添合适的食物。", "肚子总算不叫了。" },
    hungry = { "ration", "我饿了，有吃的吗？", "拿食物右键投喂，或在食槽备好食物。", "吃饱了！" },
    empty = { "ration", "饭盆里没吃的了！", "把适口食物放进食槽，或直接投喂。", "有饭吃了！" },
    unsuitable = { "ration", "这顿饭不太合适……", "换适口食物，或在生活保障调低伙食要求。", "这顿正合适。" },
    feeder = { "ration", "我还没找到饭盆。", "在营地建食槽，或拿食物右键投喂。", "有吃的了！" },
    sanity = { "brain", "我好像听见了什么……", "理智过低，请安排休养或投喂安抚料理。", "头脑清醒多了。" },
    fatigue = { "alert", "别再加班了，我快撑不住了。", "过劳风险：调低工作强度，安排休养。" },
    maintenance = { "toolkit", "工具得修一修了。", "补给仓需要维护物资。", "东西补齐了！" },
    kit = { "supply", "战备快接不上了，得补货。", "每份战备：木头×2、石头×1、草×2。", "补给带上了！" },
    exhausted = { "supply", "战备用完了，得先回营。", "请回营补给。每份需木头×2、石头×1、草×2。", "战备补上了！" },
    strike = { "alert", "先让我缓一缓，再干活。", "检查后勤和食槽，供给恢复后需要时间休养。", "我又能干活啦。" },
    capacity = { "alert", "营地顾不过来了。", "后勤不足，请升级基地或减少驻守人数。" },
    blocked = { "alert", "这条路走不通！", "请检查路障和水面，调整地点后重试。", "路通了！" },
    storage_full = { "storage", "这批货送不进去了。", "检查收货箱的空位、过滤和库存上限。", "又能送货了。" },
    seed = { "plant", "这棵树没补上，缺树种。", "把树种放在允许取用的补给箱。" },
    plant = { "plant", "找不到能播的种子。", "补给箱需要种子；检查取用权限和保留量。", "种子有了！" },
    wood_target = { "storage", "木头够用啦，先歇会儿。", "木材已达目标，可在工作分配调整。" },
    sapling = { "chop", "等小树再长长吧。", "只砍成熟树，可更换伐木区。" },
    raw_materials = { "supply", "材料没备齐。", "检查工作设施的原料和燃料。" },
}
local personality = {
    foodie = { hungry = "能来口好吃的吗？", empty = "碗底都舔干净了！" },
    homebody = { injured = "想回窝里养养伤。", blocked = "绕了好久，还是回不去。" },
    timid = { injured = "疼……先躲一躲吧。", sanity = "你也听见那个声音了吗？" },
    tidy = { storage_full = "箱子该整理一下啦！" },
    gregarious = { hungry = "大家开饭了吗？" },
    hardy = { hungry = "随便来一口就行！", injured = "得包扎一下，再上路。" },
}
local function missingFood(base, pet)
    if not base then return "hungry" end
    local result = "feeder"
    for _, station in ipairs(base.candidates) do
        if station:IsValid() and station.components.pal_feeder and station.components.container
            and require("palcraft/access").CanShare(station, pet) then
            result = "empty"
            if next(station.components.container.slots) then return "unsuitable" end
        end
    end
    return result
end

local function issue(pet, base, role, now)
    local c = pet.components
    local w, s, u = c.pal_worker, c.pal_sanity, c.pal_upkeep
    local status = c.pal_career.status
    if s.stage == "broken" then return "broken" end
    if s.hunger < 10 then return "starving" end
    if c.health:GetPercent() < .3 then return "injured" end
    if s.sanity < 20 then return "sanity" end
    if s.shadow_risk then return "fatigue" end
    if status == "blocked" then return "blocked" end
    if s.hunger < 80 and (status == "no_food" or w.meal_missing) then
        if not base and w.in_routine then base = require("palcraft/rest_schedule").Base(w) end
        if base then return missingFood(base, pet) end
    end
    if s.hunger < 30 and status ~= "food" and status ~= "eating" then return "hungry" end
    if u.maintenance_due then
        return "maintenance", "补给仓需要：" .. balance.CostText(balance.Species(pet.pal_species.id).maintenance)
    end
    if u.over_capacity then return "capacity" end
    if u.state >= 2 then return "strike" end
    if w.standby then return end
    if (u.data.kit_shortage or 0) > 0 and (not base or base.readiness ~= "rest")
        and require("palcraft/readiness").Describe(pet).eligible then
        return u.data.kit_shortage >= 1 and "exhausted" or "kit"
    end
    if status == "storage_full" then return status, c.pal_career.detail end
    if base and base.replant and pet._pc_seed_missing and now < pet._pc_seed_until then
        local seed = STRINGS.NAMES[string.upper(pet._pc_seed_missing)] or pet._pc_seed_missing
        return "seed", "这次没能补种。请在补给仓放入" .. seed .. "。"
    end
    if base and status == "no_target" and role == "plant" and not base:SeedSource() then return "plant" end
    if status == "raw_materials" or status == "sapling" or status == "wood_target" then return status end
end

-- Only acknowledge a recovery after a stable change, not while a worker is retrying.
local function speak(pet, owner, key, now)
    local c, old = pet.components, pet._pc_spoken
    if not owner or not owner:IsValid() or owner:HasTag("playerghost") or owner:GetDistanceSqToInst(pet) > 22 ^ 2 then
        pet._pc_spoken, pet._pc_quiet_since = nil, nil
        return
    end
    if old == key then pet._pc_quiet_since = nil return end
    local text
    if key then
        pet._pc_quiet_since = nil
        local variants = personality[c.pal_career.profile.personality]
        text = variants and variants[key] or notices[key][2]
        if (pet._pc_repeat and pet._pc_repeat[key] or 0) > now then return end
    elseif old then
        pet._pc_quiet_since = pet._pc_quiet_since or now
        if now - pet._pc_quiet_since < 8 then return end
        if (old == "storage_full" or old == "blocked" or old == "plant") and not c.pal_worker.working
            or (old == "hungry" or old == "empty" or old == "feeder" or old == "unsuitable") and c.pal_sanity.hunger < 50
            or (old == "kit" or old == "exhausted") and (c.pal_upkeep.data.kit or 0) <= 0 then
            pet._pc_spoken = nil
            return
        end
        text = notices[old][4]
        if not text or now - pet._pc_quiet_since > 20 then pet._pc_spoken = nil return end
    end
    if (owner._pc_voice_after or 0) > now or (pet._pc_voice_after or 0) > now then return end
    if c.talker:IsTalking() then return end
    c.pal_career:Emote(text, true)
    owner._pc_voice_after, pet._pc_voice_after = now + 5, now + 12
    pet._pc_spoken = key
    if key then
        pet._pc_repeat = pet._pc_repeat or {}
        pet._pc_repeat[key] = now + 90
    end
end

function M.Update(pet)
    local c = pet.components
    if not pet:IsValid() or not c.pal_companion.owner or c.health:IsDead() or c.pal_sanity:IsShadow() then return end
    local w, career, now = c.pal_worker, c.pal_career, GetTime()
    local station, base = career:GetStation(), career:GetBase()
    local role = station and station.components.pal_workplace:RoleFor(pet) or career.profile.duty_role
    local task = w.quick or w.job
    local key, advice = issue(pet, base, role, now)
    local note = notices[key]
    local icon = note and note[1] or jobs[career.status] or (task and catalog.RoleNames[task.kind] and task.kind) or role or pet.pal_species.primary
    if icon == "deliver" then icon = "cargo" end
    local duty = w.standby and "待命" or (w.followonly and "随行" or catalog.RoleNames[role] or "自动分工")
    if w.in_routine and w:NightRestDue() then duty = "夜间休息" end
    local label = duty .. " · " .. (catalog.Status[career.status] or "等待派工")
    if task and catalog.RoleNames[task.kind] and task.kind ~= role and task.kind ~= "deliver" then
        label = label .. "：" .. catalog.RoleNames[task.kind]
    end
    local cargo = require("palcraft/items").InventoryCount(pet)
    if cargo > 0 then label = label .. " · 携货 " .. cargo end
    advice = advice or (note and note[3]) or career.detail or "空手右键下令"
    if pet._pc_activity:value() ~= icon then pet._pc_activity:set(icon) end
    if pet._pc_advice:value() ~= advice then pet._pc_advice:set(advice) end
    if pet._pc_order:value() ~= label then pet._pc_order:set(label) end
    speak(pet, c.pal_companion:GetOwnerPlayer(), key, now)
end
return M
