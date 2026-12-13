local H = require("harness")
local S = require("support")
local speech = require("palcraft/speech")

local function setup(owner)
    local player = owner or S.player()
    local pet, said = S.pet(), {}
    local function net()
        return { value = function(self) return self.current end, set = function(self, value) self.current = value end }
    end
    pet._pc_order, pet._pc_advice, pet._pc_activity = net(), net(), net()
    local c = pet.components
    c.pal_companion.owner = player.userid
    c.pal_companion.GetOwnerPlayer = function() return player end
    c.pal_worker.followonly = false
    c.pal_career = {
        profile = { personality = "foodie" }, status = "idle",
        GetBase = function(self) return self.base end, GetStation = function() end,
        Emote = function(_, line) said[#said + 1] = line end,
    }
    c.pal_upkeep = { data = {}, state = 0 }
    c.pal_sanity = { hunger = 95, sanity = 100, IsShadow = function() return false end }
    c.talker = { IsTalking = function() return false end }
    return pet, said, player
end

H.test("nearby complaints throttle per owner, honor personality and recover only once", function()
    S.reset()
    local pet, said, player = setup()
    local other, others = setup(player)
    local now = 0
    GetTime = function() return now end
    pet.components.pal_sanity.hunger, other.components.pal_sanity.hunger = 22, 5
    speech.Update(pet)
    speech.Update(other)
    H.equal(#others, 0)
    H.equal(said[1], "能来口好吃的吗？")
    now = 6
    speech.Update(other)
    H.equal(#others, 1)
    now = 40
    speech.Update(pet)
    H.equal(#said, 1)
    pet.components.pal_sanity.hunger = 95
    speech.Update(pet)
    H.equal(#said, 1)
    now = 49
    speech.Update(pet)
    speech.Update(pet)
    H.equal(#said, 2)
    pet.components.pal_sanity.hunger = 22
    now = 72
    speech.Update(pet)
    H.equal(#said, 2)
end)

H.test("a resolved distant problem never announces itself when the owner returns", function()
    S.reset()
    local pet, said, player = setup()
    player.x = 50
    pet.components.pal_career.status = "blocked"
    speech.Update(pet)
    H.equal(pet._pc_activity:value(), "alert")
    H.equal(#said, 0)
    player.x = 0
    pet.components.pal_career.status = "resting"
    speech.Update(pet)
    H.equal(pet._pc_activity:value(), "bed")
    H.equal(#said, 0)
    pet.components.pal_career.status = "working"
    pet.components.pal_worker.job = { kind = "water" }
    speech.Update(pet)
    H.equal(pet._pc_activity:value(), "water")
    H.equal(pet._pc_order:value():find("浇水", 1, true) ~= nil, true)
end)

H.test("meal advice distinguishes no feeder, empty cells and unsuitable food while resting", function()
    S.reset()
    local pet, _, owner = setup()
    local c = pet.components
    c.pal_sanity.hunger, c.pal_worker.meal_missing = 55, true
    c.pal_career.base, c.pal_career.status = {candidates = {}}, "resting"
    speech.Update(pet)
    H.equal(pet._pc_advice:value():find("建食槽", 1, true) ~= nil, true)
    local dish = S.entity("pc_pal_feeder")
    dish.components.pal_feeder = {}
    dish.components.container = {slots = {}}
    dish.components.pal_supply = {owner = owner.userid}
    c.pal_career.base.candidates[1] = dish
    speech.Update(pet)
    H.equal(pet._pc_advice:value():find("放进食槽", 1, true) ~= nil, true)
    dish.components.container.slots[1] = S.entity("rocks")
    speech.Update(pet)
    H.equal(pet._pc_advice:value():find("伙食要求", 1, true) ~= nil, true)
    c.pal_worker.meal_missing = nil
    speech.Update(pet)
    H.equal(pet._pc_activity:value(), "bed")
end)
