local H, S = require("harness"), require("support")

H.test("activity RPC only reaches the owner, merges repeated hits, and records the real death cause", function()
    S.reset()
    local oldRPC, oldSend, oldPlayer, oldStrings = CLIENT_MOD_RPC, SendModRPCToClient, ThePlayer, STRINGS
    local oldModule = package.loaded["palcraft/activity_log"]
    package.loaded["palcraft/activity_log"] = nil
    local log = require("palcraft/activity_log")
    local ok, err = pcall(function()
        local events, handler, time = {}, nil, 0
        GetTime = function() return time end
        STRINGS = { NAMES = { HOUND = "猎犬" } }
        CLIENT_MOD_RPC = { Test = { PC_ACTIVITY = {} } }
        local hud = { Push = function(_, entry) events[#events + 1] = entry end }
        ThePlayer = { HUD = { controls = { topright_root = {}, pc_eventlog = hud } } }
        log.Install({ modname = "Test", AddClientModRPCHandler = function(_, _, fn) handler = fn end })
        SendModRPCToClient = function(rpc, id, ...)
            H.equal(id, "KU_boss")
            H.equal(rpc, CLIENT_MOD_RPC.Test.PC_ACTIVITY)
            handler(...)
        end
        local pet, enemy = S.pet(), S.entity("hound")
        local c = pet.components
        pet.x, pet.z = 31, -20
        c.pal_companion.owner = "KU_boss"
        c.pal_career = require("components/pal_career")(pet)
        c.pal_sanity = {hunger = 12, sanity = 8, IsShadow = function() return false end}
        c.health.currenthealth = 36
        log.Attacked(pet, {attacker = enemy})
        time = 4
        c.health.currenthealth = 12
        log.Attacked(pet, {attacker = enemy})
        H.equal(events[1].seq, events[2].seq)
        H.equal(events[2].count, 2)
        H.equal(events[2].text:find("猎犬") ~= nil, true)
        H.equal(events[2].text:find("12/100") ~= nil, true)
        time = 10
        log.Attacked(pet, {attacker = enemy})
        H.equal(events[3].seq ~= events[2].seq, true)
        log.Needs(pet)
        log.Needs(pet)
        H.equal(#events, 5)
        c.pal_career:SetStatus("blocked")
        c.pal_career:SetStatus("idle")
        c.pal_career:SetStatus("blocked")
        H.equal(#events, 6)
        local society = require("components/pal_society")(TheWorld)
        TheWorld.components.pal_society = society
        function c.pal_companion:GetRecord() return nil end
        c.health.currenthealth = 0
        c.pal_career:RecordLoss("death", {cause = "pal_starvation"})
        log.Attacked(pet, {attacker = enemy})
        H.equal(#events, 7)
        H.equal(events[7].kind, "death")
        H.equal(events[7].x, 31)
        H.equal(events[7].z, -20)
        H.equal(events[7].text, "饿死")
        local reloaded = require("components/pal_society")(TheWorld)
        reloaded:OnLoad(society:OnSave())
        H.equal(reloaded.archive[1].cause, "饿死")
        H.equal(log.DeathCause({afflicter = enemy}), "被猎犬击杀")
        H.equal(log.DeathCause({cause = "fire"}), "被火烧死")
        H.equal(log.DeathCause({}), "死因不明")
    end)
    CLIENT_MOD_RPC, SendModRPCToClient, ThePlayer, STRINGS = oldRPC, oldSend, oldPlayer, oldStrings
    package.loaded["palcraft/activity_log"] = oldModule
    if not ok then error(err) end
end)
