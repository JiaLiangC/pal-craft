# Pal-Craft / 平衡体检

按独立阶段估计，不含状态机、地形、召唤物或完整联机战斗。预警需要结合实机复核。
默认队伍对 dragonfly 胜率 91.7%，胜场 TTK 146.4 秒。60 秒总 DPS 252.35，前 6 秒 256.12。
营地 100 天离屏 100 个半日，毛产差 -1594.7，腐败 0.0%。
每个可捕格 10000 次，冰火犬平均 6.516 次。

## 蓝图 §16

FAIL 0 / WARN 13 / PASS 49
共枚举 1,378,944 格，角色兼容 373,632 格，伤害技能实算 162,624 格。
满配三宠与同级同种无装备、技能、特性队比较，固定靶不还手。持续目标 1.8~2.3 倍，爆发上限 2.8 倍，工效 1.8~2.2 倍。
讨伐各取一场，主角低于 35% 标红。分阶秒数为场景预警值，非蓝图定值。小型目标与单阶段的短 TTK 需单独解读。

| 级别 | 项目 | 实测 |
|---|---|---|
| WARN | 单技能极值 | 2.86× 同级裸攻，含位面与克制，firehound / stage1 / pc_fang_badge / void_raid / mutateddeerclops |
| WARN | 讨伐 / daywalker2 | 击杀 44.0s，主角 66.9%，预警线 45s |
| WARN | 讨伐 / dragonfly | 未击杀 95.0s，主角 63.8%，预警线 45s |
| WARN | 讨伐 / lunarthrall_plant | 击杀 4.0s，主角 62.5%，预警线 30s |
| WARN | 讨伐 / malbatross | 击杀 19.2s，主角 65.3%，预警线 45s |
| WARN | 讨伐 / mutateddeerclops | 击杀 28.0s，主角 66.5%，预警线 30s |
| WARN | 讨伐 / mutatedwarg | 击杀 13.6s，主角 65.7%，预警线 30s |
| WARN | 讨伐 / shadowthrall_hands | 击杀 4.0s，主角 62.3%，预警线 30s |
| WARN | 讨伐 / shadowthrall_horns | 击杀 4.4s，主角 59.1%，预警线 30s |
| WARN | 讨伐 / shadowthrall_wings | 击杀 2.4s，主角 52.9%，预警线 30s |
| WARN | 讨伐 / sharkboi | 击杀 30.8s，主角 65.5%，预警线 45s |
| WARN | 讨伐 / worm_boss | 击杀 17.2s，主角 64.9%，预警线 30s |
| WARN | 营地工效 | 同级 1.589×，受库存和运输限制后毛产量 1.251× |
| PASS | 白值 / cave_bat | 生命 210 / 攻击 28，老宠单项上限 480 / 38 |
| PASS | 白值 / moonmoth | 生命 160 / 攻击 16，老宠单项上限 480 / 38 |
| PASS | 白值 / saladmander | 生命 230 / 攻击 32，老宠单项上限 480 / 38 |
| PASS | 白值 / shadow_monkey | 生命 220 / 攻击 31，老宠单项上限 480 / 38 |
| PASS | 讨伐 / alterguardian_phase1 | 击杀 47.2s，主角 65.6%，预警线 30s |
| PASS | 同级倍率 / alterguardian_phase1 | 60 秒 2.112×，前 6 秒 2.212× |
| PASS | 讨伐 / alterguardian_phase2 | 击杀 49.2s，主角 64.6%，预警线 30s |
| PASS | 同级倍率 / alterguardian_phase2 | 60 秒 2.112×，前 6 秒 2.212× |
| PASS | 讨伐 / alterguardian_phase3 | 击杀 52.4s，主角 63.7%，预警线 30s |
| PASS | 同级倍率 / alterguardian_phase3 | 60 秒 2.112×，前 6 秒 2.212× |
| PASS | 讨伐 / antlion | 击杀 22.4s，主角 64.1%，预警线 15s |
| PASS | 同级倍率 / antlion | 60 秒 2.004×，前 6 秒 2.088× |
| PASS | 讨伐 / bearger | 击杀 22.4s，主角 64.1%，预警线 15s |
| PASS | 同级倍率 / bearger | 60 秒 2.004×，前 6 秒 2.088× |
| PASS | 讨伐 / beequeen | 击杀 96.0s，主角 62.2%，预警线 45s |
| PASS | 同级倍率 / beequeen | 60 秒 2.004×，前 6 秒 2.088× |
| PASS | 讨伐 / crabking | 击杀 46.0s，主角 65.7%，预警线 45s |
| PASS | 同级倍率 / crabking | 60 秒 2.004×，前 6 秒 2.088× |
| PASS | 讨伐 / daywalker | 击杀 35.2s，主角 66.3%，预警线 30s |
| PASS | 同级倍率 / daywalker | 60 秒 2.127×，前 6 秒 2.397× |
| PASS | 同级倍率 / daywalker2 | 60 秒 2.130×，前 6 秒 2.220× |
| PASS | 讨伐 / deerclops | 击杀 15.2s，主角 65.4%，预警线 15s |
| PASS | 同级倍率 / deerclops | 60 秒 2.036×，前 6 秒 2.114× |
| PASS | 同级倍率 / dragonfly | 60 秒 2.054×，前 6 秒 2.147× |
| PASS | 讨伐 / klaus | 击杀 58.0s，主角 65.9%，预警线 45s |
| PASS | 同级倍率 / klaus | 60 秒 2.004×，前 6 秒 2.088× |
| PASS | 同级倍率 / lunarthrall_plant | 60 秒 2.245×，前 6 秒 2.354× |
| PASS | 同级倍率 / malbatross | 60 秒 2.004×，前 6 秒 2.088× |
| PASS | 讨伐 / moose | 击杀 22.4s，主角 64.1%，预警线 15s |
| PASS | 同级倍率 / moose | 60 秒 2.004×，前 6 秒 2.088× |
| PASS | 讨伐 / mutatedbearger | 击杀 36.8s，主角 65.4%，预警线 30s |
| PASS | 同级倍率 / mutatedbearger | 60 秒 2.245×，前 6 秒 2.354× |
| PASS | 同级倍率 / mutateddeerclops | 60 秒 2.287×，前 6 秒 2.394× |
| PASS | 同级倍率 / mutatedwarg | 60 秒 2.245×，前 6 秒 2.354× |
| PASS | 同级倍率 / shadowthrall_hands | 60 秒 2.260×，前 6 秒 2.513× |
| PASS | 同级倍率 / shadowthrall_horns | 60 秒 2.260×，前 6 秒 2.513× |
| PASS | 同级倍率 / shadowthrall_wings | 60 秒 2.260×，前 6 秒 2.513× |
| PASS | 同级倍率 / sharkboi | 60 秒 2.004×，前 6 秒 2.088× |
| PASS | 讨伐 / stalker_atrium | 击杀 104.4s，主角 88.0%，预警线 30s |
| PASS | 同级倍率 / stalker_atrium | 60 秒 2.127×，前 6 秒 2.397× |
| PASS | 同级倍率 / worm_boss | 60 秒 2.127×，前 6 秒 2.397× |
| PASS | 老宠组队 / pigman | 织影者与天体三阶段共胜 16 / 16 场 |
| PASS | 老宠组队 / beefalo | 织影者与天体三阶段共胜 15 / 16 场 |
| PASS | 老宠组队 / hound | 织影者与天体三阶段共胜 14 / 16 场 |
| PASS | 老宠组队 / bee | 织影者与天体三阶段共胜 14 / 16 场 |
| PASS | 老宠组队 / rocky | 织影者与天体三阶段共胜 15 / 16 场 |
| PASS | 猪王贡箱 | 共 40 箱，周峰值 3 箱，检查投入与奖励等级 |
| PASS | 矿脉 | 再生 33 次，精华维护 10 次 |
| PASS | 食物收支 | 缺 0.0 份，浪费 0.0%，无肉场景产出 0 份 |
