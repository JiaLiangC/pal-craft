-- D02 transfers real supplies. Packing never settles a recipe, a skill or a production receipt.
local access = require("palcraft/access")
local items = require("palcraft/items")
local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local rules = require("palcraft/rules")
local supply = require("palcraft/battle_supply")
local M = {}
local presets = { short = {1,1,0}, hunt = {1,2,1}, rift = {2,3,2} }
local order = {"meatballs", "pc_pal_ration", "healingsalve"}
local names = {}
for _, prefab in ipairs(order) do names[prefab] = require("palcraft/strings").ItemName(prefab) end
local quotes = setmetatable({}, {__mode="k"})
local parcels = setmetatable({}, {__mode="k"})
local serial = 0
local stackChanged

local function forget(item)
    if not parcels[item] then return end
    parcels[item] = nil
    item:RemoveEventCallback("stacksizechange", stackChanged)
    item:RemoveEventCallback("onputininventory",forget)
    item:RemoveEventCallback("ondropped",forget)
end

-- Once another stack is merged or the owner physically moves the lot, its
-- provenance is ambiguous. It remains real cargo but must be unloaded by hand.
stackChanged = function(item)
    local mark = parcels[item]
    if not mark then return end
    local n = logistics.Quantity(item)
    if n > mark.amount or n == 0 then forget(item) else mark.amount = n end
end

local function bindReceipt(item,mark)
    forget(item)
    parcels[item] = mark
    item:ListenForEvent("stacksizechange",stackChanged)
    item:ListenForEvent("onputininventory",forget)
    item:ListenForEvent("ondropped",forget)
end

local function permitted(base, player, box)
    return TheWorld.ismastersim and logistics.CanManage(base, player) and not base.removed and not base.offscreen
        and rules.OnlinePlayer(player)
        and box and box:IsValid() and not box:HasTag("burnt")
        and player:GetDistanceSqToInst(box) <= 12^2 and access.Owner(box) == player.userid
        and logistics.AllowsWithdrawal(base, box) and logistics.Find(base, logistics.ID(box)) == box
        and not box.components.container.readonlycontainer
end

local function team(base, player, box)
    local result = {}
    for pet in registry.Owned(player.userid) do
        local c = pet:IsValid() and pet.components
        local w = c and c.pal_worker
        if w and w.followonly and not w.base and not w.virtual and not w.pending_base_id
            and not w.pending_release and not w.returning and not w.quick and not w.job
            and not rules.Disengaged(pet) and not pet._pal_defense and not c.health:IsDead()
            and not pet:IsInLimbo() and not pet:IsAsleep() and c.container and not c.container.readonlycontainer
            and access.Owner(pet) == player.userid and access.BaseFor(pet, player.userid) == base.inst
            and pet:GetDistanceSqToInst(player) <= 16^2 and pet:GetDistanceSqToInst(box) <= 12^2 then
            result[#result+1] = pet
        end
    end
    table.sort(result, function(a,b) return a.GUID < b.GUID end)
    return result
end

local function fresh(item)
    local expiry = item.components.perishable
    return not expiry or expiry:GetPercent() >= .25
end

local function usable(item, owner)
    local inv = item and item:IsValid() and item.components.inventoryitem
    return inv and inv.owner == owner and not inv.islockedinslot and not item._alife_route
        and not item:HasTag("irreplaceable") and not item.components.container and fresh(item)
end

-- Do not put returned items into slots already promised to delivery workers.
local function receiving(base, box)
    for _, lease in pairs(base._work_leases or {}) do
        if lease.cargo and lease.job.target == box and lease.expires > GetTime() then return true end
    end
end

local function slots(inst, vacant, stacks, identity)
    local bag = inst.components.container
    identity[#identity+1] = inst.GUID
    for i = 1,bag:GetNumSlots() do
        local item = bag:GetItemInSlot(i)
        if not item then
            vacant[#vacant+1] = {inst=inst, slot=i}
            identity[#identity+1] = "-"
        else
            local valid = usable(item, inst)
            local count = logistics.Quantity(item)
            identity[#identity+1] = item.GUID..":"..count..(valid and "+" or "!")
            if valid and names[item.prefab] then
                local list = stacks[item.prefab] or {}
                list[#list+1] = {inst=inst, slot=i, item=item, count=count}
                stacks[item.prefab] = list
            end
        end
    end
end

local function reserveSlot(vacant, from, amount, moves)
    for i, to in ipairs(vacant) do
        local dest = to.inst.components.container
        if dest:CanTakeItemInSlot(from.item,to.slot)
            and (amount == 1 or not dest.AcceptsStacks or dest:AcceptsStacks()) then
            table.remove(vacant,i)
            moves[#moves+1] = {from=from, to=to, amount=amount}
            return true
        end
    end
end

local function plan(base, player, box, kind, trips)
    local result = {items={}, pack=0, unpack=0, ready=0, possible=0, kind=kind, trips=trips}
    local preset = presets[kind]
    if not preset or type(trips) ~= "number" or trips < 1 or trips > 3 or trips % 1 ~= 0 then
        result.reason = "请选择出征用途与 1 至 3 趟"
    elseif not permitted(base,player,box) then
        result.reason = "请靠近本人已授权自动取料的仓库"
    elseif base.battle_busy or player._pc_packing then
        result.reason = "物资正在交接，请稍后重试"
    end
    if result.reason then result.summary = result.reason return result end

    local storage = box.components.pal_storage_owner
    local signature = {base.id, base.inst.GUID, player.userid, logistics.ID(box), storage.reserve or 0,
        storage.limit or 0, storage.filter or "all", storage._pc_withdraw_epoch or 0, kind, trips}
    local members = team(base,player,box)
    local packSpace, boxSpace, carried, stock = {}, {}, {}, {}
    slots(box,boxSpace,stock,signature)
    for _, pet in ipairs(members) do slots(pet,packSpace,carried,signature) end
    local unloading = receiving(base,box)
    local moves = {pack={}, unpack={}}
    local ready, possible = trips, trips
    for i, prefab in ipairs(order) do
        local per = preset[i]
        if per > 0 then
            local row = {prefab=prefab, name=names[prefab], per_trip=per, target=per*trips,
                reserved=supply.Reserved(base,box,prefab), carried=0, load=0, unload=0}
            local count = items.Count(box.components.container,prefab)
            local held = logistics.WithdrawableCount(box,prefab) - logistics.Available(base,box,prefab)
            local usableCount = 0
            for _, s in ipairs(stock[prefab] or {}) do usableCount = usableCount + s.count end
            row.available = math.max(0, usableCount-held)
            row.protected, row.excluded = held, count-usableCount
            for _, s in ipairs(carried[prefab] or {}) do
                row.carried = row.carried+s.count
                local mark = parcels[s.item]
                if mark and mark.owner == player.userid and mark.box == box.GUID and mark.pet == s.inst.GUID
                    and s.count <= mark.amount and not unloading
                    and ((storage.limit or 0) == 0 or count+row.unload+s.count <= storage.limit) then
                    local allowed, room = logistics.Accepts(base,box,s.item)
                    if allowed and room >= s.count and reserveSlot(boxSpace,s,s.count,moves.unpack) then
                        s.receipt = mark
                        row.unload = row.unload+s.count
                    end
                end
            end
            local wanted = math.max(0, row.target-row.carried)
            row.missing = math.max(0, wanted-row.available)
            local left = math.min(wanted,row.available)
            -- Prefer fewer parcels when the team has very few empty slots.
            local stacks = stock[prefab] or {}
            table.sort(stacks,function(a,b)
                return a.count > b.count or a.count == b.count and a.slot < b.slot
            end)
            for _, s in ipairs(stacks) do
                if left == 0 then break end
                local amount = math.min(left,s.count)
                if reserveSlot(packSpace,s,amount,moves.pack) then
                    left, row.load = left-amount, row.load+amount
                end
            end
            if not result.reason and row.missing > 0 then
                result.reason = row.name.."缺 "..row.missing.." 份"
            end
            if left > 0 and not result.reason then result.reason = "随行驮包空位不足" end
            ready = math.min(ready, math.floor(row.carried/per))
            possible = math.min(possible, math.floor((row.carried+row.load)/per))
            result.pack, result.unpack = result.pack+row.load, result.unpack+row.unload
            result.items[#result.items+1] = row
            signature[#signature+1] = table.concat({held,row.available,row.load,row.unload},":")
        end
    end
    if #members == 0 then result.reason = "请让随行伙伴靠近仓库" end
    result.ready, result.possible = ready, possible
    result.summary = string.format("已带 %d 趟，装后 %d 趟", ready, possible)
    return result, table.concat(signature,"|"), moves, {team=members, storage=storage, id=storage.id,
        reserve=storage.reserve, limit=storage.limit, filter=storage.filter, epoch=storage._pc_withdraw_epoch}
end

function M.Snapshot(base, player, box, kind, trips)
    local result, signature = plan(base,player,box,kind,trips)
    if not player then return result end
    if not signature or result.pack+result.unpack == 0 then
        quotes[player] = nil
        return result
    end
    local quote = quotes[player]
    if not quote or quote.signature ~= signature or quote.expires <= GetTime() then
        serial = serial+1
        quote = {signature=signature, token=player.GUID..":"..serial..":"..math.floor(GetTime()*1000), expires=GetTime()+60}
        quotes[player] = quote
    end
    result.token = quote.token
    return result
end

local function unchanged(base,player,box,context)
    if not permitted(base,player,box) or context.storage ~= box.components.pal_storage_owner
        or context.epoch ~= context.storage._pc_withdraw_epoch or context.id ~= context.storage.id
        or context.reserve ~= context.storage.reserve or context.limit ~= context.storage.limit
        or context.filter ~= context.storage.filter then return false end
    local members = context.team
    local now = team(base,player,box)
    if #members ~= #now then return false end
    for i, pet in ipairs(now) do if pet ~= members[i] then return false end end
    return true
end

local function refund(player, move)
    local part, src = move.part, move.from.inst
    if part and part:IsValid() and not part.components.inventoryitem.owner then
        if src:IsValid() and access.Owner(src) == player.userid and src.components.container then
            local bag = src.components.container
            local slot = not bag:GetItemInSlot(move.from.slot) and move.from.slot or nil
            local mark = move.from.receipt
            local original = mark and part == move.from.item and parcels[part] == mark
            if bag:GiveItem(part,slot,nil,false) and original and slot and src:IsValid()
                and access.Owner(src) == mark.owner and src.components.container == bag
                and bag:GetItemInSlot(slot) == part and usable(part,src) and not parcels[part]
                and logistics.Quantity(part) == move.amount and mark.amount == move.amount then
                bindReceipt(part,mark)
            end
        end
        if part:IsValid() and not part.components.inventoryitem.owner then
            if player:IsValid() then items.Drop(part,player)
            else part.Transform:SetPosition(move.origin.x,move.origin.y or 0,move.origin.z) end
        end
    end
end

-- Commit one real stack at a time. Each callback may revoke authority, change
-- owners, fill a destination or remove a pet. Never chase an item into another bag.
local function transfer(base, player, box, direction, context, move)
    local from, to, amount = move.from, move.to, move.amount
    if not unchanged(base,player,box,context) then return false end
    local item, src, dest = from.item, from.inst.components.container, to.inst.components.container
    if not usable(item,from.inst) or src:GetItemInSlot(from.slot) ~= item
        or logistics.Quantity(item) ~= from.count or dest:GetItemInSlot(to.slot) then return false end
    -- A previous stack's callbacks can move a later parcel out and back into
    -- the same slot. The GUID and count then match, but its provenance is gone.
    if direction == "unpack" and (not from.receipt or parcels[item] ~= from.receipt or receiving(base,box)) then
        return false
    end
    if direction == "pack" and logistics.Available(base,box,item.prefab) < amount then return false end
    move.origin = from.inst:GetPosition()
    local part = items.DetachFrom(src,item,amount)
    move.part = part
    if not part or not unchanged(base,player,box,context) or not usable(part,nil)
        or logistics.Quantity(part) ~= amount or from.inst.components.container ~= src
        or to.inst.components.container ~= dest or dest:GetItemInSlot(to.slot) then return false end
    if direction == "pack" then
        if not logistics.AboveFloor(base,box,part.prefab) then return false end
    else
        local allowed, room = logistics.Accepts(base,box,part)
        if parcels[item] ~= from.receipt or not allowed or room < amount or receiving(base, box) then return false end
    end
    if not dest:GiveItem(part,to.slot,nil,false) or dest:GetItemInSlot(to.slot) ~= part
        or not part:IsValid() or part.components.inventoryitem.owner ~= to.inst
        or logistics.Quantity(part) ~= amount then return false end
    if not unchanged(base,player,box,context) or direction == "pack" and not logistics.AboveFloor(base,box,part.prefab) then
        if to.inst:IsValid() and access.Owner(to.inst) == player.userid
            and to.inst.components.container == dest then items.DetachFrom(dest,part) end
        return false
    end
    if direction == "pack" then
        bindReceipt(part,{owner=player.userid, box=box.GUID, pet=to.inst.GUID, amount=amount})
    else
        forget(part)
    end
    return true
end

function M.Apply(base, player, box, kind, trips, direction, token)
    local quote = quotes[player]
    local stale = "队伍、授权或物资已变化，请重新预览"
    if not quote or token ~= quote.token or direction ~= "pack" and direction ~= "unpack" then return false, stale end
    quotes[player] = nil
    local result, signature, moves, context = plan(base,player,box,kind,trips)
    if signature ~= quote.signature or quote.expires <= GetTime() or result[direction] == 0 then return false, stale end
    base.battle_busy, player._pc_packing = true, true
    local moved = 0
    for _, move in ipairs(moves[direction]) do
        local ok, accepted = pcall(transfer,base,player,box,direction,context,move)
        if not ok or not accepted then
            local restored, err = pcall(refund,player,move)
            base.battle_busy, player._pc_packing = nil, nil
            if not ok then error(accepted,0) end
            if not restored then error(err,0) end
            return false, "交接中断，已移 "..moved.." 份，请核对实物后重新预览"
        end
        moved = moved+move.amount
    end
    base.battle_busy, player._pc_packing = nil, nil
    return true, (direction == "pack" and "装入驮包 " or "归还仓库 ")..moved.." 份"
end

return M
