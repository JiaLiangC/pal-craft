local H, S = require("harness"), require("support")
local nursery = require("t09").nursery
local environment = require("t12").environment
local management = require("palcraft/management")
local network = require("palcraft/network")
local handle = require("palcraft/ui_actions").Handle

local function intent(base, n)
    local a, b, _, advanced, rainbow = n:Parents()
    return { base_id = base.id, facility_id = n.id, args = { plan = n.revision,
        parent1 = a.id, parent2 = b.id, shared = a.owner ~= b.owner, advanced = advanced, rainbow = rainbow } }
end

H.test("Confirmation: shared plans survive refresh but not a new catalyst or another owner's trait", function()
    local p, inst, n, _, _, base = nursery(true, false, "KU_second")
    local q = S.player("KU_second")
    local req = intent(base, n)
    local first = assert(handle(p, "nursery_start", req))
    H.equal(first.snapshot.nursery.parents[1].approved, true)
    H.equal(n.offspring, nil)
    p.components.inventory:GiveItem(S.item("honey", 4))
    for i = 1, 2 do
        local current = management.BuildCampSnapshot(base, q).nursery
        H.equal(current.plan, req.args.plan)
        H.equal(current.parents[1].approved, true)
    end
    local container = inst.components.container
    assert(container:GiveItem(S.item("opalpreciousgem"), 4))
    H.equal(handle(q, "nursery_start", req), nil)
    local changed = intent(base, n)
    H.equal(changed.args.rainbow, true)
    H.equal(changed.args.plan ~= req.args.plan, true)
    assert(handle(q, "nursery_start", changed))
    H.equal(n.offspring, nil)
    H.equal(container:GetItemInSlot(4).prefab, "opalpreciousgem")
    changed.args.trait2 = "sturdy"
    H.equal(handle(p, "nursery_start", changed), nil)
    changed.args.trait2, changed.args.trait1 = nil, "swift_foot"
    local revised = assert(handle(p, "nursery_start", changed)).snapshot.nursery
    H.equal(revised.parents[1].selected, "swift_foot")
    H.equal(revised.parents[2].approved, false)
    H.equal(handle(q, "nursery_start", changed), nil)
    H.equal(n.offspring, nil)
    local final = intent(base, n)
    assert(handle(q, "nursery_start", final))
    local id = n.offspring.id
    H.equal(n.offspring.owner, p.userid)
    H.equal(n.offspring.species, "frostfirehound")
    H.equal(container:GetItemInSlot(4), nil)
    H.equal(handle(q, "nursery_start", final), nil)
    H.equal(n.offspring.id, id)
    H.equal(n:Finish(), true)
    H.equal(n:Finish(), false)
    H.equal(container:GetItemInSlot(5).components.pal_capture.record.id, id)
end)

H.test("Confirmation: recipient, tier, trait, swapped parents and legacy consent invalidate both slots", function()
    local p, inst, n, a, b, base = nursery(true, true, "KU_second")
    local q, c = S.player("KU_second"), inst.components.container
    assert(n:AuthorizeParent(p, 1, p.userid))
    assert(n:AuthorizeParent(q, 2, q.userid))
    H.equal(n:Begin(q), false)
    assert(n:AuthorizeParent(p, 1, q.userid))
    assert(n:CycleParent(q, 2))
    H.equal(n.authorizations[1], nil)
    assert(n:AuthorizeParent(p, 1, p.userid))
    c:RemoveItem(c:GetItemInSlot(4))
    assert(n:AuthorizeParent(q, 2, p.userid))
    H.equal(n:Begin(p), false)
    c:RemoveItem(c:GetItemInSlot(3))
    assert(c:GiveItem(S.item("honey", 3), 3))
    assert(n:AuthorizeParent(p, 1, p.userid))
    H.equal(n:Begin(p), false)
    local old = intent(base, n)
    old.args.trait2 = "sturdy"
    H.equal(network.Validate("nursery_start", old.args), false)
    old.args.trait2 = nil
    local left, right = c:RemoveItem(c:GetItemInSlot(1)), c:RemoveItem(c:GetItemInSlot(2))
    assert(c:GiveItem(right, 1))
    assert(c:GiveItem(left, 2))
    H.equal(handle(p, "nursery_start", old), nil)
    assert(n:AuthorizeParent(q, 1, p.userid))
    H.equal(n:Begin(q), false)
    local saved = n:OnSave()
    saved.authorizations = { { id = b.id, owner = q.userid, recipient = p.userid },
        { id = a.id, owner = p.userid, recipient = p.userid } }
    n:OnLoad(saved)
    S.runTasks(inst)
    H.equal(n:Begin(q), false)
    H.equal(c:GetItemInSlot(3).components.stackable:StackSize(), 3)
end)

H.test("Confirmation: synchronous changes during payment return escrow without locking an egg", function()
    for _, change in ipairs({ "parent", "recipient", "membership" }) do
        S.reset()
        local p, inst, n, _, _, base = nursery(true, false, "KU_second")
        local q, c = S.player("KU_second"), inst.components.container
        assert(n:AuthorizeParent(p, 1, p.userid))
        assert(n:AuthorizeParent(q, 2, p.userid))
        local jelly = c:GetItemInSlot(3)
        inst:ListenForEvent("itemlose", function(_, event)
            if event.slot ~= 3 then return end
            if change == "parent" then
                c:RemoveItem(c:GetItemInSlot(2))
                assert(c:GiveItem(S.sphere(nil, nil, S.data(q.userid, "icehound")), 2))
            elseif change == "recipient" then n.recipient = q.userid
            else base:SetMember(q.userid, false) end
        end)
        H.equal(n:Begin(p), false)
        H.equal(c:GetItemInSlot(3), jelly)
        H.equal(n.offspring, nil)
        H.equal(n.busy, nil)
        H.equal(n.authorizations[1], nil)
        H.equal(TheWorld.components.pal_society.breeding_locks[n.id], nil)
    end
end)

H.test("Confirmation: payment callbacks cannot consume another box's goods or a changed stack", function()
    for _, change in ipairs({ "moved", "removed", "resized", "next", "rollback", "native" }) do
        S.reset()
        local p, inst, n, _, _, base = nursery(true, true)
        local other = S.box(p, base).components.container
        local c = inst.components.container
        local jelly, gem = c:GetItemInSlot(3), c:GetItemInSlot(4)
        inst:ListenForEvent("itemlose", function(_, event)
            if change == "native" and event.slot == 3 then
                assert(other:GiveItem(jelly))
                jelly:PushEvent("onputininventory", other.inst)
                jelly.components.inventoryitem.owner = nil
            elseif change == "next" and event.slot == 3 then
                assert(other:GiveItem(gem))
            elseif event.slot == 4 then
                if change == "moved" then assert(other:GiveItem(jelly))
                elseif change == "removed" then jelly:Remove()
                elseif change == "resized" then jelly.components.stackable:SetStackSize(2)
                elseif change == "rollback" then c:RemoveItem(c:GetItemInSlot(1)) end
            end
        end)
        inst:ListenForEvent("itemget", function(_, event)
            if change == "rollback" and event.item == jelly then assert(other:GiveItem(gem)) end
        end)
        H.equal(n:Begin(p), false)
        H.equal(n.busy, nil)
        H.equal(n.offspring, nil)
        H.equal(TheWorld.components.pal_society.breeding_locks[n.id], nil)
        if change == "moved" or change == "native" then
            H.equal(other:GetItemInSlot(1), jelly)
            H.equal(jelly:IsValid(), true)
            H.equal(c:GetItemInSlot(3), nil)
        elseif change == "removed" then
            H.equal(jelly:IsValid(), false)
            H.equal(c:GetItemInSlot(3), nil)
        else
            H.equal(c:GetItemInSlot(3), jelly)
            if change == "resized" then H.equal(jelly.components.stackable:StackSize(), 2) end
        end
        if change == "next" or change == "rollback" then
            H.equal(other:GetItemInSlot(1), gem)
            H.equal(c:GetItemInSlot(4), nil)
        else H.equal(c:GetItemInSlot(4), gem) end
    end
end)

H.test("Confirmation: same-name boxes across pages keep neither a stale target nor an old callback", function()
    environment()
    require("ui_support")()
    local data = { id = "camp", warehouses = {}, pals = {} }
    for i = 1, 5 do
        data.warehouses[i] = { id = "box"..i, guid = i, name = "备货仓", authorized = true, can_edit = true }
    end
    local screen = require("screens/palmanagementscreen")(data, "warehouse")
    screen.controls.bbox_pageNext.onclick()
    screen.controls.bauthorize.onclick()
    local confirm = screen.controls.bconfirmYes.pc_action
    for i = 1, 2 do screen:UpdateSnapshot(data) end
    H.equal(screen.pending.args.box_id, "box5")
    data.warehouses[5].id = "replacement"
    screen:UpdateSnapshot(data)
    H.equal(screen.pending, nil)
    screen.controls.bauthorize.onclick()
    screen:Navigate("base")
    confirm()
    H.equal(screen.waiting, nil)
    screen:Cleanup()
end)

H.test("Confirmation: D01 preferences reject foreign, expired and invalid edits, then report the saved state", function()
    local p, guest = S.player(), S.player("KU_guest")
    local _, base = S.base(p,3)
    base.members[guest.userid] = true
    local pet = S.pet("pigman",p)
    local req = {base_id=base.id,pal_id=pet.components.pal_genetics.id,
        args={role="haul",previous="spare",mode="blocked"}}
    assert(network.Validate("work_preference",req.args))
    H.equal(network.Validate("work_preference",{role="haul",previous="spare",mode="auto"}),false)
    H.equal(handle(guest,"work_preference",req),nil)
    local changed = assert(handle(p,"work_preference",req))
    H.equal(changed.snapshot.pals[1].work_preferences.haul,"blocked")
    H.equal(changed.snapshot.pals[1].work_preferences.chop,"priority")
    req.args.mode = "priority"
    H.equal(handle(p,"work_preference",req),nil)
    H.equal(pet.components.pal_genetics.career.work_preferences.haul,"blocked")
    req.args.previous = "blocked"
    local restored = assert(handle(p,"work_preference",req))
    H.equal(restored.snapshot.pals[1].work_preferences.haul,"priority")
end)

local function tripBox(player, base, x)
    local box = S.box(player,base,nil,x,0)
    box.components.pal_storage_owner.box_name = "出征仓"
    assert(box.components.container:GiveItem(S.item("meatballs",3)))
    assert(box.components.container:GiveItem(S.item("pc_pal_ration",3)))
    return box
end

H.test("Confirmation: D02 prices just the selected warehouse, validates ownership and transfers real items once", function()
    local items = require("palcraft/items")
    local p, guest = S.player(), S.player("KU_guest")
    local _, base = S.base(p,3)
    base.members[guest.userid] = true
    local pet = S.pet("beefalo",p)
    pet:AddComponent("container")
    local first, second = tripBox(p,base,1), tripBox(p,base,2)
    local function request(box)
        return {base_id=base.id,args={box_id=box.components.pal_storage_owner.id,
            box_guid=box.GUID,kind="short",trips=1}}
    end
    local function preview(box)
        return assert(handle(p,"expedition_preview",request(box))).planning
    end
    local function transfer(box, quote, actor)
        local req = request(box)
        req.args.direction, req.args.token = "pack", quote.token
        assert(network.Validate("expedition_transfer",req.args))
        return handle(actor or p,"expedition_transfer",req)
    end
    local invalid = request(first)
    invalid.args.box_guid = second.GUID
    H.equal(handle(p,"expedition_preview",invalid),nil)
    invalid.args.trips = 4
    H.equal(network.Validate("expedition_preview",invalid.args),false)
    H.equal(handle(guest,"expedition_preview",request(first)),nil)
    local a = preview(first)
    H.equal(a.items[1].available,3)
    H.equal(a.pack,2)
    H.equal(items.Count(pet.components.container,"meatballs"),0)
    H.equal(transfer(first,a,guest),nil)
    local b = preview(second)
    H.equal(transfer(first,a),nil)
    H.equal(transfer(second,a),nil)
    second.components.pal_storage_owner.auto = false
    H.equal(handle(p,"expedition_preview",request(second)),nil)
    H.equal(transfer(second,b),nil)
    second.components.pal_storage_owner.auto = true
    local fresh = preview(second)
    assert(transfer(second,fresh))
    H.equal(transfer(second,fresh),nil)
    for _, prefab in ipairs({"meatballs","pc_pal_ration"}) do
        H.equal(items.Count(first.components.container,prefab),3)
        H.equal(items.Count(second.components.container,prefab),2)
        H.equal(items.Count(pet.components.container,prefab),1)
    end
end)

H.test("Confirmation: a D02 packing dialog expires on a different same-name selection or refreshed quote", function()
    local env = environment()
    require("ui_support")()
    local p = ThePlayer
    local _, base = S.base(p,3)
    local pet = S.pet("beefalo",p)
    pet:AddComponent("container")
    local first, second = tripBox(p,base,1), tripBox(p,base,2)
    local screen = require("screens/palmanagementscreen")(management.BuildCampSnapshot(base,p),"warehouse")
    TheFrontEnd.active = screen
    local function openOffer()
        screen.controls.bexpedition.onclick()
        H.equal(env.request.id,"PC_UI_EXPEDITION_PREVIEW")
        env.rpc.PC_UI_EXPEDITION_PREVIEW(p,env.request.args[1])
        env.clientrpc.PC_UI_RESULT(unpack(env.sent.args))
        assert(screen.trip_quote and screen.trip_quote.token)
        screen.controls.btrippack.onclick()
        H.equal(screen.pending.args.token,screen.trip_quote.token)
        return screen.controls.bconfirmYes.pc_action
    end
    local previous = openOffer()
    H.equal(screen.pending.args.box_guid,first.GUID)
    screen:UpdateSnapshot(management.BuildCampSnapshot(base,p))
    assert(screen.pending)
    screen.selected_box = second.components.pal_storage_owner.id
    screen:UpdateSnapshot(management.BuildCampSnapshot(base,p))
    H.equal(screen.pending,nil)
    previous()
    H.equal(screen.waiting,nil)
    screen:Navigate("warehouse")
    S.advance(1)
    previous = openOffer()
    H.equal(screen.pending.args.box_guid,second.GUID)
    screen.trip_quote.token = "replacement"
    screen:Render()
    H.equal(screen.pending,nil)
    previous()
    H.equal(screen.waiting,nil)
    H.equal(require("palcraft/items").Count(pet.components.container,"meatballs"),0)
    screen:Cleanup()
end)

H.test("Confirmation: a lost successful receipt requires a fresh read; late and duplicate replies are ignored", function()
    local env = environment()
    require("ui_support")()
    local p = ThePlayer
    local _, base = S.base(p, 3)
    local box = S.box(p, base)
    local screen = require("screens/palmanagementscreen")(management.BuildCampSnapshot(base, p), "warehouse")
    TheFrontEnd.active = screen
    screen:Send("refresh")
    env.rpc.PC_UI_REFRESH(p, env.request.args[1])
    local stale = env.sent.args
    screen.controls.bauthorize.onclick()
    screen.controls.bconfirmYes.onclick()
    env.rpc.PC_UI_WAREHOUSE_AUTHORIZE(p, env.request.args[1])
    local lost = env.sent.args
    H.equal(box.components.pal_storage_owner.auto, false)
    env.clientrpc.PC_UI_RESULT(unpack(stale))
    H.equal(screen.waiting ~= nil, true)
    S.advance(9)
    screen:OnUpdate(0)
    H.equal(env.request.id, "PC_UI_REFRESH")
    env.clientrpc.PC_UI_RESULT(unpack(lost))
    H.equal(screen.checking, true)
    H.equal(screen:Send("stock_preset", nil, { preset = "winter", days = 5 }), false)
    S.advance(9)
    assert(screen:Send("refresh"))
    env.rpc.PC_UI_REFRESH(p, env.request.args[1])
    env.clientrpc.PC_UI_RESULT(unpack(env.sent.args))
    H.equal(screen.checking, nil)
    H.equal(screen.snapshot.warehouses[1].authorized, false)
    local current = screen.snapshot
    env.clientrpc.PC_UI_RESULT(unpack(env.sent.args))
    env.clientrpc.PC_UI_RESULT(unpack(stale))
    H.equal(screen.snapshot, current)
    screen:Cleanup()
end)

H.test("Confirmation: a server error after committing a command requires a read before retrying", function()
    local env = environment()
    require("ui_support")()
    local p = ThePlayer
    local _, base = S.base(p, 3)
    local box = S.box(p, base)
    local screen = require("screens/palmanagementscreen")(management.BuildCampSnapshot(base, p), "warehouse")
    TheFrontEnd.active = screen
    screen.controls.bauthorize.onclick()
    screen.controls.bconfirmYes.onclick()
    local build = management.BuildCampSnapshot
    management.BuildCampSnapshot = function() error("snapshot unavailable") end
    env.rpc.PC_UI_WAREHOUSE_AUTHORIZE(p, env.request.args[1])
    management.BuildCampSnapshot = build
    H.equal(box.components.pal_storage_owner.auto, false)
    env.clientrpc.PC_UI_RESULT(unpack(env.sent.args))
    H.equal(screen.checking, true)
    H.equal(env.request.id, "PC_UI_REFRESH")
    H.equal(screen:Send("stock_preset", nil, {preset = "winter", days = 5}), false)
    env.rpc.PC_UI_REFRESH(p, env.request.args[1])
    env.clientrpc.PC_UI_RESULT(unpack(env.sent.args))
    H.equal(screen.checking, nil)
    H.equal(screen.snapshot.warehouses[1].authorized, false)
    screen:Cleanup()
end)

H.test("Confirmation: a delayed payment cannot claim a ready revival or fill a second ball", function()
    local p = S.player()
    local _, base = S.base(p, 3)
    local data = S.data(p.userid, "hound")
    local _, ball = S.sphere(p)
    assert(ball:SetRecord(nil, { id = data.id, species = data.species, owner = p.userid, nickname = data.nickname, shell_id = "shell" }))
    TheWorld.components.pal_society.revivals[data.id] = { record = data, layer = "surface" }
    p.components.inventory:GiveItem(S.item("nightmarefuel", 2))
    local req = { base_id = base.id, pal_id = data.id, args = { state = "lost" } }
    assert(handle(p, "revive", req))
    S.advance(1000)
    H.equal(handle(p, "revive", req), nil)
    H.equal(ball.record, nil)
    req.args.state = "ready"
    assert(handle(p, "revive", req))
    H.equal(ball.record.id, data.id)
    H.equal(handle(p, "revive", req), nil)
end)
