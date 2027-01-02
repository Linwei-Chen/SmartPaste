<p align="center">
  <img src="docs/icon.png" width="112" alt="SmartPaste 应用图标">
</p>

<h1 align="center">SmartPaste</h1>

<p align="center"><strong>极致轻量、极速响应、完全本地的 macOS 剪贴板效率工具。</strong></p>

<p align="center">
  <a href="https://github.com/Linwei-Chen/SmartPaste/releases/latest"><img src="https://img.shields.io/github/v/release/Linwei-Chen/SmartPaste?color=blue" alt="最新版本"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.10%2B-orange?logo=swift" alt="Swift">
  <img src="https://img.shields.io/badge/dependencies-0-brightgreen" alt="零第三方依赖">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT 协议">
</p>

[English](README.md) · [Windows 版](Windows/README.md) · [功能详解](docs/features.md) · [架构说明](docs/architecture.md) · [性能实测](docs/performance.md) · [更新日志](CHANGELOG.md)

---

## SmartPaste 是什么？

**SmartPaste 是一款为重度剪贴板用户打造的原生 macOS 剪贴板历史与效率工具。** 它安静地常驻菜单栏，自动记住你复制过的内容，毫秒级搜索历史，并把你随手复制的一段文字整理成真正可用的结果——没有账号、没有订阅、没有遥测、不联网、没有多余臃肿的功能。

整个应用使用 **纯 Swift + AppKit 编写，零第三方依赖**。完整安装包只有 **约 2.7 MB**，空闲时 CPU 占用接近 **0%**，真实物理内存约 **14–16 MB**。它快，是因为需要加载的东西足够少；它安全，是因为你的数据根本没有上传的去处。

## 核心亮点

- **即开即用的剪贴板历史** —— 默认保留 200 条（可按条数、天数、磁盘占用配置），支持去重、置顶、来源应用记录，自动识别 **24 种内容类型**。
- **跟得上思路的搜索** —— 精确、模糊、正则、混合四种模式，实时高亮匹配，按类型一键筛选。
- **每次打开都在你预期的位置** —— 弹窗默认打开历史页；也可以在设置中选择“上次打开的页面”，自动回到上次停留的标签（支持文件夹、笔记和 Stack，重启后也保留）。
- **真正能办事的预览面板** —— 语法高亮、字符/词/行/Token 统计、**36 个内置变换**、自定义正则变换、复制后自动规则、撤销/重做、查找替换、图片 OCR、拖出、编辑为笔记、本地翻译。
- **收藏、文件夹、Snippets 与 Markdown 笔记** —— 收藏按最近到最远排列并支持在弹窗内拖动排序，把高频内容放在触手可及的位置，支持文件夹快捷键、检查清单、实时 Markdown 样式、自动保存与导出。
- **Stack 顺序粘贴队列** —— 一次收集多条内容，按顺序逐条粘贴进任意应用；支持列表/网格视图、拖入拖出、保存 Stack、粘贴后动作、TSV 表格拆分。
- **设备端 OCR 与翻译** —— ⇧⌘2 框选取字，⇧⌘1 截图翻译；还支持复制并翻译、预览翻译、笔记并排翻译（⌘L），全部使用 Apple 本地框架。
- **Quick Bar、引导、使用指南与小挑战** —— 可选的悬停展开悬浮球（默认关闭）、友好的首次启动引导、内置使用指南和帮助发现功能的小挑战。
- **隐私优先设计** —— 100% 本地存储，无网络代码、无遥测、无账号。窗口默认对录屏和截图隐藏，敏感应用与密码管理器内容自动掩码，掩码内容无法被收藏、编辑为笔记、拖出或拆分泄露。
- **中英双语、原生体验** —— 完整简体中文与 English 界面、全键盘操作、浅色/深色/跟随系统主题、紧凑布局、最高 175% 字号缩放。

## 功能详解

### 1. 自动记录你复制的一切

SmartPaste 能识别 24 种剪贴板内容：

`纯文本` · `富文本` · `Markdown` · `代码` · `命令` · `JSON` · `HTML` · `CSS` · `数字` · `银行卡` · `电话` · `密码` · `图片` · `文档` · `表格` · `链接` · `邮箱` · `颜色` · `视频` · `音乐` · `文件` · `文件夹` · `Figma` · `编码`

图片以内容寻址的 PNG blob 保存在应用本地数据中；复制的文件只保存**原始路径引用**，不会在磁盘上额外复制一份文件。

### 2. 瞬间找到并粘贴

按 **⌥⌘V** 在鼠标旁打开历史弹窗：直接输入搜索，↑↓ 选择，Enter 粘贴，⇧Enter 纯文本粘贴，⌥⌘C 收藏，Space 或 Shift 预览，⌥⌘P 固定弹窗。

搜索支持精确匹配、模糊匹配、正则表达式和日常使用的混合模式；筛选按钮可以快速只看文本、图片、链接、邮箱、颜色、代码、文件、数字或密码。

### 3. 预览、变换与快捷操作

打开预览面板，可以查看内容详情并直接处理：

- **36 个内置变换** —— 大小写转换、清理空白、列表整理、链接整理、JSON 格式化、颜色转换、编码解码、HTML→Markdown、修复断行等。
- **自定义变换与自动规则** —— 正则与内置步骤自由组合，可按内容类型、来源应用、来源网址、正则、最小行数等条件触发；复制时自动处理，同时保留原文用于纯文本粘贴。
- **常用动作** —— 复制、粘贴、打开链接、访达中显示、终端运行、写邮件、拖出、保存到收藏、编辑为笔记、发送到 Stack。
- **图片工具** —— 识别图片文字，⇧Enter 直接粘贴识别结果，或转为笔记。
- **翻译** —— 在预览中直接翻译当前条目（macOS 15+），支持撤销。

### 4. 笔记、收藏与 Snippets

收藏和自定义文件夹让常用片段只差一个快捷键。列表默认按最近到最远排列，清空搜索后可直接在弹窗内拖动片段调整顺序，顺序会跨重启保存。笔记是完整的 Markdown 文档，支持实时样式、可点击检查清单、列表续行、查找替换、导出、浮动窗口以及并排翻译。

### 5. Stack 顺序粘贴

Stack 是一个粘贴队列：连续复制多条内容，再按顺序粘贴到任意应用。支持列表/网格视图、拖入拖出、保存复用、把制表符分隔的文字拆成多个单元格，并可设置粘贴后动作（下一栏、Tab、回车、逗号、自定义文本等）。

### 6. 屏幕取字与翻译

- **⇧⌘2 屏幕取字**：在任意屏幕框选区域，使用 Vision 本地识别文字并写入剪贴板与历史；按空格可吸附窗口，Esc 取消。
- **⇧⌘1 截图翻译**：框选区域、识别文字并本地翻译。
- **复制并翻译**、**预览翻译**、**笔记 ⌘L 并排翻译** 覆盖你工作流中的每个翻译场景。翻译功能运行在按需启动的 helper 进程中，空闲时不占内存。

### 7. Quick Bar 与完整设置中心

在 **设置 → 外观** 中开启可选的 **Quick Bar（悬浮球）**，屏幕顶部会出现一个小巧的悬浮胶囊。悬停展开快捷操作（历史、收藏、笔记、新建笔记、屏幕取字、截图翻译），拖动可移动位置，右键可隐藏 1 小时、关闭悬浮球或打开设置。

设置中心包含 13 个分栏，覆盖通用、外观、快捷键、剪贴板、笔记、片段、自定义变换、规则、隐私、存储、取字与翻译、关于等全部选项，修改后即时生效。在 **设置 → 外观 → 打开弹窗时默认页面** 中，可以选择每次回到历史页，或者记住上次停留的页面。

## 隐私与安全

- **完全本地** —— 历史记录保存在本机 SQLite 数据库与内容寻址图片 blob 中（应用数据目录权限 0700，数据库/blob 文件权限 0600）。没有网络请求、没有统计分析、没有账号。
- **默认对录屏隐藏** —— 所有 SmartPaste 窗口默认不会出现在截图和录屏中；需要展示界面时可在隐私设置中关闭。
- **敏感内容掩码** —— 来自敏感应用列表的内容以及系统标记为 concealed 的剪贴板内容会永久掩码；密码管理器内容按“密码掩码”开关处理。
- **掩码内容全程保护** —— 掩码条目不能预览、加入收藏/文件夹、编辑为笔记、拖出或拆分成明文。
- **剪贴板安全** —— 变换选区、复制翻译等操作会快照并在适当条件下恢复剪贴板，避免覆盖你刚复制的新内容。
- **不堆砌 AI** —— SmartPaste 专注于确定、本地、透明的效率工具；OCR 与翻译使用 Apple 本地框架，不依赖远程服务。

## 安装

**Windows 10/11** 用户可直接下载免安装的 [SmartPaste for Windows](https://github.com/Linwei-Chen/SmartPaste/releases/tag/v1.1.1-windows)（解压后双击 `SmartPaste.exe` 即可使用），也可以参阅 [Windows 版构建与使用指南](Windows/README.md) 从源码构建。默认快捷键为 **Ctrl+Alt+V**。

### 下载安装包

1. 打开 [Releases](https://github.com/Linwei-Chen/SmartPaste/releases/latest)，下载 `SmartPaste-1.1.1-macOS.zip`。
2. 解压后把 `SmartPaste.app` 拖到 `/Applications`。
3. 首次打开时如果 macOS 提示“无法验证开发者”（开源构建未经过 Apple 公证），请右键 `SmartPaste.app` → **打开**，或执行：

   ```bash
   xattr -dr com.apple.quarantine /Applications/SmartPaste.app
   ```

4. 按提示授予 **辅助功能** 权限——全局快捷键与向其它应用粘贴需要它；只有使用屏幕取字/截图翻译（⇧⌘2 / ⇧⌘1）时才需要 **屏幕录制** 权限。

### 系统要求

- macOS 14.0 及以上（Apple Silicon / Intel）
- 翻译功能需要 macOS 15 及以上，并安装 Apple 翻译语言包
- 无任何外部依赖

## 默认快捷键

| 动作 | 快捷键 |
| --- | --- |
| 打开剪贴板历史 | ⌥⌘V（可选长按松开粘贴） |
| 纯文本粘贴 | ⇧⌘V |
| 添加到收藏 | ⌥⌘C |
| 切换预览 | ⌥⌘Space |
| 打开/关闭 Stack | ⌥⌘S |
| 加入 Stack | ⌃⌘S |
| 从 Stack 粘贴 | ⌃⌘V |
| 屏幕取字 | ⇧⌘2 |
| 截图翻译 | ⇧⌘1 |
| 新建笔记 | ⌥⌘X |
| 删除选中项 | ⌘⌫ |
| 固定弹窗 | ⌥⌘P |

弹窗内：直接键入搜索 · ↑↓ 移动 · Enter 粘贴 · ⇧Enter 纯文本粘贴 · 1–9 / ⌘1–9 粘贴第 N 项 · Shift（列表焦点时）或右键预览 · 空格预览 · ⌘F 搜索 · ⌘⌫ 删除 · ⌥⌘C 收藏 · ⌥⌘P 固定 · ⌥⌘Space 预览 · ⌘, 打开设置 · Esc / X 关闭 · Tab / ⇧Tab 跳 8 行 · ⌘←/→ 切换标签 · ⇧←/→ 切换筛选。

另外，**设置 → 快捷键 → 手势** 中提供了可选的双击修饰键打开弹窗手势（默认关闭）。

全部全局动作都可以在 **设置 → 快捷键** 中自定义：点击快捷键按钮后按下新的组合键（Esc 取消，Delete 清空），修改立即生效并替换旧按键。除常用动作外，还可以为 **打开收藏页**、**打开笔记页**、**显示/隐藏悬浮球**、**暂停/恢复剪贴板记录** 绑定快捷键。文件夹快捷键可在弹窗中右键文件夹标签设置；自定义变换快捷键在“变换与规则”中配置。

## 从源码构建

需要 macOS 14 及以上和 Command Line Tools（`xcode-select --install`），不需要 Xcode。

```bash
git clone https://github.com/Linwei-Chen/SmartPaste.git
cd SmartPaste
./scripts/build-app.sh          # release 构建 → dist/SmartPaste.app
open dist/SmartPaste.app
```

如果希望本地反复重建时保持系统权限稳定，可以使用本地代码签名证书：

```bash
SIGN_IDENTITY="你的本地证书名" ./scripts/build-app.sh
```

运行测试：

```bash
swift build
swift run ClipCatTests          # 86 项自动化测试
```

更多技术细节见 [架构说明](docs/architecture.md)、[测试指南](docs/testing.md) 和 [性能实测](docs/performance.md)。

## 项目结构

- `Sources/ClipCatCore` —— 纯逻辑与模型：内容分类、SQLite 存储、搜索、变换、Stack 引擎、Markdown、设置与本地化（不依赖 AppKit，可完整单测）。
- `Sources/ClipCatApp` —— AppKit 菜单栏应用：剪贴板监听、全局快捷键、弹窗、预览、Stack、笔记、Quick Bar、设置中心、OCR/翻译调度。
- `Sources/ClipCatOCRTool` —— 按需启动的截屏 + Vision OCR helper。
- `Sources/ClipCatTranslateTool` —— 按需启动的 Apple Translation helper（macOS 15+）。
- `Tests/ClipCatTests` —— 自带断言运行器的测试套件（无需 XCTest）。
- `scripts/` —— 可复现构建、图标生成、测试隔离与 E2E 输入辅助工具。
- `docs/` —— 功能详解、架构说明、测试指南与性能实测。

## 设计原则

1. **小本身就是特性。** 每一个 MB、每一次后台唤醒，都会消耗电量、启动速度与注意力。
2. **本地就是本地。** 没有账号、云同步、遥测或远程 API；你的剪贴板不会离开你的 Mac。
3. **键盘优先，鼠标顺手。** 所有核心操作都能不离开键盘完成，其他操作都有清晰的视觉反馈。
4. **确定胜过魔法。** 变换过程可见、可撤销、可预测。
5. **默认开放。** MIT 协议、可读的 Swift 代码、可复现构建、零第三方依赖。

## 参与贡献

欢迎任何形式的贡献！请阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。Bug 反馈、功能建议、翻译改进、文档完善和 Pull Request 都非常欢迎。

## 许可证

[MIT](LICENSE) © 2026 SmartPaste contributors。

---

<p align="center"><sub>用心的原生 macOS 小工具。如果 SmartPaste 让你的日常快了一点，欢迎点一个 Star ⭐</sub></p>
