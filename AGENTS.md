# 项目协作约束

## 1. 文档、流程与协作边界

- **设计基准**：[实施蓝图](docs/BLUEPRINT.md) 是玩法设计与数值的唯一基准；[ASCII 原型与操作索引](docs/ui-ascii/README.md) 维护界面、操作、返回路径和异常状态。
- **推进顺序**：先读相关章节、确认方案，再按蓝图 → ASCII → HTML → 游戏逻辑推进；保留既有原型编号，修改原型后执行 `node mock/sync.cjs`。
- **文档分工**：[架构](docs/ARCHITECTURE.md) 管模块、接口和数据边界；[计划](docs/PLAN.md) 区分设计、原型、演示和游戏进度；[发布信息](docs/RELEASE.md) 只记实际发布与已知限制；玩家指南并入根 [README](README.md)。
- **原位维护**：在原文件更新，历史通过 Git 查阅；禁止新增按版本、日期命名的设计、修复或验收文档。
- **默认严禁运行测试（硬红线）**：**除非用户当轮明确要求跑测试，否则绝对禁止运行 `sh tools/check.sh`、`lua tests/run.lua`、Python/Node 单元测试或任何回归测试套件！** 改完代码或资源后，只执行必要的资产编译、预览图生成与画廊实机录屏发布，严禁擅自加跑测试拖慢迭代。
- **授权与提交边界**：未经用户明确授权，禁止推送远程（`git push`）或上传工坊；当轮用户给出的写集、禁测、提交限制始终最高优先。
- **独立存档**：游戏与专服验证必须使用独立测试存档；`tools/package.sh` 只生成源码包，禁止隐式执行测试。
- **静音隔离**：测试与截图只对 QA 客户端使用专用静音设备、ALSA 空输出或进程静音；禁止仅依赖 `PULSE_SINK`，禁止改其他应用或系统默认音量。
- **静音与清场验收**：启动后以 `qa.audio()` 核对实际音频路由，QA 的 streams/routes/物理 ALSA handles 必须全为 0；结束以 `qa.stop()` 确认零残留进程。
- **参考模组只读**：`/jialiangc/bigdata/prjs/dst-mod-refs/` 仅供只读参考；零复制第三方代码、美术，零解混淆或解密加密 Lua。
- **交付口径**：报告本轮检查结果，历史结果不代表当前版本；真实双客户端、洞穴与长期平衡验收仍未完成，未经明确授权禁止上传工坊。

## 2. 伙伴原画、动作与复用原版红线

- **资源强绑定**：伙伴、全分支进化、特殊变异、建筑、精灵球、装备与补给必须绑定 `art_raw/` 定稿生成的 `pc_*` 自定义资源；禁止 `goldnugget`、`rocks`、`papyrus` 等原版染色占位。`sh tools/check.sh` 自动执行 `tests/assets.lua` 强制检查。
- **原画不可动**：`art_raw/pets/*.png` 原始 2D 手绘母版必须 100% 原样保留；升级伙伴禁止 3D/Blender NPR 烘焙、自定义 `.ksh` shader 和程序切骨纸片动画。`tools/petanim/` 仅保留共享资源编码、片段约定、特效与离线质检，不得恢复旧求解器。
- **六层独立**：按[蓝图 §24](docs/BLUEPRINT.md#s24)分离 AI 行为、动作状态图 SG、动作选择 Motion Router、动作资源 Bank、外观资源 Build、表现 FX。角色外观使用项目原画绘制的完整部件；动作、皮肤和特效分别维护，FX 不结算玩法。仅绑定已收服伙伴，不全局修改野生生物。
- **原生动作优先**：按物种和逻辑动作选最低合适的[制作等级](docs/BLUEPRINT.md#motion-levels)。牛使用 `beefalo` 六面 Bank 的 `idle_loop` / `walk_loop` / `run_loop` / `atk` / `graze_loop` / `sleep_*` / `hit` / `death`，禁止改成小狗跳跃步态。
- **牛统一皮肤**：基础、幼崽与不变之石始终使用 `pc_beefalo_skin`；商队/铁角使用各自 `build_only` 皮肤，特殊变异保留皮肤并叠加银蓝色。额带须在面片上方、月纹须在实际露出的侧腹；正常形态零重复乘色，禁止动作中突然换回灰色原牛。BILD v6 顶点、UV 与索引逐字节保真；标准/签名按实际不透明像素高度定标，铁角无匹配签名时保持原生装甲皮肤。
- **原生牛背向与货物**：共用 UV 的 `beefalo_body[0]/[7]` 必须在前头片恰好遮住、背向可见的高度接续额带，禁止正面双额带。货物使用真实 `swap_saddle`/`SADDLE`，半载/满载覆盖三个朝向索引；背向包裹必须露出躯干，卸空立即隐藏，不得只切换原生动画中不存在的旧 `slot_cargo` 层。
- **猎犬全家原生骨架**：`hound/firehound/icehound/frostfirehound` 全阶段与特殊变异始终使用 `hound_basic` / `hound` 四向 rig 与 `pc_*hound*_skin` 的 `build_only` 覆盖；保留原版粗壮腿部和步态。眼片必须为圆形眼白、清晰瞳孔与柔和眉线，禁止三角眯眼；技能只用原版 jump/atk/howl 搭配独立 40 FPS FX，禁止切回 `pc_buddy_*hound` 的 AI 长细腿帧表。世界与 `pc_live_pet` 必须共用外观解析；实机前先检查真正 ANIM/BILD 合成预览。
- **增量与临时切换**：L2 优先在同一原生 Bank 中补带 `pc_` 前缀的 `anim_only`，核对部件、索引、方向、握点与接缝，不覆盖原版片段名。已有身体符号沿用原名，新工具、额外部件、独立整身演出符号均加项目命名空间。只有不兼容同库且确需独立演出的非原版招牌片段（如 `sig_charge`）才临时切自定义 40 FPS 手绘 Bank；`onexit`、死亡、睡眠、冰冻、收球及任何中断都须恢复正确 Bank、朝向、倍率和当前皮肤与挂件。
- **新增整身手绘的身份审批**：纯手绘逐帧伙伴只用 `gpt-image-2.6-sunburst`；先审批朝右 `side=5`、留边 `14–18%` 的 walk，再生成其他整身片段。此处 walk 用于锁定原画身份，不替换 L0 原生步态。
- **双参考锁身份**：后续帧表必须使用 `[master.png, approved_walk.png]` 双参考，禁止脱离母版或获批步态自由重画。
- **手绘待机唯一正稿**：L0 原生待机按原片段播放。独立手绘的 `idle` 只能绑定忠于原始母版的一张标准直立 cel，`sx=sy=1.0`；零轮换、零橡皮筋拉伸，绝不绑定已漂移的 AI states cel。
- **体态与微动**：禁止额外添加程序化移动弹跳；补绘睡眠呼吸幅度 `<= 0.006`。手绘直立姿势保持挺拔自信，禁止无故弓背蹲伏或用形变缩身，躯干比例 `>= 0.98×`。不要以直立标准抹掉原生吃草、钻地、滑行、腾空、蓄力与卧睡等有意姿态。
- **零半透明近战残影**：禁止生成 `pc_fx_afterimage` 角色复制残影。

**按动作选型，不另设按角色或整包划分的等级。** L0 直接复用原生动作；L1 原生动作加独立 FX；L2 复用合适的原生首尾，补原创核心；L3 才编排完整原创演出。先以牛和猪人验证，再按[九组清单](docs/design/asset-inventory.md#appearances)推广。

**采样与美术预算**：招牌技能和核心演出 40 FPS；散射等采用少量 sprite 配合 40 FPS 曲线，禁止堆叠同质整身帧。需另绘的低频、边缘状态限制在 1～4 cel；独立手绘待机仍只用一格。原生片段照原时钟播放，不按此预算重画。

- **重建防回退**：通用美术流程只暂存清单内的伙伴成品包与 16 个固定基座建筑包，缺失或为空即停止。只用登记的专用编译器更新对应成品，尚无专用入口的变体从版本库恢复，禁止用旧流程覆盖。

## 3. 技能与劳作特效（FX）绝对禁令

**基础劳作与普攻必须克制**：

- `chop`、`mine`、`dig`、`pick`、`tend`、`haul`、`fish` 和基础近战 `attack` 禁止生成 `ground/shock`、`rune_*`、`orbit_*`、`fountain`、`vortex`、`pc_fx_glow_fx`、完整 `pc_fx_burst`、大型技能斩弧。
- 上述动作同样禁止 `pc_motion_fx` 魔法槽覆盖、动态 `Light`、Bloom、震屏；只在成功接触时使用 2–4 个受重力下落的微小材料碎屑/石片/水滴或微小定向表面火星。

**方向与节奏必须分型，禁止千篇一律的 0.4 秒向上火柱和霓虹频闪**：

| 技能类型 | 动态语法 |
|---|---|
| 斩击 | 水平横扫斩弧。 |
| 火 | 贴低处滚动的火浪。 |
| 冰 | 径向冰刺 + 下落雪花。 |
| 雷 | 自上而下落雷 + 表面电弧。 |
| 暗影 | 贴地向内坍缩的触须。 |
| 月亮 | 向外扩散的月环。 |
| 治疗 | `alpha <= 0.32` 的柔和圆形光晕。 |

- **透明度独立**：alpha 与 scale 分离，使用 16 阶 alpha 曲线，起止端点必须真 `alpha=0`；禁止靠缩成一个点消失。
- **柔光缓退**：普通技能使用 `LightOverride 0.45–0.62` 与平滑长尾光衰；禁止 `0.95` 强光配 `0.4s` 频闪。
- **进化与仪式**：约 3 秒三幕，轻柔汇聚 → 温暖绽光 → 丝滑长余辉消融；实体 `timeout` 必须严格大于动画时长，禁止提前截断尾迹。
- **蒸汽烟雾禁止乒乓**：温泉蒸汽、炉烟、冰箱冷雾不得烘入建筑工作循环做升起再缩回；建筑帧只保留固定基座的水纹/水流/炉光。
- **单向独立烟缕**：烟雾必须独立、错峰、非循环：`PlayAnimation(..., false)` → `animover` 回收；只向上/侧向漂升、柔和膨胀并溶至 `alpha=0`，禁止折返或倒放。

## 4. 建筑与营地交互红线

- **基座像素锁定**：石木地基固定，只允许局部构件动画；禁止整栋建筑上下晃动（`±1.5%`），禁止受击、建造、交接时整栋 squash/stretch。
- **营地专属 FX**：建筑环境特效只用 `anim/pc_camp_ambient.zip`；每设施最多 2 个低 alpha 层，补偿父建筑 `1.3–1.95×` 缩放，交叉淡化不得重置相位。
- **禁止战斗循环污染**：建筑禁止循环战斗 `fire/heal/lunar/ice/burst`、`fountain` 或 `ritual` 爆发；仓储、档案、食槽待机必须零粒子杂乱。
- **持续载体生命周期**：营地常驻 FX 禁止继承战斗光环的 6 秒超时。
- **状态刷新闭环**：炉子/孵化巢/矿脉/温泉/床在开始、完成、领取、受击恢复、睡眠、烧毁时都必须可靠刷新姿态。

## 5. 饥荒 DST 引擎与双端同步硬坑清单

- **Pristine 前完成双端配置**：`OnGround`、`LAYER_BACKGROUND`、`SetBloomEffectHandle`、`SetLightOverride`、`SetTwoFaced`/`SetSixFaced`、`AddLight()` 和全部 `net_*` 必须在 `inst.entity:SetPristine()` 前执行，禁止只放进 `ismastersim` 分支。
- **专服零装饰实体**：仅客户端需要的装饰子实体必须受 `not TheNet:IsDedicated()` 保护。
- **原子切 bank 与池复用**：原生 DST 没有 `AnimState:HasAnimation()`；首次播放与池复用统一使用 `AnimState:SetBankAndPlayAnimation(bank, clip, loop)`，防止 `FROMNUM` / `Could not find anim` 警告。
- **回收回调防重入**：`animover` 必须检查 `_pc_pooled`，禁止对已入池视觉实体再次执行回收或旧回调。
- **专服暂停陷阱**：服务端复制（如 `combat_replication.lua`）必须查 `TheNet:IsServerPaused()`；禁止前端 `IsPaused()`，其在专服可能常为 `true`。
- **父级缩放所有权**：FX `SetParent` 时补偿父级 `Transform:GetScale()`，禁止叠乘放大。
- **地形安全**：地面震波落点必须通过 `TheWorld.Map:IsPassableAtPoint` 校验。
- **颜色所有权**：受击闪光使用具名 `colouradder:PushColour/PopColour` 曲线，禁止覆盖或恢复旧颜色快照。
- **镜像正确入口**：FX 翻转只用 `AnimState:SetScale(-1, 1)`，禁止负数 `Transform:SetScale`。

## 6. UI、术语、音效与画廊（game-review）红线

- **术语锁定**：所有玩家可见中文统一「特殊变异 / 变异」，禁止「异色」；内部 `shiny` 数据键保持不变，保障存档兼容。
- **中文清晰度**：密集中文卡片/HUD 使用清晰的 `CHATFONT`（16–18px），标题用 `HEADERFONT`；禁止模糊小号 `BODYTEXTFONT`，技能卡禁止 `...` 截断。
- **活展示构图**：逐一维护 27 种伙伴的实际可见高度和锚点。`pc_live_pet.lua` 的 `native_height` 引用 `native_rig.PaintHeight`，新接原生片段另读取 `native_catalog.lua` 的 `height/width/center/bottom`。不得用临时布局值替代成品校准；底座与「演示动作」保持干净间距。
- **点击声只响一次**：避免 `ImageButton` 与 `forgeui` 重复播放点击音。
- **声音逐字核实**：每个原生 DST 音效路径及 `dynamicmusic.lua` Boss 事件键必须对照 `dst-official-scripts` 逐字确认；禁止猜路径或虚构 `pc_xxx` 音乐键。
- **录像随资源更新**：核心伙伴/FX/建筑资产变化后必须重录受影响的 `cast*`、`spa`、`evolve`、`wave12-*` 实机视频，禁止旧录像遮蔽新效果。
- **画廊发布清理**：始终使用 `python3 tools/publish_game_review.py --prune`，自动清理旧哈希与页面；保留总览 → 分类 → 单体详情三级层级及各自全分辨率 PNG 详情页。
