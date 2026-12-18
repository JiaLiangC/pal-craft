# Pal-Craft 数值研究台

从仓库根目录运行。依赖 Python 3.10+、Lua 5.1 和 Git（补丁自测）。无需 pip 或 npm。Lua JSON 编解码器使用 rxi/json.lua v0.1.2，MIT 许可随文件保留。

```sh
python3 tools/sim/run_sim.py extract
python3 tools/sim/run_sim.py combat --boss mutateddeerclops --hero wendy --weapon nightsword --armor footballhat --dodge .75 --runs 50
python3 tools/sim/run_sim.py economy --level 5 --offline .8
python3 tools/sim/run_sim.py montecarlo --samples 10000 --config '{"hp":0.25,"night":true,"fed":true}'
python3 tools/sim/run_sim.py lint
python3 tools/sim/run_sim.py all --out tools/sim/dist
python3 tools/sim/test_sim.py
python3 tools/sim/serve.py --port 8765
```

实时入口为 http://127.0.0.1:8765/ 。每个 POST /api/simulate 请求用新 Lua 进程，修改模组后再次调参即可重算。刷新页面可更新下拉目录。接口接受 application/json，限制为 64 KiB、两路并发、60 秒超时。体检页导出统一格式的 Lua 差异建议，支持物种生命与攻击、装备、技能、街区和 tuning 数字字面量。仅在本机导出，应用前可运行 `git apply --check pal-balance.diff`。不写回游戏。

静态托管只需将 dist 整个目录放在同一个 HTTP 路径下。本地可运行 `python3 -m http.server 8766 --directory tools/sim/dist --bind 127.0.0.1`。预计算模式只读。请通过 HTTP 访问，浏览器通常会阻止 file 协议加载 ESM 和 JSON。页面优先绘制内置 SVG 与表格，CDN 上的 Apache ECharts 5.6.0 加载后切换。静态站点无需暴露 Python 服务。

## 数据边界

- extract 从本机 DST scripts.zip 读取常量、tuning、preparedfoods、recipes、prefab 和组件。可用 `extract --zip PATH` 指定可信安装包，脚本会通过 Lua 执行其中的调参表和料理表。缺包时复用受版本控制的快照，解压或求值失败会报错。快照记录脚本 SHA-256、Boss 字段路径和特殊阶段参数。原版更新后需重新抽取。普通岩石没有统一的自然再生周期，资源表保留树苗、常青树、石果等实际周期。
- 模组数值由 sim_kernel.lua 直接 require。源码可调用的计算走真实函数。DST 场景依赖由最小实体、事件、仓库和计时器适配。未运行完整 DST 引擎，无法保证状态机、仇恨、碰撞、动画前摇、世界生成、路径、联机或地洞行为与实机一致。当前分支无 pal_alife_core，存在时自动加载，未来新增接口的行为尚未验证。
- `catalog` 列出实际 ID、技能兼容性和默认阵容。可以用 `--config` 传 JSON 对象或文件路径，也可将下列请求作为标准输入传给 `lua5.1 tools/sim/sim_kernel.lua`。批量 all 可按引擎名分组，顶层 seed 和 overrides 共用。默认 seed 为 42。

```json
{
  "engine": "combat",
  "boss": "stalker_atrium",
  "dodge": 0.8,
  "pets": [
    {
      "species": "pigman",
      "level": 20,
      "stage": "ascended",
      "form": "moon_pig",
      "affinity": "lunar",
      "gear": "pc_lunar_blade",
      "traits": ["tough_claws", "planar_bond"],
      "skills": ["enlightened_beam", "void_raid", "firestorm"],
      "cautious": true
    }
  ],
  "overrides": {
    "species": {"pigman": {"damage": 30}},
    "gear": {"pc_lunar_blade": {"planar_damage": 11}},
    "skills": {"void_raid": {"power": 1.4}},
    "district": {"golden_forestry": {"loading_speed": 0.2}},
    "tuning": {"COMPANION_ATTACK_PERIOD": 2.1}
  }
}
```

## 读数方法

**首营断粮回归**：运行 `python3 tools/sim/run_sim.py economy --level 1 --offline .8`。同时看第 11 天余粮、100 天累计缺口 `missing` 和实际产餐 `cooked`；用 `--config '{"meatPerDay":0}'` 去掉肉类供给作为对照。模拟与真实厨房共用临期补鲜缺口规则，但模拟仍按每半天的原料供给、运输与仓容估算，不模拟完整游戏的寻路和烹饪队列。

**战斗**。默认威尔逊、亮茄剑、亮茄甲、猪人、石虾、蜜蜂，24 场。传 `"pets":[]` 可单刷。角色、武器与单件护甲使用快照基础值，旺达取常龄，沃尔夫冈取强壮最大倍率。只模拟常规命中、基础耐久、位面和阵营加成，不含角色技能树、套装触发或更换备用武器。按原版攻击周期连续输出，走位只改变受击概率。每只宠的普攻、受击、技能冷却、治疗、主人连击与稳妥后撤接入 pal_genetics 和 pal_combat。假定已经解锁装备与书，按技能槽和角色兼容性过滤。默认 10 蜂蜜，可传 honey。图为首场轨迹，统计含所有场次，TTK 仅计胜场。对比靶保留属性和位面减伤，关闭敌方反击与转阶段，宠物贡献除以同级同种去掉装备、技能和特性的贡献。前 6 秒为爆发窗口，60 秒为持续窗口。

**阶段**。天体三阶段独立取入场血量，墨荒分别计算。蚁狮取中沙刺，日行者取最短冷却，蠕虫取 combat 默认间隔。优先使用有明确定义的常规 AoE，默认站距 spacing 为 2，范围内副目标暴露率 aoeExposure 为 0.5。未建模的特殊招式不会自动推断半径。龙蝇在 rageAt 比例（默认一半）以下触发一次原版时长暴怒。天体一阶段按阈值开盾，shieldSeconds 默认 3。织影者二阶段假定清召唤物需 soldierSeconds 秒，默认 8。克劳斯按原版血量比例复活一次。boss 的暗影、月亮归属按讨伐线分组。

**经济**。每天两次，按原版季长循环。staff 可配置 chop、harvest、kindle、mine、apiary、haul 人数，总数受监工台限制。默认均分，余数从第一项开始。rates 为地图每名工宠单位速度的每日输入，默认依次 12、24、8、8、4、48，表示木头、浆果、锅次、石头、采蜜和运输容量。可调 initial、capacity、meatPerDay、winterFarm、temperatures、riftDay、goldPerRock。模型默认日供小肉 12，冬季农产 50%，每块普通矿附带金块期望 0.05。严寒和酷热每天分别需 4 和 2 份燃料。换季可撑天数取近三日粮耗与燃料预算的较小值。季初裂隙检查守卫，缺防时暂停半日农收。满级默认有矿脉，可用 vein 指定。

营地使用同级、相同岗位的工作速度累计比与受限毛产量比分开报告。料仓按半日结算，肉丸按热量计份并按批次腐败，食性、食材逐件腐败与运输路线有简化。街区开关假定布局与发现条件已满足。离屏半日按比例均匀分配，每名工人使用独立的 A-Life 代理，按岗位实测速率、成长、装备和街区加成计算日产能，再按内核的 0.85 系数折算。策略层按天气和作息累计工作量，营地统一结算运输、库存、口粮和烹饪约束。速率已含路程，模型保留小数期望产量，未模拟逐件装卸和世界实体事务。猪王使用真实类别成本与 SubmitTribute 周限制，矿脉执行原 prefab 回调，熔炉读取实际配方。

**捕捉与繁育**。按已解锁进度计算，限制专属球和仅繁育物种。hp、night、dusk、cave、moonisland、fullmoon、fed、rain、wet、status 传入实际判定。抽样率和解析概率分开，耗球、理智和递归材料期望使用后者。用受控随机数探测 PalNursery:Begin 的概率、保底、成本和时长，再重复采样至首次成功。shinyParents 可为 0、1、2。默认一次孵化槽，不计亲代捕捉时间。

**体检**。全组合枚举 27 物种、4 个阶段、14 件装备、38 个技能、24 个目标。检查职业兼容性，兼容伤害技能调用 ComputeDamage，单次极值只作为线索。全局扫描按标准队做固定靶和各一场讨伐，老宠分别组队挑战织影者与天体三阶段各 8 场。白值按老宠生命与攻击单项最大值筛查。蓝图 §16 给出倍率，主角 35% 来自任务要求。四阶 TTK 预警默认 15、45、30、30 秒，可传 floors 数组。经济检查覆盖周上限、奖励和配方投入、耐久收支及断供场景。FAIL 表示触线，WARN 提醒复核。告警数量不等于独立缺陷数量。
