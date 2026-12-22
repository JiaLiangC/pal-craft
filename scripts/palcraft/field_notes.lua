local habitats = {
    forest="森林", plain="草原", rock="矿区", marsh="湿地", ice="冰原", rift="裂隙",
    pigman="forest", beefalo="plain", hound="plain", firehound="rock", icehound="ice",
    bee="plain", rabbit="plain", grassgekko="plain", otter="marsh", penguin="ice",
    rocky="rock", rook="rock", spider_warrior="forest", tallbird="rock", leif="forest",
    lavae="rock", frostfirehound="ice", bunnyman="rock", mole="plain", crow="plain",
    butterfly="plain", lightninggoat="plain", catcoon="forest", moonmoth="rift",
    saladmander="marsh", shadow_monkey="rift", cave_bat="rock",
}
local diets = { herbivore="草食", carnivore="肉食", omnivore="杂食", seeds="种子", nectar="花蜜",
    fuel="燃料", mineral="矿物", mechanical="机械" }
local activity = { day="白天", night="夜间", cave="洞穴", dusk="黄昏", all="全天" }
local fieldNotes = {
    pigman="沿林间小路找散落的木屋，白天看屋前。", beefalo="沿草原上的粪堆和足迹寻找成群的大兽。",
    hound="荒野传来低吼时先留好退路，再观察来客。", firehound="炎热时节的犬袭中，留意带火的身影。",
    icehound="寒冷时节的犬袭中，留意带霜的身影。", bee="白天靠近开花的草地，别惊动蜂巢。",
    rabbit="在草原洞口附近安静等一会儿。", grassgekko="看见会逃跑的草丛了吗？先别急着采。",
    otter="沿水边找成群活动的小动物。", penguin="入冬后沿海岸走，留意跳上岸的队伍。",
    rocky="在洞穴矿区找披着石甲的群居生物。", rook="留意棋盘地皮上的冲撞声，别站在正前方。",
    spider_warrior="成熟的巢穴受到惊扰时，守卫会现身。", tallbird="岩地鸟巢附近有个长腿守卫，先别碰蛋。",
    leif="伐木时留意突然站起的老树。", lavae="去熔岩池附近寻找炽热的幼体。",
    frostfirehound="这页没有野外目击记录。试试冷暖两系猎犬。",
    bunnyman="到地下村落等黄昏，先收好身上的肉。",
    mole="黄昏把矿石放到草地，留意移动的土包。", crow="找一片空旷草地，鸟儿落地后再靠近。",
    butterfly="白天去花丛，留意在花瓣间停留的翅膀。",
    lightninggoat="穿过沙漠寻找成群活动的长角兽。", catcoon="在落叶林的空心树桩附近等一等。",
    moonmoth="前往月岛，观察月树附近的微光。",
    saladmander="在月岛的石果灌丛附近寻找温热的身影。",
    shadow_monkey="洞穴进入梦魇阶段时，观察猴群的变化。",
    cave_bat="黄昏留意洞穴入口上方的黑翼。",
}

return { habitats = habitats, diets = diets, activity = activity, fieldNotes = fieldNotes }
