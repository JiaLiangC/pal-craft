# 暗影工坊 0.5.0 / Shadow Workshop

## 中文操作指南

1. 订阅后由房主在世界模组页启用。地面、洞穴和所有客户端须使用同一版本。升级前备份存档，不要同时启用本地副本和工坊版。
2. 科学机器制作草绳暗影球。拿起空球，右键可捕捉生物投掷，每次野生捕捉消耗 5 点理智。高级伙伴需要强化封印球。右键背包中的装载球释放，空球命中自己的伙伴可免费收纳。特殊伙伴首次安置有材料要求。
3. 右键监工台，从营地总览点击伙伴查看动态档案和装备。工作分配页的罗马数字表示适应性，列头调整岗位优先级。生产物流页设置自动补给目标。只有主人能授权共管，授权不改变伙伴归属。
4. 伙伴工作和近距离随行能升级，等级上限 10。照料和合适的饮食会提高信赖。把制作好的工具或饰品放在背包中，在手册的装备页穿戴或卸下。每只伙伴有一个工具槽和一个饰品槽。
5. 在收藏箱切换背包和箱内列表，点击装载球存取；可搜索、比较、标星和锁定。每箱 48 只，取回前先解锁，拆除前先取空。个人所有权不因共同管理基地而转移。
6. 孵化巢放入两颗本人同科伙伴球和三份蜂蜜，或一份蜂王浆。鸟类和龙蝇类另需对应蛋。检查遗传与材料后开始孵化，完成后先取出后代。皮弗娄牛的驮包可全部取出。
7. 进出洞穴前先收纳随行伙伴，确认球已回到玩家库存。装备随伙伴保存，驮包和搬运货物落地，请另外拾取。已放出的伙伴不会跨分片自动跟随。

## English Guide

1. Subscribe and enable this server mod in the world's Mods tab. Use the same version on all clients and both surface and cave shards. Back up the world before upgrading. Do not load a local copy alongside the Workshop copy.
2. Craft a basic sphere at a Science Machine. Hold an empty sphere and right-click an eligible wild creature. A wild throw costs 5 sanity. Some species require a reinforced sphere. Right-click a filled sphere in your inventory to release its companion. Hit your own companion with an empty sphere to recall it. Special species may require initial supplies.
3. Right-click the base terminal. Select a portrait to see the companion profile and gear. Roman numerals show job suitability, not job priority. Choose posts in the assignment matrix and set workshop targets on the supply page. The base owner can share management without transferring pet ownership.
4. Work and nearby adventures grant experience up to level 10. Care and appropriate meals build trust. Keep crafted gear in your inventory and equip it from the profile. Each companion has a tool slot and a charm slot.
5. Each personal archive stores 48 filled spheres. Search, compare, favorite and lock entries. Unlock before retrieving; empty the archive before dismantling.
6. In the nursery, insert two of your own compatible parent spheres and either three honey or one royal jelly. Birds and larvae need an extra egg. Review inheritance and materials, start incubation, then collect the offspring.
7. Recall followers before changing shards. Gear stays with the companion. Cargo drops when recalled, so pick it up separately. Active companions stay on their original shard.

The interface is primarily in Simplified Chinese. This is a development preview, not a full English localization.

## 开发与验收

游戏内截图来自独立的 Linux DST 765779 测试世界。通过游戏命令布置场景、推进孵化和触发原版分片迁移，实测界面、岗位优先级、驮包取物、收藏箱持久化与权限。单客户端随身装载球跨地面、洞穴再返回，三次核对同一档案 ID、主人、装备与信赖，确认仅一个副本。未把单客户端双分片测试当作两位玩家并发测试。多人长期平衡与性能仍待采样。

运行 `python3 tools/build_forge.py` 和 `python3 tools/build_world.py` 可用 Pillow 重建自制图集和建筑、装备动画。游戏不需要 Python。伙伴动画引用玩家已安装的 DST 数据，不随模组分发原版脚本或模型。
