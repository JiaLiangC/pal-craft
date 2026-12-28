local C = require("palcraft/forgeui").colors
local S = require("palcraft/strings")
local trips = { {"short","短途"}, {"hunt","讨伐"}, {"rift","裂隙"} }

local function columns(self, names, values, y, highlight)
    local centers = {-339, -210, -125, -40, 45, 130, 300}
    for i, value in ipairs(values) do
        local width = i == 1 and 150 or i == 7 and 222 or 78
        self:Label(names..i, tostring(value), 17, centers[i], y, width,
            i == highlight and C.red or C.ink, 40)
    end
end

local function production(self)
    local report = self.production_report
    self:Label("planTitle","当前补库目标 · 净缺口",20,-173,201,292)
    self:Button("orders","持续补库",81,201,176,35,report and report.ledger and function()
        self.restock_target, self.restock_item = nil, nil
        self:Navigate("restock")
    end or nil)
    self:Button("planRefresh","重新核算",315,201,176,35,not self.waiting and function()
        self.production_report = nil
        self:Send("production_preview")
        self:Render()
    end or nil)
    self:Card("ledger",0,24,842,309,"inset")
    if not report then
        self:Label("ledgerEmpty",self.waiting and "正在核算库存与工单" or "请重新核算",19,0,28,720,C.muted)
        return
    end
    columns(self,"ledgerHead",{"物资","目标","可取","在途","待产","缺口","下一步"},149)
    local offset = self:Pager("production_page",report.rows,5,317,-159)
    for i=1,math.min(5,#report.rows-offset) do
        local item = report.rows[offset+i]
        columns(self,"ledger"..i.."_",{item.id=="fish" and "活鱼" or S.ItemName(item.id),item.target,item.stock,item.transit,
            item.pending,item.need,item.reason},148-i*49,item.need>0 and 6 or nil)
    end
    if #report.rows == 0 then self:Label("emptyPlan",report.summary,20,0,24,700,C.teal) end
    self:Label("ledgerHelp","待产只计尚未交付的有效承诺；在途和待产都不是可取库存。",16,-103,-157,620,C.ink,48)
    self:Label("ledgerNext",report.summary,16,0,-192,824,C.teal)
end

local function itemName(item)
    return item == "fish" and "活鱼" or S.ItemName(item)
end

local function restock(self)
    local ledger = self.production_report and self.production_report.ledger
    self:Label("orderTitle","持续补库 · 目标可取库存",21,-50,201,450)
    self:Button("orderRefresh","重新核算",312,201,178,35,not self.waiting and function()
        self.production_report, self.restock_target = nil, nil
        self:Send("production_preview")
        self:Render()
    end or nil)
    if not ledger then
        self:InvalidateConfirmation("replenishment")
        self:Label("waitingOrders",self.waiting and "正在核算" or "委托已变化，请重新核算",19,0,0,765,C.ink)
        return
    end
    local selection, order
    local item = self.restock_item or "meatballs"
    self:Card("orderItems",-231,10,383,320,"inset")
    self:Card("orderDetail",200,10,438,320,"inset")
    for i,option in ipairs(ledger.options) do
        local id = option.prefab
        local x,y = -352 + (i-1)%3*121, 87-math.floor((i-1)/3)*86
        if item == id then selection = option end
        self:Button("orderItem"..i,itemName(id),x,y,115,43,not self.waiting and function()
            self.restock_item,self.restock_target = id,nil
            self:Render()
        end or nil,item==id)
        self:Label("orderState"..i,option.enabled and "已登记" or option.allowed and "未登记" or "已停产",
            16,x,y-32,115,option.enabled and C.teal or C.muted)
    end
    if not selection then self:InvalidateConfirmation("replenishment") return end
    for _,row in ipairs(ledger.orders) do if row.prefab == item then order = row break end end
    local target = self.restock_target or order and order.target or 10
    local current = order and order.target or 0
    local permitted = selection.can_edit and not self.waiting
    local label = itemName(item)
    self:Label("orderName",label.." · "..(order and ("目标 "..current.." / "..order.state) or "新委托"),20,200,136,418,C.ink)
    local manual = item=="pc_pal_ration" or item=="healingsalve" or item=="silk"
    local text = order and order.enabled and string.format("可取 %d    在途 %d    待产 %d    缺 %d",
        order.stock,order.transit,order.pending,order.need) or "目标是要维持的余量，不是追加数量。"
    self:Label("orderBalance",text,16,200,95,401,C.ink)
    self:Label("orderWhy",not selection.can_edit and "只读 · 仅委托人可改动" or not selection.allowed and "已停产，请先调整备货目标"
        or manual and "手动补库提醒，不会自动制作或取料" or order and order.reason or "由合规伙伴按需接单，不保证产量",
        16,200,58,399,C.teal,40)
    self:Label("orderQuantity",target,23,200,5,76,C.ink)
    for i,delta in ipairs({-10,-1,1,10}) do
        local d = delta
        self:Button("orderAdjust"..i,(d>0 and "+" or "")..d,({51,126,274,349})[i],5,66,36,
            permitted and selection.allowed and target+d>=1 and target+d<=999 and function()
                self.restock_target = target+d
                self:Render()
            end or nil)
    end
    local function submit(n)
        local prompt = n==0 and ("撤销"..label.."委托，恢复原备货规则？") or ("把"..label.."的可取库存目标设为 "..n.." 份？")
        self:Confirm(prompt,"replenishment",nil,{item=item,target=n,revision=ledger.revision,order_id=selection.id})
    end
    self:Button("orderSet",order and "确认调整" or "登记委托",99,-62,182,39,
        permitted and selection.allowed and current~=target and function() submit(target) end or nil,true)
    self:Button("orderCancel","撤销委托",299,-62,175,39,permitted and order and function() submit(0) end or nil)
    self:Label("orderNote","不会改变仓主底线、取料许可或守营预留。",16,200,-116,398,C.muted,41)
    local materials = ledger.materials
    self:Label("orderMaterials",materials and materials~="" and "合并缺料："..materials or "按全营可用库存核算，同一份材料只分配一次。",16,0,-177,826,C.ink,42)
end

local function expedition(self, data)
    local box
    for _, candidate in ipairs(data.warehouses or {}) do
        if candidate.id == self.trip_box and candidate.guid == self.trip_guid then box = candidate break end
    end
    if not box or self.selected_box ~= self.trip_box or not box.authorized or not box.can_edit then
        self.trip_quote = nil
        self:InvalidateConfirmation("expedition_transfer")
        self:Label("tripGone","原仓已变更或撤销授权，请返回重选。",20,0,0,761,C.red)
        return
    end
    local function preview(kind, count)
        if self.waiting or self.checking then return end
        self.trip_kind, self.trip_count, self.trip_quote = kind, count, nil
        self:Send("expedition_preview",nil,{box_id=box.id,box_guid=box.guid,kind=kind,trips=count})
        self:Render()
    end
    local kind, count = self.trip_kind, self.trip_count
    self:Label("tripTitle","出征装包 · "..box.name,20,-41,202,530)
    self:Button("tripRefresh","重新试算",317,202,181,36,not self.waiting and function() preview(kind,count) end or nil)
    for i, row in ipairs(trips) do
        local key = row[1]
        self:Button("tripMode"..i,row[2],-356+138*(i-1),150,128,36,
            not self.waiting and function() preview(key,count) end or nil,kind==key)
        self:Button("tripCount"..i,i.." 趟",95+128*(i-1),150,116,36,
            not self.waiting and function() preview(kind,i) end or nil,count==i)
    end
    local q = self.trip_quote
    local pending = self.pending and self.pending.operation == "expedition_transfer" and self.pending.args
    if pending and (not q or not q.token or pending.token ~= q.token or pending.box_id ~= box.id
        or pending.box_guid ~= box.guid or pending.kind ~= kind or pending.trips ~= count) then
        self:InvalidateConfirmation("expedition_transfer")
    end
    if not q or q.box_id ~= box.id or q.box_guid ~= box.guid or q.kind ~= kind or q.trips ~= count then
        self:InvalidateConfirmation("expedition_transfer")
        self:Label("tripWait",self.waiting and "正在核对本仓和随行驮包" or "点击重新试算，核对当前库存与驮包。",19,0,0,792,C.ink)
        return
    end
    self:Card("tripItems",0,29,844,190,"inset")
    columns(self,"stockHead",{"物资","每趟","已带","可取","可装","仍缺","可退本仓"},99)
    for i, row in ipairs(q.items) do
        columns(self,"tripItem"..i.."_",{row.name,row.per_trip,row.carried,row.available,
            row.load,row.missing,row.unload},101-i*46,row.missing>0 and 6 or nil)
    end
    self:Label("tripStatus",q.summary..(q.reason and q.reason~=q.summary and " · "..q.reason or ""),
        18,0,-83,816,q.reason and C.red or C.teal)
    local materials = q.restock and q.restock.materials
    self:Label("tripHint",materials and materials~="" and "全营补料参考："..materials
        or "只用本仓余量和附近随行伙伴的空格，缺料仍可出发。",16,0,-114,820,C.ink,36)
    for i, direction in ipairs({"pack","unpack"}) do
        local amount = q[direction]
        local caption = (i==1 and "装入驮包 " or "退回本仓 ")..amount.." 份"
        self:Button("trip"..direction,caption,(i-1.5)*338,-157,320,37,
            amount>0 and q.token and not self.waiting and function()
                self:Confirm(box.name.." · "..caption.."？", "expedition_transfer",nil,
                    {box_id=box.id,box_guid=box.guid,kind=kind,trips=count,direction=direction,token=q.token})
            end or nil,i==1)
    end
    self:Label("tripScope","报价 60 秒有效。仅退本仓本次原堆，合堆或读档后手取。",16,0,-191,836,C.muted)
end

local function wallCare(self, data)
    local box
    for _, row in ipairs(data.warehouses or {}) do
        if row.id == self.wall_box and row.guid == self.wall_guid then box = row break end
    end
    if not box or not box.authorized or not box.can_edit or self.selected_box ~= self.wall_box then
        self.wall_quote = nil
        self:InvalidateConfirmation("wall_repair")
        self:Label("wallLost","原仓已变化，请返回重选。",19,0,0,760,C.red)
        return
    end
    local quote = self.wall_quote
    local pending = self.pending and self.pending.operation=="wall_repair" and self.pending.args
    if pending and (not quote or quote.token~=pending.token or pending.box_guid~=box.guid or pending.box_id~=box.id) then
        self:InvalidateConfirmation("wall_repair")
    end
    self:Label("wallTitle","墙体修缮 · "..box.name,20,-32,202,508)
    self:Button("wallRefresh","重新查找",316,202,167,36,not self.waiting and function()
        self.wall_quote = nil
        self:Send("wall_preview",nil,{box_id=box.id,box_guid=box.guid})
        self:Render()
    end or nil)
    self:Card("wallReport",0,43,824,217,"inset")
    self:Label("wallState",quote and quote.summary or self.waiting and "正在查找附近受损的墙体" or "请重新查找受损墙体",
        21,0,109,767,C.ink,48)
    if quote and quote.current and quote.max and quote.max > 0 then
        self:Meter("wallHp",0,53,574,quote.current/quote.max,C.food)
    end
    self:Label("wallNeeded",quote and (quote.reason or quote.item_name and (quote.item_name.." · 可取 "..quote.available.." 件")) or "",
        17,0,4,770,C.ink,44)
    self:Button("wallCommit","确认修缮一处",0,-114,298,45,quote and quote.token and not self.waiting and function()
        self:Confirm("消耗本仓 "..quote.item_name.." ×1 修缮"..quote.name.."？","wall_repair",nil,
            {box_id=box.id,box_guid=box.guid,token=quote.token})
    end or nil,true)
    self:Label("wallRule","只维修可确认归属的本人普通墙。不自动扣料，60 秒内确认。",16,0,-180,820,C.muted)
end

local function workPreview(self)
    local report = self.work_report
    local role = require("palcraft/career_data").RoleNames
    self:Label("workReportTitle","最近派工 · "..(report and report.status or "等待记录"),20,-19,202,546)
    self:Button("workRefresh","刷新记录",312,202,176,34,not self.waiting and function()
        self:Send("work_preview",self.selected_pal)
        self:Render()
    end or nil)
    self:Card("jobRank",0,18,840,306,"inset")
    if not report or #report.rows==0 then
        local text = report and report.direct and ("直接安排："..(role[report.direct] or "当前职责"))
            or self.waiting and "正在读取" or "暂无可选目标"
        self:Label("workEmpty",text,19,0,21,602,C.ink)
    else
        columns(self,"rankHeader",{"目标","工作","顺序档","预计秒","评分","结果","派工轮次"},142)
        for i,row in ipairs(report.rows) do
            columns(self,"rank"..i.."_",{S.ItemName(row.prefab), role[row.kind] or row.kind, row.tier,
                string.format("%.1f",row.eta or 0), string.format("%.1f",row.score or 0),
                row.chosen and "已接单" or "未选",report.round},140-i*48)
        end
    end
    self:Label("rankHelp","最多列出五个入围目标。先看顺序档，再比较同档评分；目标冲突时考虑其他伙伴的替代选择。",16,0,-164,799,C.ink,46)
end

return function(pages)
    pages.wall_care = wallCare
    pages.work_preview = workPreview
    pages.restock = restock
    pages.production, pages.expedition = production, expedition
end
