-- Standing orders persist intent, not speculative quantities. Each observation
-- reconstructs the balance from the live camp, leases and cargo.
local logistics = require("palcraft/logistics")
local identity = require("palcraft/career_data")
local M = {}
local products = { "log", "rocks", "fish", "meatballs", "pc_pal_ration", "healingsalve", "honey", "silk", "ice" }
local supported = {}
for _, id in ipairs(products) do supported[id] = true end
local manual = { pc_pal_ration=true, healingsalve=true, silk=true }
local ingredients = { berries={"meatballs","pc_pal_ration"}, seeds={"pc_pal_ration"}, rocks={"healingsalve"} }
local empty = {}
local maxRevision = 4294967295

local function integer(n, limit)
    return type(n) == "number" and n >= 1 and n <= limit and n % 1 == 0
end

local function member(base, row)
    return row and type(row.owner) == "string" and #row.owner > 0 and #row.owner <= 128 and base:IsMember(row.owner)
end

function M.Load(base, saved)
    local book = {base=base.id, revision=1, orders={}}
    base.production_ledger = book
    if type(saved) ~= "table" or saved.base ~= base.id or type(saved.orders) ~= "table"
        or not integer(saved.revision, maxRevision) then return end
    book.revision = saved.revision
    local seen = {}
    for _, prefab in ipairs(products) do
        local row = saved.orders[prefab]
        if type(row) == "table" and member(base,row) and row.prefab == prefab
            and identity.ValidID(row.id) and #row.id <= 80 and not seen[row.id]
            and integer(row.revision, book.revision) and integer(row.target, 999) then
            seen[row.id] = true
            book.orders[prefab] = {id=row.id, prefab=prefab, owner=row.owner, target=row.target, revision=row.revision}
        end
    end
end

local function order(base, prefab)
    local book = base.production_ledger
    local row = book and book.orders[prefab]
    if row and book.base == base.id and member(base,row) then return row end
end

function M.Active(base, prefab)
    if base.production_targets[prefab] ~= 0 then return order(base,prefab) end
end

function M.Dependent(base, goal)
    for _, product in ipairs(ingredients[goal] or empty) do
        if M.Active(base, product) then return true end
    end
    return false
end

function M.EnabledGoal(base, goal)
    return base.production_targets[goal] ~= 0 and (M.Active(base,goal) ~= nil or M.Dependent(base,goal))
end

-- Updating one order must not invalidate an unrelated camp task.
function M.Token(base, goal)
    if not goal or base.production_targets[goal] == 0 then return end
    local function stamp(row)
        if row then return row.id .. ":" .. row.revision end
    end
    local token = stamp(M.Active(base,goal))
    for _, product in ipairs(ingredients[goal] or empty) do
        local tag = stamp(M.Active(base,product))
        if tag then token = token and token .. "|" .. tag or tag end
    end
    if token then return goal .. ":" .. token end
end

function M.Valid(base, goal, token)
    return type(token) == "string" and token ~= "" and token == M.Token(base,goal)
end

-- A normal ticket created before the first explicit order has no token.
-- It may not inherit the new order merely because its prefab is the same.
function M.CurrentJob(base, job)
    local goal = job.production_goal
    if not goal then return job.production_token == nil end
    return job.production_base == base.id and base.production_targets[goal] ~= 0
        and job.production_token == M.Token(base,goal)
end

local function releaseOld(base)
    for pet in pairs(base.workers) do
        local w = pet:IsValid() and pet.components.pal_worker
        local job = w and w.job
        if job and job.production_goal and w.base == base.inst and not w.virtual and not w._committing
            and not M.CurrentJob(base,job) then
            w:CancelJob("resting")
        end
    end
    base.nextscan = 0
end

function M.Revoke(base, userid)
    local book, changed = base.production_ledger, false
    for key, row in pairs(book.orders) do
        if row.owner == userid then book.orders[key], changed = nil, true end
    end
    if changed then
        book.revision = math.min(maxRevision, book.revision + 1)
        releaseOld(base)
    end
end

function M.Set(base, player, prefab, target, revision, id)
    if TheWorld.ismastersim == false or not logistics.CanManage(base,player) or base.removed then
        return false, "NO_CAMP_PERMISSION"
    end
    if not supported[prefab] or not (integer(target,999) or target == 0) then return false, "目标数量无效" end
    local book = base.production_ledger
    local old = order(base,prefab)
    if book.base ~= base.id or revision ~= book.revision or revision >= maxRevision
        or old and old.id ~= id or not old and (id ~= nil or target == 0) then
        return false, "补库目标已变，请重新核算"
    end
    if old and old.owner ~= player.userid then return false, "仅委托人可调整或撤销" end
    if base.offscreen or base._production_edit then return false, "营地正在交接，请稍后再试" end
    if target > 0 and base.production_targets[prefab] == 0 then return false, "此物资已停产，请先调整备货目标" end
    if old and target == old.target then return true, "补库目标未变化", old.id end
    local nextOrder
    if target > 0 then
        nextOrder = {id=old and old.id or identity.ID("order"), prefab=prefab, target=target,
            owner=player.userid, revision=revision+1}
    end
    book.revision, book.orders[prefab] = revision+1, nextOrder
    base._production_edit = true
    local ok, err = pcall(releaseOld, base)
    base._production_edit = nil
    if not ok then error(err,0) end
    if not nextOrder then return true, "已撤销，原备货规则继续生效" end
    return true, manual[prefab] and "已登记手工补库提醒" or "已登记持续补库目标", nextOrder.id
end

function M.Targets(base)
    local targets = {}
    for _, prefab in ipairs(products) do
        local row = M.Active(base,prefab)
        if row then targets[prefab] = row.target end
    end
    return targets
end

local function status(prefab, row)
    if not row then return "已停产", "已设置停产" end
    if row.stock >= row.target then return "已达标", "按可取余量维持" end
    if row.hold then return "受阻", row.hold end
    if row.need == 0 then
        if row.transit > 0 then return "运送中", row.reason end
        return "执行中", row.reason
    end
    if prefab == "silk" then return "待手动", "请带回蛛丝入授权仓" end
    if row.batches > 0 and row.ready == 0 then return "待补料", row.reason end
    if manual[prefab] then return "待手作", row.reason end
    if row.pending > 0 then return "执行中", row.reason end
    return "待派工", row.reason
end

function M.Snapshot(base, player)
    if not logistics.CanManage(base,player) or base.removed then return end
    local report = {revision=base.production_ledger.revision, orders={}, options={}}
    local targets = M.Targets(base)
    local rows = {}
    if next(targets) then
        local quote = require("palcraft/production_plan").Orders(base)
        for _, row in ipairs(quote.rows) do rows[row.id] = row end
        report.materials = quote.materials
    end
    for _, prefab in ipairs(products) do
        local entry = order(base,prefab)
        local enabled = targets[prefab] ~= nil
        local edit = not entry or entry.owner == player.userid
        report.options[#report.options+1] = {prefab=prefab,id=entry and entry.id,enabled=enabled,
            can_edit=edit,allowed=base.production_targets[prefab] ~= 0}
        if entry then
            local row = enabled and rows[prefab]
            local state, reason = status(prefab,row)
            if row and row.target > entry.target then
                local extra = prefab == "meatballs" and "含临期补鲜" or "含配方原料"
                reason = extra .. "，合计目标 " .. row.target
            end
            report.orders[#report.orders+1] = {id=entry.id,prefab=prefab,owner=entry.owner,target=entry.target,
                enabled=enabled,can_edit=edit,state=state,reason=reason,stock=row and row.stock or 0,
                transit=row and row.transit or 0,pending=row and row.pending or 0,need=row and row.need or 0}
        end
    end
    return report
end

return M
