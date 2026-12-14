# Pal-Craft 交互演示

直接用 Chrome、Edge 或 Firefox 打开 [index.html](index.html)。资源随页面提供，启动时无需安装依赖、连接 Steam 或运行游戏。页面使用内存里的假数据。刷新会重新生成初始数据，「重置」回到第一天的演示场景。

## 预览方法

- 点「原型目录」或按 `/` 搜索中文、操作或编号。输入 `B02` 可直接看「去哪里砍树」。也能用地址栏的 `#B02` 定位页面。
- 点「原图对照」查看当前页面的 ASCII 线框图及操作说明。左上角返回或 Esc 逐层退出。页脚箭头按原型编号浏览。
- 从「立即处理」给阿福喂肉丸。返回首页，点「安排工作」，选阿福、伐木、北部林场。更换收货箱需要确认，再到 D08 模拟交货。
- 在 G06 选「用满级黑牙试验」，选择宝石重铸。付费后可以保留或更换技能。在 E03 模拟受击与死亡，在 E05 快进复活。在 H04 选亲代词条后预览孵化。
- 在 I03 切换演示身份，在 B07 点地面并滚轮调范围。可用演示升级、补料、快进等按钮跳过等待。

## 演示边界

按[交互原型目录](../docs/ui-ascii/README.md)提供 79 个入口，包括[蓝图](../docs/COMPANION-PLAN-0.8.md)中的后续功能。状态仅用于预览流程。地图、战斗、生产、经营数字、物品、权限和计时采用样例或手动触发。背包用点击转移代替游戏内的拖放。个别高级选项共用同一套示例数据。真实联机校验、平衡和存档仍由游戏实现。演示不会读写玩家存档。

## 维护与检查

`app.js` 维护样例数据、导航和视图工具。界面按功能分在 `camp.js`、`companions.js`、`operations.js`、`adventure.js`。本地美术来自项目伙伴、建筑和功能图标原画，森林和营地背景专为预览制作。

在项目根目录执行 `node mock/sync.cjs`，从原型文件生成随页面加载的 `prototypes.js`。每个编号在 `pages` 中有对应视图。提交前运行 `node mock/sync.cjs --check`。

浏览器回归使用 Node.js、Playwright Core 和 Chrome。可将测试依赖安装在仓库外。

```bash
npm install --prefix /tmp/pcmock-browser playwright-core@1.57.0
NODE_PATH=/tmp/pcmock-browser/node_modules CHROME=/usr/bin/google-chrome node mock/test.cjs
```

测试核对原型编号与视图表、桌面和手机宽度、素材加载、关键流程及重置行为。
