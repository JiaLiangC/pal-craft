local catalog = require("palcraft/career_data")
local M = {}

-- IDs contain only letters, digits, underscores and dashes. Empty fields mean
-- base range / keep the shared destination. No intermediate RPC changes a job.
function M.Encode(role, pal, area, destination)
    return table.concat({ role, pal.station_id or "", area and area.id or "",
        area and area.destination or "", destination or "" }, ":")
end

function M.Apply(base, player, pet, payload)
    local role, previous, site, oldbox, box = payload:match("^(%a+):([^:]*):([^:]*):([^:]*):([^:]*)$")
    if not role then return "请重新选择工作。" end
    for _, id in ipairs({ previous, site, oldbox, box }) do
        if id ~= "" and not catalog.ValidID(id) then return "工作安排已失效，请重新选择。" end
    end
    local worker, career = pet.components.pal_worker, pet.components.pal_career
    if role ~= "auto" and (not pet.pal_species.skills[role] or worker:Level(role) <= 0) then
        return "这位伙伴不会这项工作。"
    end
    local current = career:GetStation()
    local station = current and current.components.pal_workplace
    if (station and station.id or "") ~= previous then return "岗位刚刚有变化，请重新安排。" end
    local routes = require("palcraft/routes")
    local zone
    if site ~= "" then
        local post = require("palcraft/registry").Station(site)
        if not routes.Managed(base, post) or not post.components.pal_workplace.configurable then
            return "岗位牌已失效，请重新选择范围。"
        end
        zone = post.components.pal_workplace
        if (zone.destination or "") ~= oldbox then return "收货箱刚刚有变化，请重新选择。" end
    end
    if box ~= "" then
        if not zone or player.userid ~= base.owner then return "只有营地主人能更改区域收货箱。" end
        if not require("palcraft/logistics").Find(base, box) then return "收货箱已失效，请重新选择。" end
    end
    local ok, reason = worker:SetFollowOnly(false, base.inst)
    if not ok then return require("palcraft/strings").Messages[reason] or "请检查驻守名额和后勤余量。" end
    career:SetDuty(role, role == "auto" and "auto" or "only")
    if zone then
        zone:Assign(pet, false)
        if box ~= "" then zone.destination = box end
    elseif station and station.configurable then
        career:ClearArea()
    end
    routes.Refresh(base, pet)
    base:Dispatch()
    return career:Name() .. " · " .. (catalog.RoleNames[role] or "自动分工") .. " · "
        .. (zone and routes.Name(zone) or "基地范围") .. "。 " .. career:StatusText()
end
return M
