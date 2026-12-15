local H, S = require("harness"), require("support")
local traits, skills = require("palcraft/pal_traits"), require("palcraft/pal_skills")
H.test("T04: twelve pure natures have identical numeric results and distinct flavor", function()
    local pet = S.pet() local count, baseline = 0, require("palcraft/pal_growth").GetStats(S.pet())
    for id, nature in pairs(traits.Natures) do
        count = count + 1 pet.components.pal_genetics.nature = id
        local stats = require("palcraft/pal_growth").GetStats(pet)
        H.equal(stats.damage, baseline.damage) H.equal(stats.work, baseline.work) H.equal(stats.hunger, baseline.hunger)
        H.equal(type(nature.habit), "string")
    end
    H.equal(count, 12)
end)
H.test("T04: exactly twenty abilities validate one or two distinct slots", function()
    local count = 0
    for id in pairs(traits.Abilities) do count = count + 1 H.equal(traits.CleanAbilities({ id })[1], id) end
    H.equal(count, 20) H.equal(traits.CleanAbilities({}), nil)
    H.equal(traits.CleanAbilities({ "swift_foot", "swift_foot" }), nil)
    H.equal(traits.CleanAbilities({ "swift_foot", "healer", "sturdy" }), nil)
end)
H.test("T04: 38 skills are split 14 life,16 combat,8 endgame with three level slots", function()
    local counts = { life = 0, combat = 0, endgame = 0 }
    H.equal(#skills.Ordered, 38)
    for _, id in ipairs(skills.Ordered) do local d = skills.Skills[id] counts[d.category] = counts[d.category] + 1
        H.equal(type(require("palcraft/strings").SkillArt[id]), "string") end
    H.equal(counts.life, 14) H.equal(counts.combat, 16) H.equal(counts.endgame, 8)
    for _, row in ipairs({ { 1, 1 }, { 5, 2 }, { 12, 3 }, { 20, 3 } }) do H.equal(skills.SlotCount(S.data(nil, "pigman", row[1])), row[2]) end
end)
H.test("T04: free skill replacement rejects duplicates, locked slots and incompatible roles", function()
    local pet = S.pet("pigman", nil, 5)
    H.equal(skills.Learn(pet, "tidy_pickup"), true) H.equal(skills.EquipSkill(pet, 2, "tidy_pickup"), true)
    H.equal(skills.EquipSkill(pet, 1, "tidy_pickup"), false) H.equal(skills.EquipSkill(pet, 3, "replant"), false)
    H.equal(skills.EquipSkill(pet, 1, "lunar_stomp"), false)
    H.equal(pet.components.pal_genetics.growth.xp, 160)
end)
H.test("T04: fourth-tier books require real Boss progress and teach old compatible pets", function()
    local p = S.player() local pet = S.pet("hound", p, 12)
    H.equal(skills.LearnFromBook(pet, "pc_skillbook_void_raid"), false)
    TheWorld.components.pal_society.boss_personal[p.userid] = { shadowthrall = { count = 1 } }
    H.equal(skills.LearnFromBook(pet, "pc_skillbook_void_raid"), true)
    H.equal(skills.EquipSkill(pet, 3, "void_raid"), true)
    local book = S.spawn("pc_skillbook_enlightened_beam") p.components.inventory:GiveItem(book)
    H.equal(require("components/pal_capture").UseItemOn(p, pet, book), false) H.equal(book:IsValid(), true)
end)
