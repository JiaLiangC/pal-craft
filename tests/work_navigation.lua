local H, S = require("harness"), require("support")
local leases = require("palcraft/work_leases")
local navigation = require("palcraft/work_navigation")
local logistics = require("palcraft/logistics")

local function carrier(p, base, prefab, amount)
    local pet = S.pet("beefalo", p)
    local w = pet.components.pal_worker
    w.base, w.followonly = base.inst, false
    base.workers[pet] = true
    assert(pet.components.inventory:GiveItem(S.item(prefab, amount)))
    return w
end

local function deliver(w, box)
    return w:Assign({ kind = "deliver", target = box })
end

H.test("Dispatch: two arrivals share a quota, cancellation only frees the cancelling pet's reservation", function()
    local p = S.player()
    local _, base = S.base(p, 5)
    local box = S.box(p, base, "treasurechest", 8)
    box.components.pal_storage_owner.limit = 15
    local a, b, c = carrier(p, base, "log", 10), carrier(p, base, "log", 10), carrier(p, base, "log", 1)
    TheWorld.Pathfinder = { IsClear = function() return true end }
    assert(deliver(a, box) and deliver(b, box))
    H.equal(a._work_lease.amount, 10)
    H.equal(b._work_lease.amount, 5)
    local s, t = a._work_lease.slot, b._work_lease.slot
    assert((s.x-t.x)^2 + (s.z-t.z)^2 >= 1.5^2)
    H.equal(deliver(c, box), false)
    local _, reason = leases.HasRoom(base, box, c:Cargo(), c.inst)
    H.equal(reason, "queue")
    box.components.pal_storage_owner.filter = "food"
    local ok, rejected = leases.HasRoom(base, box, c:Cargo(), c.inst)
    H.equal(ok, false)
    H.equal(rejected, nil)
    box.components.pal_storage_owner.filter = "all"
    H.equal(logistics.Stock(base, "log"), 0)
    a:CancelJob()
    assert(deliver(c, box))
    H.equal(b._work_lease.amount, 5)
    H.equal(a:CargoCount(), 10)
    H.equal(b:CargoCount(), 10)
    H.equal(c:CargoCount(), 1)
end)

H.test("Dispatch: a late manual deposit does not let one carrier consume another's promise", function()
    local p = S.player()
    local _, base = S.base(p, 5)
    local box = S.box(p, base)
    box.components.pal_storage_owner.limit = 16
    local a, b = carrier(p, base, "log", 12), carrier(p, base, "log", 4)
    assert(deliver(a, box) and deliver(b, box))
    assert(box.components.container:GiveItem(S.item("log", 4)))
    H.equal(a:Unload(base, box), 8)
    H.equal(a:CargoCount(), 4)
    H.equal(b:Unload(base, box), 4)
    H.equal(logistics.Stock(base, "log"), 16)
    box.components.pal_storage_owner.limit = 20
    H.equal(a:Unload(base, box), 0)
    a:CancelJob()
    assert(deliver(a, box))
    H.equal(a:Unload(base, box), 4)
    H.equal(a:CargoCount(), 0)
end)

H.test("Dispatch: partial stack acceptance credits the transferred count once, even during itemget", function()
    local p = S.player()
    local _, base = S.base(p, 5)
    local box = S.box(p, base)
    local w, c = carrier(p, base, "log", 12), box.components.container
    box.components.pal_storage_owner.limit = 10
    assert(deliver(w, box))
    local give = c.GiveItem
    c.GiveItem = function(self, item)
        H.equal(w:Unload(base, box), 0)
        assert(give(self, item.components.stackable:Get(8)))
        return false
    end
    H.equal(w:Unload(base, box), 8)
    H.equal(w:CargoCount(), 4)
    H.equal(logistics.Stock(base, "log"), 8)
    H.equal(w:Unload(base, box), 0)
end)

H.test("Dispatch: native empty-slot acceptance cannot promise two full stacks in one slot", function()
    local p = S.player()
    local _, base = S.base(p, 5)
    local box = S.box(p, base)
    local c = box.components.container
    c.maxslots = 1
    c.CanAcceptCount = function(_, item, requested) return requested end
    local a, b = carrier(p, base, "log", 12), carrier(p, base, "log", 12)
    a:Cargo().components.stackable.maxsize = 20
    b:Cargo().components.stackable.maxsize = 20
    assert(deliver(a, box) and deliver(b, box))
    H.equal(a._work_lease.amount, 12)
    H.equal(b._work_lease.amount, 8)
end)

H.test("Dispatch: a new sign destination and an itemlose revocation both keep the original parcel", function()
    local p = S.player()
    local _, base = S.base(p, 5)
    local _, zone = S.station(base, "area")
    local old, new = S.box(p, base), S.box(p, base)
    local w = carrier(p, base, "log", 12)
    zone.configurable, zone.destination = true, logistics.ID(old)
    w.plan = { area = zone.id, role = "haul" }
    assert(deliver(w, old))
    zone.destination = logistics.ID(new)
    H.equal(w:Unload(base, old), 0)
    w:CancelJob()
    assert(w:Assign(base:JobFor(w.inst)))
    H.equal(w.job.target, new)
    local parcel = w:Cargo()
    w.inst:ListenForEvent("itemlose", function()
        new.components.pal_storage_owner.owner = "former-member"
    end)
    H.equal(w:Unload(base, new), 0)
    H.equal(w:Cargo(), parcel)
    H.equal(w:CargoCount(), 12)
    H.equal(next(old.components.container.slots), nil)
    H.equal(next(new.components.container.slots), nil)
end)

H.test("Dispatch: unlike parcels cannot both promise the last free slot; revoked access never consumes cargo", function()
    local p = S.player()
    local _, base = S.base(p, 5)
    local box = S.box(p, base)
    box.components.container.maxslots = 1
    local a, b = carrier(p, base, "log", 1), carrier(p, base, "rocks", 1)
    assert(deliver(a, box))
    H.equal(deliver(b, box), false)
    box.components.pal_storage_owner.owner = "another-owner"
    H.equal(a:Unload(base, box), 0)
    H.equal(a:CargoCount(), 1)
    S.advance(121)
    leases.Sweep(base)
    H.equal(leases.Valid(a), false)
    H.equal(next(base._work_leases), nil)
end)

H.test("Dispatch: reserved supplies respect the withdrawal floor and are not removed until pickup", function()
    local p = S.player()
    local _, base = S.base(p)
    local box = S.box(p, base)
    box.components.pal_storage_owner.reserve = 1
    assert(box.components.container:GiveItem(S.item("pinecone", 2)))
    local a, b = S.pet("pigman", p).components.pal_worker, S.pet("pigman", p).components.pal_worker
    a.base, b.base = base.inst, base.inst
    local function job()
        return { kind = "chop", target = S.entity("evergreen", 5), seed_source = box, seed_name = "pinecone" }
    end
    a.job, b.job = job(), job()
    assert(leases.Acquire(a, a.job, 1.4))
    H.equal(logistics.Available(base, box, "pinecone"), 0)
    H.equal(leases.Acquire(b, b.job, 1.4), false)
    a:CancelJob()
    H.equal(logistics.Available(base, box, "pinecone"), 1)
    H.equal(logistics.Stock(base, "pinecone"), 2)
    assert(leases.Acquire(b, b.job, 1.4))
    S.advance(120)
    H.equal(leases.TakeSource(b), false)
    b:CancelJob()
    H.equal(logistics.Available(base, box, "pinecone"), 1)
end)

H.test("Navigation: new cells count during a detour but oscillating between visited cells times out", function()
    local p = S.player()
    local _, base = S.base(p)
    local w, tree = S.pet("pigman", p).components.pal_worker, S.entity("evergreen", 10)
    w.base, w.job = base.inst, { kind = "chop", target = tree }
    local goal = tree:GetPosition()
    local function moving(x)
        w.inst.x = x
        return navigation.Advancing(w, tree, goal, w.inst:GetPosition(), (x - goal.x)^2)
    end
    local cost = navigation.Estimate(base, w.inst, tree)
    assert(moving(0))
    S.advance(11)
    assert(moving(-2))
    S.advance(11)
    assert(moving(-4))
    S.advance(12)
    assert(moving(-2))
    S.advance(8)
    H.equal(moving(-4), false)
    w.inst.x = 0
    assert(navigation.Estimate(base, w.inst, tree) > cost)
    S.advance(91)
    H.equal(navigation.Estimate(base, w.inst, tree), cost)
end)

H.test("Dispatch: a stale worker cannot release a replacement claim on the same target", function()
    local p = S.player()
    local _, base = S.base(p)
    local w, tree = S.pet("pigman", p).components.pal_worker, S.entity("evergreen", 10)
    w.base, w.job = base.inst, { kind = "chop", target = tree }
    assert(base:Reserve(tree, w.inst))
    assert(leases.Acquire(w, w.job, 1.4))
    base:ReleaseTarget(tree, w.inst)
    assert(base:Reserve(tree, w.inst))
    local newer = base.reservations[tree]
    H.equal(leases.Valid(w), false)
    w:CancelJob()
    H.equal(base.reservations[tree], newer)
end)

H.test("Navigation: changing sides at a large obstacle does not restart the stall clock", function()
    local p = S.player()
    local _, base = S.base(p)
    local w, rock = S.pet("pigman", p).components.pal_worker, S.entity("rock1", 12)
    rock.GetPhysicsRadius = function() return 2.5 end
    TheWorld.Pathfinder = { IsClear = function() return true end }
    w.base, w.job = base.inst, { kind = "mine", target = rock }
    assert(leases.Acquire(w, w.job, 3.35))
    local function tick()
        local q, here = leases.Approach(w), w.inst:GetPosition()
        local distance = (q.x-here.x)^2 + (q.z-here.z)^2
        return navigation.Advancing(w, rock, q, here, distance)
    end
    local first = leases.Approach(w)
    assert(rock.x - first.x > 2.5)
    assert(tick())
    S.advance(8)
    assert(tick())
    assert(leases.Approach(w) ~= first)
    S.advance(12)
    H.equal(tick(), false)
end)

local function relay()
    local p = S.player()
    local _, base = S.base(p, 5)
    local box = S.box(p, base, nil, 8, 0)
    local _, zone = S.station(base, "area", nil, 360, 0)
    local field = S.box(p, base, nil, 361, 0)
    local pet = S.pet("beefalo", p)
    local w = pet.components.pal_worker
    w:SetFollowOnly(false, base.inst)
    base.workers[pet] = true
    w.plan = { role = "haul", area = zone.id }
    zone.source, zone.destination = logistics.ID(field), logistics.ID(box)
    zone.haulers = { pet.components.pal_genetics.id }
    pet.Transform:SetPosition(361, 0, 0)
    assert(field.components.container:GiveItem(S.item("log", 3)))
    local ledger = { prefab = "log", remaining = 10, collector = "absent" }
    base.handoffs = { [zone.source] = ledger }
    return base, pet, field, zone, ledger, box, p
end

H.test("Split stacks: release inherited native ownership, not a callback's deposit", function()
    for _, deposited in ipairs({false, true}) do
        local player = S.player()
        local holder = player.components.inventory
        local stack = S.item("seeds", 8)
        assert(holder:GiveItem(stack))
        local part, get = nil, stack.components.stackable.Get
        function stack.components.stackable:Get(count)
            part = get(self, count)
            local inv = part.components.inventoryitem
            inv.owner = player
            function inv:OnRemoved() self.owner = nil end
            if deposited then assert(holder:GiveItem(part)) end
            return part
        end
        local split = require("palcraft/items").DetachFrom(holder, stack, 1)
        H.equal(logistics.Quantity(stack), 7)
        if deposited then
            H.equal(split, nil)
            H.equal(part.components.inventoryitem.owner, player)
            assert(holder:GetItemSlot(part))
        else
            H.equal(split, part)
            H.equal(part.components.inventoryitem.owner, nil)
        end
    end
end)

H.test("Relay: charge the extracted stack, not unused capacity, and reject nested loading", function()
    local base, pet, field, _, ledger = relay()
    local load = require("palcraft/outpost").Load
    local nested
    field:ListenForEvent("itemlose", function()
        nested = load(base, pet, field)
        H.equal(require("palcraft/pal_alife").CanVirtualize(pet), false)
    end)
    local ok, parcel = load(base, pet, field)
    assert(ok and parcel == pet.components.pal_worker:Cargo())
    H.equal(nested, false)
    H.equal(logistics.Quantity(parcel), 3)
    H.equal(ledger.remaining, 7)
end)

H.test("Relay: a source revoked on removal or receipt gets its lot back exactly once", function()
    for _, event in ipairs({ "itemlose", "itemget" }) do
        S.reset()
        local base, pet, field, zone, ledger = relay()
        local emitter = event == "itemlose" and field or pet
        emitter:ListenForEvent(event, function() zone.source = nil end)
        H.equal(require("palcraft/outpost").Load(base, pet, field), false)
        H.equal(zone.source, nil)
        H.equal(ledger.remaining, 10)
        H.equal(pet.components.pal_worker:Cargo(), nil)
        H.equal(require("palcraft/items").Count(field.components.container, "log"), 3)
    end
end)

H.test("Relay: an itemlose listener can claim the lot before native owner cleanup", function()
    local base, pet, field, _, ledger, box = relay()
    local stack = field.components.container:GetItemInSlot(1)
    field:ListenForEvent("itemlose", function()
        assert(box.components.container:GiveItem(stack))
        stack:PushEvent("onputininventory", box)
        stack.components.inventoryitem.owner = nil
    end)
    H.equal(require("palcraft/outpost").Load(base, pet, field), false)
    H.equal(pet.components.pal_worker:Cargo(), nil)
    H.equal(box.components.container:GetItemInSlot(1), stack)
    H.equal(field.components.container:GetItemInSlot(1), nil)
    H.equal(ledger.remaining, 10)
end)

H.test("Relay: an offscreen carrier cannot take a source reserved during payment", function()
    local base, pet, field, _, ledger, _, p = relay()
    pet.components.pal_worker.virtual = true
    assert(base:Reserve(field, S.pet("beefalo", p)))
    H.equal(require("palcraft/outpost").Load(base, pet, field), false)
    H.equal(ledger.remaining, 10)
    H.equal(require("palcraft/items").Count(field.components.container, "log"), 3)
end)

H.test("Relay: another delivery promise leaves only one unit available to load", function()
    local base, pet, field, _, ledger, box, p = relay()
    box.components.pal_storage_owner.limit = 5
    TheWorld.Pathfinder = { IsClear = function() return true end }
    assert(deliver(carrier(p, base, "log", 4), box))
    local ok, parcel = require("palcraft/outpost").Load(base, pet, field)
    assert(ok)
    H.equal(logistics.Quantity(parcel), 1)
    H.equal(ledger.remaining, 9)
    H.equal(require("palcraft/items").Count(field.components.container, "log"), 2)
end)

H.test("Relay: itemget cannot finish the loading order or deliver its unchecked parcel", function()
    local base, pet, field, _, ledger, box = relay()
    local w, job = pet.components.pal_worker, base:JobFor(pet)
    assert(job and job.outpost and base:Reserve(field, pet) and w:Assign(job))
    local lease, nested, delivered = w._work_lease
    pet:ListenForEvent("itemget", function()
        delivered = w:Unload(base, box)
        nested = w:Complete()
        H.equal(w.job, job)
        H.equal(w._work_lease, lease)
    end)
    assert(w:Complete())
    H.equal(delivered, 0)
    H.equal(nested, false)
    H.equal(w:CargoCount(), 3)
    H.equal(logistics.Stock(base, "log"), 0)
    H.equal(ledger.remaining, 7)
    H.equal(base.reservations[field], nil)
end)

H.test("Relay: busy destination bays do not send the hauler to warehouse settings", function()
    local base, pet, field, _, ledger, box, p = relay()
    TheWorld.Pathfinder = { IsClear = function() return true end }
    assert(deliver(carrier(p, base, "log", 1), box))
    assert(deliver(carrier(p, base, "log", 1), box))
    local w = pet.components.pal_worker
    local _, waiting = base:StorageFor(field.components.container:GetItemInSlot(1), pet)
    assert(waiting)
    H.equal(base:JobFor(pet), nil)
    H.equal(w.status_text, waiting)
    H.equal(w.fix_action, nil)
    H.equal(ledger.remaining, 10)
end)
