# Pal-Craft 发布信息

| 项目 | 当前记录 |
|---|---|
| 游戏 | 饥荒联机版，Steam App ID 322330 |
| 工坊 | [暗影工坊 Pal-Craft](https://steamcommunity.com/sharedfiles/filedetails/?id=3854783159)，物品 ID 3854783159 |
| 公开版本 | 0.7.0，开发预览版。发布记录对应 `8038b9c`，更名对应 `4c4e1ad` |
| 源码 | [JiaLiangC/pal-craft](https://github.com/JiaLiangC/pal-craft)，主分支 `main` |
| 网页 | [交互演示](https://pal-craft-2f692e95.sslip.io/) 使用假数据。功能进度见[开发计划](PLAN.md) |
| 标题与版本 | [modinfo.lua](../modinfo.lua) |
| 双语文案 | [工坊描述](../workshop/description.txt)、[玩家指南](../README.md) |

## 版本与差异

- 0.7.0 加入专属捕捉球、球袋、伙伴工作动作、分步派工和遇袭、死亡记录。
- 0.6.4 把工种与工作范围分开，按实际睡眠时长恢复生命和理智。
- 0.6.3 支持空手右键木牌和箱子改名。
- 仓库开发版已推进至 0.8.0，使用独立的 v4 记录，包含四季核心与矿脉耐久。尚未上传工坊，不能将源码集成或单元测试视为公开发布。

## 打包和更新

1. 发布前核对 `modinfo.lua`、包名、玩家指南、双语描述和更新说明。脚本里的发布备注需替换为本次内容。
2. 在项目根目录运行 `sh tools/package.sh`。从 `dist/` 解压对应版本的压缩包，在解压后的 `pal-craft/` 一级应能直接看到 `modmain.lua` 和 `modinfo.lua`。包内 README 从项目首页的玩家部分生成。
3. 只有明确授权发布后才更新现有工坊条目。使用已登录 Steam 的同一用户，在游戏 `bin64/` 下执行下列命令。先将三个目录变量设为绝对路径，`CONTENT` 指向解压后的模组目录。

```sh
SteamAppId=322330 SteamGameId=322330 DST_INSTALL_DIRECTORY="$DST" \
  python3 "$REPO/tools/workshop_update.py" "$CONTENT"
```

4. 修改标题或描述时分别追加 `--title`、`--description`。核对返回的物品 ID、公开页面和订阅版本后更新此页。推送源码、发布演示和更新工坊是三个独立操作。

## 存档与已知限制

房主、客户端、地面和洞穴须使用同一版本，切换分片前收回伙伴。0.8.0 开发版仅接受 v4 记录，使用独立测试世界。完整双客户端、实际洞穴迁移、客户端视觉挂点与长期平衡仍需实机验证；空渲染专服的动作长度和存档检查不替代这些验收。网页进度与实际游戏存档独立。
