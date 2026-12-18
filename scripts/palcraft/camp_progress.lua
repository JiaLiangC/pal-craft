-- Per-terminal milestones. Only server-side work and committed deliveries
-- advance them; moving the same stack between warehouses is never a new job.
local M = {}
local costs = {
    [3] = {boards=8, cutstone=6, rope=4},
    [4] = {boards=12, cutstone=10, goldnugget=8},
    [5] = {boards=16, cutstone=12, rope=8, goldnugget=12},
}
local sectors = { harvest=true, chop=true, gather=true, cooked=true, apiary=true, mine=true }

local function progress(base)
    if not base or not base.level or not costs[base.level+1] then return end
    if not base.industry or base.industry.level~=base.level then
        base.industry={level=base.level,plots={},pending={},received={},sectors={}}
    end
    return base.industry
end

function M.Before(base,kind,inst)
    if not sectors[kind] or not progress(base) then return end
    local counts={}
    for _,item in pairs(inst.components.inventory.itemslots) do
        counts[item]=(item.components.stackable and item.components.stackable:StackSize() or 1)
    end
    return counts
end

function M.After(base,kind,inst,before,plot)
    if not before then return end
    for _,item in pairs(inst.components.inventory.itemslots) do
        local count=item.components.stackable and item.components.stackable:StackSize() or 1
        if count>(before[item] or 0) and not item.components.farmplantable then
            M.Output(base,kind,item.prefab,plot)
        end
    end
end

function M.Plot(inst)
    local x,_,z=inst.Transform:GetWorldPosition()
    return math.floor(x*2+.5)..":"..math.floor(z*2+.5)
end

function M.Plant(base, plot)
    local p=progress(base)
    if not p then return end
    -- Bound old plots even if planted ground is dug up instead of harvested.
    if not p.plots[plot] then
        p.seedSerial=(p.seedSerial or 0)+1
        p.plots[plot]=p.seedSerial
        for key,n in pairs(p.plots) do
            if n<=p.seedSerial-256 then p.plots[key]=nil end
        end
    end
end

function M.Output(base, kind, item, plot)
    local p=progress(base)
    if not p or not sectors[kind] or not item then return end
    if kind=="harvest" and p.plots[plot] then
        p.plots[plot]=nil
        p.pending[item]=true
    end
    p.sectors[kind]=true
    p.sources=p.sources or {}
    p.sources[item]=kind
end

function M.Deposit(base, item)
    local p=progress(base)
    if not p then return end
    if p.pending[item] then
        p.pending[item]=nil
        p.crop=true
    end
    if p.sources and p.sources[item] then
        p.received[item]=p.sources[item]
        p.sources[item]=nil
    end
end

function M.Process(base, ingredients, output)
    local p=progress(base)
    if not p then return end
    for item in pairs(ingredients) do
        local source=p.received[item]
        if source then
            p.received[item]=nil
            p.processed=true
            if source=="mine" or source=="chop" then p.material=true end
            if output=="meatballs" then p.received[output]="cooked" end
        end
    end
end

function M.Fed(base, item)
    local p=progress(base)
    if not p then return end
    local source=p.received[item]
    if source=="harvest" or source=="gather" or source=="cooked" then
        p.fed=true
        p.received[item]=nil
    end
end

function M.Quote(base)
    local p=progress(base)
    if not p then return end
    local hint
    if base.level==2 then
        if not p.crop then
            hint=next(p.pending) and "让伙伴把收成送入授权仓" or next(p.plots) and
                "等待伙伴收割本营地播种的作物" or "派伙伴在耕地播种，成熟后收割入仓"
        end
    elseif base.level==3 then
        local count=0
        for kind in pairs(sectors) do if p.sectors[kind] then count=count+1 end end
        if count<3 then hint="产业 "..count.."/3 · 农林、采集、烹饪、养蜂、采矿任选"
        elseif not p.processed then hint="用伙伴入仓的浆果做肉丸，或把矿石加工成石砖" end
    else
        local districts=base.district_cache or require("palcraft/pal_district").EvaluateBase(base.inst)
        local count=#(districts.active or {})
        if count<3 then hint="同时激活三个街区 · 已激活 "..count.."/3"
        elseif not p.fed then hint="把伙伴采收入仓的食物放入食槽并实际喂食"
        elseif not p.material then hint="用伙伴采收入仓的矿石冶炼石砖或用木料建造" end
    end
    return {level=base.level+1,route="industry",technology="industry",
        boss_ready=not hint,boss_hint=hint,materials=require("palcraft/logistics").Copy(costs[base.level+1])}
end

return M
