local catalog = require("palcraft/career_data")
local strings = require("palcraft/strings")
local M = {}
local notices = {
    hungry = { "ration", "我饿了，有吃的吗？", "手持适口食物左键投喂，或给食槽添饭。" },
    injured = { "heart", "伤得不轻，我想歇一会儿。", "先脱离危险，安排回窝或温泉休息。" },
    tired = { "bed", "想回窝睡一觉。", "睡满一夜恢复心情与生命。" },
    storage_full = { "storage", "这批货送不进去了。", "检查授权仓空位与库存上限。" },
    blocked = { "alert", "这条路走不通。", "检查路障、水面和工作区域。" },
    raw_materials = { "supply", "原料还没备齐。", "检查原料、燃料与仓库保留底线。" },
}
function M.Update(pet)
    local c = pet.components
    if not pet:IsValid() or pet:IsAsleep() or not c.pal_companion.owner or c.health:IsDead() then return end
    local w, career, needs = c.pal_worker, c.pal_career, c.pal_sanity
    local key = needs.hunger < 30 and "hungry" or c.health:GetPercent() < .3 and "injured"
        or needs.mood < 20 and "tired" or notices[career.status] and career.status
    local note = notices[key]
    local task = w.quick or w.job
    local role = career.profile.duty_role or task and task.kind or pet.pal_species.primary
    local icon = note and note[1] or (role == "deliver" and "cargo" or role)
    local duty = w.standby and "待命" or w.followonly and "随行" or catalog.RoleNames[role] or "自动分工"
    local label = duty .. " · " .. (catalog.Status[career.status] or "等待派工")
    local advice = note and note[3] or career.detail or "空手右键打开四象限菜单"
    if pet._pc_activity then pet._pc_activity:set(icon or "paw") end
    if pet._pc_advice then pet._pc_advice:set(advice) end
    if pet._pc_order then pet._pc_order:set(label) end
    local owner, now = c.pal_companion:GetOwnerPlayer(), GetTime()
    if not owner or owner:GetDistanceSqToInst(pet) > 22 ^ 2
        or not require("palcraft/activity_log").CanNotify(pet, false) then return end
    if (pet._pc_voice_after or 0) > now or (owner._pc_voice_after or 0) > now then return end
    if key and pet._pc_spoken ~= key then
        career:Emote(note[2], true)
        pet._pc_spoken = key
    elseif not key and pet._pc_spoken then
        career:Emote("好多了，谢谢你。", true)
        pet._pc_spoken = nil
    elseif not key and not w.working and (pet._pc_habit_after or 0) <= now then
        career:Emote(strings.PersonalityBubbles[c.pal_genetics.nature], false)
        pet._pc_habit_after = now + 480
    else return end
    owner._pc_voice_after, pet._pc_voice_after = now + 5, now + 90
end
return M
