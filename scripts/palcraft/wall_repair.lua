-- Deliberately limited to inspectable, player-deployed vanilla wall segments.
local access = require("palcraft/access")
local items = require("palcraft/items")
local logistics = require("palcraft/logistics")
local rules = require("palcraft/rules")
local M = {}
local types = {wall_wood="木墙",wall_stone="石墙",wall_hay="草墙"}
local quotes = setmetatable({}, {__mode="k"})
local serial, deploying = 0, nil
local function pack(...) return {n=select("#",...), ...} end

local function at(x,z)
    return TheSim:FindEntities(x,0,z,.1,{"wall"},{"INLIMBO"})
end

local function onSpawn(wall)
    if TheWorld.ismastersim and deploying then
        deploying.count = deploying.count+1
        deploying.wall = wall
    end
end

local function installItem(inst)
    if not TheWorld.ismastersim then return end
    local deploy = inst.components.deployable
    if not deploy or not deploy.ondeploy or deploy._pc_wall_care then return end
    local original = deploy.ondeploy
    deploy._pc_wall_care = true
    deploy.ondeploy = function(item, pt, player, ...)
        if not rules.AlivePlayer(player) or not pt then return original(item,pt,player,...) end
        -- Native wall placement snaps to tile half coordinates. Never claim a
        -- pre-existing neighbour or a structure merely moved into this cell.
        local x,z = math.floor(pt.x)+.5, math.floor(pt.z)+.5
        local expected = item.prefab:match("^(wall_%w+)_item$")
        if not types[expected] or #at(x,z) ~= 0 then return original(item,pt,player,...) end
        local count, owner = logistics.Quantity(item), player.userid
        local previous, call = deploying, {count=0}
        deploying = call
        local result = pack(pcall(original,item,pt,player,...))
        deploying = previous
        if not result[1] then error(result[2],0) end
        local wall = call.wall
        if result[2] ~= false and call.count == 1 and wall and wall:IsValid() and wall.prefab == expected
            and not wall.components.pal_wall_care and wall.components.health and wall.components.repairable
            and count-logistics.Quantity(item) == 1 and rules.AlivePlayer(player) and player.userid == owner then
            local found = at(x,z)
            if #found == 1 and found[1] == wall then
                wall:AddComponent("pal_wall_care")
                wall.components.pal_wall_care.owner = owner
            end
        end
        return unpack(result,2,result.n)
    end
end

function M.Install(env)
    for prefab in pairs(types) do
        env.AddPrefabPostInit(prefab,onSpawn)
        env.AddPrefabPostInit(prefab.."_item",installItem)
    end
end

local function permitted(base, player, box)
    return TheWorld.ismastersim and rules.OnlinePlayer(player)
        and logistics.CanManage(base,player) and not base.removed and not base.offscreen
        and box and box:IsValid() and access.Owner(box) == player.userid and not box:HasTag("burnt")
        and player:GetDistanceSqToInst(box) <= 12^2 and logistics.AllowsWithdrawal(base,box)
        and logistics.Find(base,logistics.ID(box)) == box and not box.components.container.readonlycontainer
end

local function eligible(base,player,wall)
    if not wall or not wall:IsValid() or not types[wall.prefab] or not wall:HasTag("wall")
        or wall:IsInLimbo() or wall:IsAsleep() or wall:HasTag("burnt") or wall:HasTag("fire")
        or wall:HasTag("smolder") or player:GetDistanceSqToInst(wall) > 12^2 then return false end
    local c = wall.components
    local care, health, repair, fire = c.pal_wall_care, c.health, c.repairable, c.burnable
    if not care or care.owner ~= player.userid or not care.damaged
        or not repair or not repair.Repair or repair.repairmaterial ~= wall.prefab:sub(6)
        or not health or health:IsDead() or health.currenthealth <= 0
        or health.currenthealth >= math.min(care.peak,health.maxhealth)
        or health.GetMaxWithPenalty and health.currenthealth >= health:GetMaxWithPenalty()
        or health.IsInvincible and health:IsInvincible() or health.redirect or health.deltamodifierfn
        or fire and (fire.IsBurning and fire:IsBurning() or fire.IsSmoldering and fire:IsSmoldering()) then return false end
    return access.BaseFor(wall,player.userid) == base.inst
end

local function material(wall, item, owner)
    if not item or not item:IsValid() or item.prefab ~= wall.prefab.."_item" or item._alife_route then return false end
    local inv, source = item.components.inventoryitem, item.components.repairer
    local repair = wall.components.repairable
    return inv and inv.owner == owner and not inv.islockedinslot and not item:HasTag("irreplaceable")
        and source and source.repairmaterial == wall.prefab:sub(6)
        and source.repairmaterial == repair.repairmaterial and (source.healthrepairvalue or 0) > 0
end

local function stock(base, box, wall)
    local available = logistics.Available(base,box,wall.prefab.."_item")
    if available <= 0 then return 0 end
    local bag, first, count = box.components.container, nil, 0
    for slot = 1,bag:GetNumSlots() do
        local item = bag:GetItemInSlot(slot)
        if material(wall,item,box) then
            first = first or item
            count = count+logistics.Quantity(item)
        end
    end
    return math.min(available,count),first
end

local function nearest(base,player,box)
    local x,y,z = player.Transform:GetWorldPosition()
    local chosen, cargo, left, distance
    local cache = {}
    for _, wall in ipairs(TheSim:FindEntities(x,y,z,12,{"wall"},{"INLIMBO"})) do
        if eligible(base,player,wall) then
            local prefab, repair = wall.prefab, wall.components.repairable
            if not cache[prefab] then cache[prefab] = {stock(base,box,wall)} end
            local free, item = unpack(cache[prefab])
            local d = player:GetDistanceSqToInst(wall)
            local better = not chosen or item and not cargo or (item == nil) == (cargo == nil)
                and (d < distance or d == distance and wall.GUID < chosen.GUID)
            if better and (not item or not repair.testvalidrepairfn or repair.testvalidrepairfn(wall,item)) then
                chosen, cargo, left, distance = wall, item, free, d
            end
        end
    end
    return chosen, cargo, left
end

local function unavailable(reason)
    return {summary=reason, reason=reason, available=0}
end

function M.Snapshot(base,player,box)
    if not permitted(base,player,box) or base.battle_busy then
        if player then quotes[player] = nil end
        return unavailable("请靠近本人已授权自动取料的仓库")
    end
    local wall,item,available = nearest(base,player,box)
    if not wall then
        quotes[player] = nil
        return unavailable("附近没有可确认归属的受损墙")
    end
    local h, care, storage = wall.components.health, wall.components.pal_wall_care, box.components.pal_storage_owner
    local report = {name=types[wall.prefab], item=wall.prefab.."_item", item_name=types[wall.prefab].."段",
        current=h.currenthealth, max=h.maxhealth, available=available,
        wall_guid=wall.GUID, box_id=storage.id, box_guid=box.GUID}
    report.summary = string.format("%s %d/%d · 距你 %.1f 世界单位",report.name,math.ceil(report.current),
        report.max,math.sqrt(player:GetDistanceSqToInst(wall)))
    if not item then
        quotes[player] = nil
        report.reason = "缺少可取的"..report.item_name
        return report
    end
    local signature = table.concat({base.id,base.inst.GUID,player.userid,storage.id,box.GUID,
        storage.reserve or 0,storage._pc_withdraw_epoch or 0,wall.GUID,care.revision,h.currenthealth,
        h.maxhealth,item.GUID,logistics.Quantity(item),available},":")
    local q = quotes[player]
    if not q or q.signature ~= signature or q.expires <= GetTime() then
        serial = serial+1
        q = {signature=signature, expires=GetTime()+60, wall=wall, item=item, storage=storage, base=base,
            box=box, id=storage.id, reserve=storage.reserve, epoch=storage._pc_withdraw_epoch,
            revision=care.revision, before=h.currenthealth, maximum=h.maxhealth,
            token="wall:"..player.GUID..":"..serial..":"..math.floor(GetTime()*1000)}
        quotes[player] = q
    end
    report.token = q.token
    return report
end

local function repair(base,player,box,q)
    local wall, bag = q.wall, box.components.container
    q.origin = box:GetPosition()
    local part = items.DetachFrom(bag,q.item,1)
    q.part = part
    if not part or logistics.Quantity(part) ~= 1 or not permitted(base,player,box)
        or q.storage ~= box.components.pal_storage_owner or q.epoch ~= q.storage._pc_withdraw_epoch
        or q.id ~= q.storage.id or q.reserve ~= q.storage.reserve
        or bag ~= box.components.container or not eligible(base,player,wall)
        or wall.components.health.maxhealth ~= q.maximum
        or wall.components.pal_wall_care.revision ~= q.revision or wall.components.health.currenthealth ~= q.before
        or not material(wall,part,nil) or not logistics.AboveFloor(base,box,part.prefab) then return false end
    local prefab, health = part.prefab, wall.components.health
    -- Native Repair owns the health change AND consumes the single detached item.
    if not wall.components.repairable:Repair(player,part) or part:IsValid() or health.currenthealth <= q.before then
        return false
    end
    logistics.Record(base,"used",prefab,1)
    return true
end

function M.Apply(base,player,box,token)
    local q = quotes[player]
    local stale = "墙体、仓库或材料已变化，请重新核对"
    if not q or q.token ~= token then return false, stale end
    if base ~= q.base or box ~= q.box or q.expires <= GetTime() or base.battle_busy then
        quotes[player] = nil
        return false, stale
    end
    if M.Snapshot(base,player,box).token ~= token then return false, stale end
    quotes[player] = nil
    base.battle_busy = true
    local ok, result = pcall(repair,base,player,box,q)
    base.battle_busy = nil
    if ok and result then return true, "已用 1 段墙料修缮"..types[q.wall.prefab] end
    local part = q.part
    if part and part:IsValid() and not part.components.inventoryitem.owner then
        if box:IsValid() and access.Owner(box) == player.userid and box.components.container then
            box.components.container:GiveItem(part,nil,nil,false)
        end
        if part:IsValid() and not part.components.inventoryitem.owner then
            part.Transform:SetPosition(q.origin.x,q.origin.y,q.origin.z)
        end
    end
    if not ok then error(result,0) end
    return false,stale
end

return M
