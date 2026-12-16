# Pal-Craft / 平衡体检

按独立阶段估计，不含状态机、地形、召唤物或完整联机战斗。预警需要结合实机复核。
默认队伍对 dragonfly 胜率 95.8%，胜场 TTK 124 秒。60 秒总 DPS 272.58，前 6 秒 288.22。
营地 100 天离屏 100 个半日，毛产差 -1594.7，腐败 0.0%。
每个可捕格 10000 次，冰火犬平均 6.516 次。

## 蓝图 §16

FAIL 24 / WARN 15 / PASS 23
共枚举 1,378,944 格，角色兼容 538,944 格，伤害技能实算 325,248 格。
满配三宠与同级同种无装备、技能、特性队比较，固定靶不还手。持续目标 1.8~2.3 倍，爆发上限 2.8 倍，工效 1.8~2.2 倍。
讨伐各取一场，主角低于 35% 标红。分阶秒数为场景预警值，非蓝图定值。小型目标与单阶段的短 TTK 需单独解读。

| 级别 | 项目 | 实测 |
|---|---|---|
| FAIL | 同级倍率 / alterguardian_phase1 | 60 秒 2.663×，前 6 秒 3.073× |
| FAIL | 同级倍率 / alterguardian_phase2 | 60 秒 2.663×，前 6 秒 3.073× |
| FAIL | 同级倍率 / alterguardian_phase3 | 60 秒 2.663×，前 6 秒 3.073× |
| FAIL | 同级倍率 / antlion | 60 秒 2.495×，前 6 秒 2.881× |
| FAIL | 同级倍率 / bearger | 60 秒 2.495×，前 6 秒 2.881× |
| FAIL | 同级倍率 / beequeen | 60 秒 2.495×，前 6 秒 2.881× |
| FAIL | 同级倍率 / crabking | 60 秒 2.495×，前 6 秒 2.881× |
| FAIL | 同级倍率 / daywalker | 60 秒 2.386×，前 6 秒 2.909× |
| FAIL | 同级倍率 / daywalker2 | 60 秒 2.689×，前 6 秒 3.099× |
| FAIL | 同级倍率 / deerclops | 60 秒 2.558×，前 6 秒 2.955× |
| FAIL | 同级倍率 / dragonfly | 60 秒 2.558×，前 6 秒 2.948× |
| FAIL | 同级倍率 / klaus | 60 秒 2.495×，前 6 秒 2.881× |
| FAIL | 同级倍率 / lunarthrall_plant | 60 秒 2.880×，前 6 秒 3.300× |
| FAIL | 同级倍率 / malbatross | 60 秒 2.495×，前 6 秒 2.881× |
| FAIL | 同级倍率 / moose | 60 秒 2.495×，前 6 秒 2.881× |
| FAIL | 同级倍率 / mutatedbearger | 60 秒 2.880×，前 6 秒 3.300× |
| FAIL | 同级倍率 / mutateddeerclops | 60 秒 2.953×，前 6 秒 3.385× |
| FAIL | 同级倍率 / mutatedwarg | 60 秒 2.880×，前 6 秒 3.300× |
| FAIL | 同级倍率 / shadowthrall_hands | 60 秒 2.615×，前 6 秒 3.123× |
| FAIL | 同级倍率 / shadowthrall_horns | 60 秒 2.615×，前 6 秒 3.123× |
| FAIL | 同级倍率 / shadowthrall_wings | 60 秒 2.615×，前 6 秒 3.123× |
| FAIL | 同级倍率 / sharkboi | 60 秒 2.495×，前 6 秒 2.881× |
| FAIL | 同级倍率 / stalker_atrium | 60 秒 2.386×，前 6 秒 2.909× |
| FAIL | 同级倍率 / worm_boss | 60 秒 2.386×，前 6 秒 2.909× |
| WARN | 单技能极值 | 4.12× 同级裸攻，含位面与克制，butterfly / stage1 / pc_fang_badge / void_raid / alterguardian_phase1 |
| WARN | 讨伐 / crabking | 击杀 42.0s，主角 60.1%，预警线 45s |
| WARN | 讨伐 / daywalker2 | 击杀 40.0s，主角 61.0%，预警线 45s |
| WARN | 讨伐 / deerclops | 击杀 14.0s，主角 59.5%，预警线 15s |
| WARN | 讨伐 / lunarthrall_plant | 击杀 3.6s，主角 55.1%，预警线 30s |
| WARN | 讨伐 / malbatross | 击杀 17.2s，主角 59.8%，预警线 45s |
| WARN | 讨伐 / mutateddeerclops | 击杀 24.8s，主角 59.4%，预警线 30s |
| WARN | 讨伐 / mutatedwarg | 击杀 12.0s，主角 56.8%，预警线 30s |
| WARN | 讨伐 / shadowthrall_hands | 击杀 3.6s，主角 56.7%，预警线 30s |
| WARN | 讨伐 / shadowthrall_horns | 击杀 4.0s，主角 56.7%，预警线 30s |
| WARN | 讨伐 / shadowthrall_wings | 击杀 2.0s，主角 46.4%，预警线 30s |
| WARN | 讨伐 / sharkboi | 击杀 28.0s，主角 60.4%，预警线 45s |
| WARN | 讨伐 / stalker_atrium | 未击杀 90.0s，主角 86.0%，预警线 30s |
| WARN | 讨伐 / worm_boss | 击杀 16.0s，主角 60.8%，预警线 30s |
| WARN | 营地工效 | 同级 1.589×，受库存和运输限制后毛产量 1.251× |
| PASS | 白值 / cave_bat | 生命 210 / 攻击 28，老宠单项上限 480 / 38 |
| PASS | 白值 / moonmoth | 生命 160 / 攻击 16，老宠单项上限 480 / 38 |
| PASS | 白值 / saladmander | 生命 230 / 攻击 32，老宠单项上限 480 / 38 |
| PASS | 白值 / shadow_monkey | 生命 220 / 攻击 31，老宠单项上限 480 / 38 |
| PASS | 讨伐 / alterguardian_phase1 | 击杀 42.4s，主角 56.9%，预警线 30s |
| PASS | 讨伐 / alterguardian_phase2 | 击杀 44.4s，主角 58.1%，预警线 30s |
| PASS | 讨伐 / alterguardian_phase3 | 击杀 48.0s，主角 58.8%，预警线 30s |
| PASS | 讨伐 / antlion | 击杀 21.2s，主角 60.2%，预警线 15s |
| PASS | 讨伐 / bearger | 击杀 21.2s，主角 60.2%，预警线 15s |
| PASS | 讨伐 / beequeen | 击杀 80.0s，主角 60.4%，预警线 45s |
| PASS | 讨伐 / daywalker | 击杀 33.6s，主角 63.1%，预警线 30s |
| PASS | 讨伐 / dragonfly | 击杀 124.0s，主角 53.5%，预警线 45s |
| PASS | 讨伐 / klaus | 击杀 53.2s，主角 60.3%，预警线 45s |
| PASS | 讨伐 / moose | 击杀 21.2s，主角 60.2%，预警线 15s |
| PASS | 讨伐 / mutatedbearger | 击杀 33.6s，主角 59.7%，预警线 30s |
| PASS | 老宠组队 / pigman | 织影者与天体三阶段共胜 16 / 16 场 |
| PASS | 老宠组队 / beefalo | 织影者与天体三阶段共胜 15 / 16 场 |
| PASS | 老宠组队 / hound | 织影者与天体三阶段共胜 14 / 16 场 |
| PASS | 老宠组队 / bee | 织影者与天体三阶段共胜 15 / 16 场 |
| PASS | 老宠组队 / rocky | 织影者与天体三阶段共胜 16 / 16 场 |
| PASS | 猪王贡箱 | 共 40 箱，周峰值 3 箱，检查投入与奖励等级 |
| PASS | 矿脉 | 再生 33 次，精华维护 10 次 |
| PASS | 食物收支 | 缺 0.0 份，浪费 0.0%，无肉场景产出 0 份 |
