# LCFloatingMenu · LiveContainer 浮窗插件（二次开发）

给 [LiveContainer](https://github.com/LiveContainer/LiveContainer) 用的悬浮菜单插件，由 TweakLoader 注入 LC 本体和游客 App。
当前「切换手势」三选一：**系统（LC）**（多任务开着时用 LC 自带的后台切换，微珠不出现）、**微珠**（原版）、**侧滑轮盘**（贴边一段小弧，按住往里拉出两排图标的扁平弧）。多任务开关只决定轮盘拉出来是后台任务 + 弧后预览，还是纯启动器列表。

## 出处（重要）

- **原版出处**：本插件来自 [dompling/LC-SS-widget-export](https://github.com/dompling/LC-SS-widget-export)（仓库简介：LC + LCFloatingMenu），本仓库以它的 **1.0.48** 版本为基线。
- **宿主出处**：[LiveContainer/LiveContainer](https://github.com/LiveContainer/LiveContainer)，协议 AGPL-3.0，见 `src/LICENSE`。
- **定制链路**：1.0.48 原样 → 本地定制到 1.0.94（仓库首个提交 `01040fd` 就是这份基线）→ 1.1.x 起拆文件、砍冗余功能、加入新交互。
- **本仓库是二次开发版本**，不是官方发布，与原作者的官方版本无关；遇到问题不要报到上游，也不要拿这里的产物冒充原版。

## 目录

| 目录 | 内容 |
|---|---|
| `src/` | 插件与 LiveContainer 源码（仓库主体，448 个已跟踪文件） |
| `build/` | 构建脚本与各版本 release notes |
| `mock/` | 交互原型（可交互 HTML）与示意图 |
| `docs/` | 设计文档与实施方案 |

## 构建

Windows 下跑 `build/build-win.ps1`，版本号取自 `src/LCFloatingMenu/FMKit.h` 的 `FM_MENU_VERSION`，产物按版本号输出到相邻的 `LCFloatingMenu <版本>\` 目录。

## 协议

宿主代码为 AGPL-3.0，二次分发需保留 `src/LICENSE` 与出处说明；插件部分沿用上游项目条款，本仓库未另行添加 license。
