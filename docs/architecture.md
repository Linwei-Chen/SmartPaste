# SmartPaste 架构说明

## 1. 总览

SmartPaste 是一个 SwiftPM 工程，包含五个 target（`ClipCatApp` target 产出可执行产品 `SmartPaste`；核心模块与 target 名以 ClipCat 前缀保留以兼容已有安装）：

| Target | 类型 | 职责 |
| --- | --- | --- |
| `ClipCatCore` | 库 | 纯逻辑、可单测：数据模型、24 种分类、SQLite 存储、搜索、内置/自定义变换、Stack 队列、Notes Markdown、设置、本地化、几何与语言检测 |
| `ClipCatApp` | 可执行文件（产品名 `SmartPaste`） | AppKit 菜单栏应用：监听、热键、弹窗、预览、收藏/笔记、Stack、Quick Bar、设置中心、引导、系统集成；按需通过 `Process` 启动 helper |
| `ClipCatOCRTool` | 可执行文件 | OCR/截屏 helper：ScreenCaptureKit 截屏、Vision OCR；由主 App 在屏幕取字/图片 OCR 时临时启动 |
| `ClipCatTranslateTool` | 可执行文件 | 翻译 helper：SwiftUI + Apple Translation（macOS 15+）；由主 App 翻译时临时启动，结束后退出 |
| `ClipCatTests` | 可执行文件 | 自写断言测试运行器（Command Line Tools 环境无 XCTest），`swift run ClipCatTests` |

零第三方依赖。主 App 只链接 AppKit / CoreGraphics / Carbon.HIToolbox / SQLite3 / CryptoKit / NaturalLanguage / UserNotifications / ServiceManagement 等轻量系统框架；Vision、ScreenCaptureKit、SwiftUI、Translation 只在按需启动的 helper 进程中加载，保证空闲内存与启动速度。

## 2. 目录结构

```
Sources/ClipCatCore/
  ClipCatCore.swift        # 版本与 bundle id 常量
  Models.swift             # ContentKind(24) / FilterGroup / ClipItem / Folder / Snippet / Note /
                           # StackRecord / AfterAction / CustomTransform / TransformStep / TransformConditions
  ContentClassifier.swift  # ClipboardPayload → ContentKind 分类启发式
  Storage.swift            # SQLite 封装与 CRUD、事务批量插入、内容寻址图片 blob（引用计数式删除）
  SearchEngine.swift       # exact / fuzzy / regex / mixed 匹配与高亮范围
  Transforms.swift         # 36 个内置变换、默认 chips、颜色解析、拆分规则 SplitRule
  TransformEngine.swift    # 自定义变换执行、条件匹配、自动规则、chips 解析
  StackEngine.swift        # Stack 顺序队列（add/pop/重置/调整）
  NotesMarkdown.swift      # 标题提取、行数、checklist 切换、包裹标记
  SettingsStore.swift      # 全部设置键与默认值、HotkeySpec 解析与显示
  Localization.swift       # en / zh-Hans 切换（兼容 system / zh / zh-Hans 等值）
  ScreenGeometry.swift     # 选区/多屏坐标换算与窗口 clamp
  LanguageDetector.swift   # NaturalLanguage 语言检测与规范化
  ProcessRunner.swift      # helper 进程执行：并发读 stdout/stderr、stdin 写入、SIGPIPE 防护、
                           # 超时 SIGTERM→SIGKILL、有界等待、活动进程表与退出清理
Sources/ClipCatApp/
  main.swift / AppDelegate.swift          # 启动、权限、模块装配、编辑快捷键本地 monitor
  AppModel.swift                          # 单例：settings/storage/customTransforms/quick buttons
  ClipboardMonitor.swift                  # 0.5s 轮询 NSPasteboard，payload 解析、规则、入库、Stack 通知、
                                          # markSelfWrite/beginOwnCopy/finishOwnCopy 精确抑制自身写入
  HotkeyCenter.swift                      # CGEventTap 全局热键、长按 FSM、双击修饰键、Caps Lock 双击、
                                          # 快捷键录制期间放行
  PasteEngine.swift                       # 写剪贴板、合成按键/文本、After 动作、选中文本变换（完整剪贴板快照与恢复校验）
  ScreenOCR.swift                         # 选区 overlay/session + OCR helper 调用
  Translator.swift                        # 翻译 helper 调用、超时/一次性回调、可用性检查
  CaptureController.swift                 # ⇧⌘2 取字、⇧⌘1 截图翻译、复制并翻译
  PopupPanelController.swift              # 历史弹窗：标签/筛选/搜索/列表/快捷键/右键菜单/拖出/拆分/hold
  PopupRowView.swift                      # 列表行视图
  PreviewPanelController.swift            # 预览面板：信息、操作、chips 换行流式布局、查找替换、撤销/重做、
                                          # 图片 OCR/拖出、翻译
  DraggableImageView / ChipFlowView       # 预览拖出与 chips 流式布局（同文件）
  StackPanelController.swift              # Stack 面板（列表/网格、拖入拖出、After、保存/重开、TSV 拆分）
  NotesWindowController.swift             # 笔记窗口、NotesManager、Markdown 实时样式
  SettingsWindowController.swift          # 13 分栏设置中心
  SettingsControls.swift / SettingsContentPanes.swift # 设置控件与自定义变换/规则/片段编辑器
  QuickBarController.swift                # 顶部悬浮 Quick Bar
  Onboarding.swift / GuideWindowController.swift / Challenges.swift / WhatsNew.swift
  StatusBarController.swift / SystemIntegration.swift / Toast.swift
  DragTempFiles.swift                     # 图片拖出临时 PNG（唯一文件名、0700 目录、退出清理）
  Notifications.swift / SyntaxHighlighter.swift / ShortcutRecorder.swift / PopupControls.swift
  ShortcutConflict.swift                  # 全局热键/文件夹/变换/双击设置的共享冲突检查
Sources/ClipCatOCRTool/main.swift
Sources/ClipCatTranslateTool/main.swift
scripts/
  build-app.sh                            # release 构建 + 打包 .app（含 Contents/Helpers）+ 逐项/深度 codesign
  make-icon.swift                         # 代码绘制 1024 图标并生成 .icns
  test-reset.sh                           # 重置隔离测试数据/偏好（防真实数据目录与符号链接）
  e2e/input.swift                         # 合成键鼠/修饰键/双击/窗口列表/Unicode 输入/PID 定向输入
Tests/ClipCatTests/
  TestHarness.swift / main.swift / SmokeTests.swift / CoreTests.swift / StorageEngineTests.swift
```

## 3. 数据模型与存储

- 数据库：`~/Library/Application Support/ClipCat/store.sqlite`（WAL 模式；内部目录名以 ClipCat 保留以兼容已有安装与系统授权），图片 blob 存 `blobs/<sha256>.img`（PNG 内容）。
- 目录/blobs 创建为 0700，数据库与 blob 文件 0600，主程序 `umask(0o077)`（仅当前用户可访问）。
- 表：`items`（kind, text, original_text, rtf, html, image_path, file_urls, color_hex, source_*, created_at, last_copied_at, is_pinned, is_masked, ocr_text）、`folders`、`snippets`、`notes`、`stacks`（entries_json 快照）、`custom_transforms`（payload JSON）、`stats`。
- 去重：文本按 kind+text，图片按 image_path，文件按 file_urls；重复时更新 `last_copied_at` 等字段。
- 图片 blob：历史条目内容寻址共享；Stack 加入图片时复制独立 blob（`makeIndependentImageCopy`），保存/删除 Stack 时只清理无引用副本；删除条目/清空/保留策略/删除 Stack 前 `isImagePathReferenced` 同时检查 items 与 stacks.entries_json，无引用才删除。
- 批量插入：`insertItems` 在连接锁内使用单事务原子写入（失败自动 ROLLBACK；用于拆分到历史，上限 1000 条并随后执行 `applyRetention`）。
- 保留策略：`applyRetention(settings)` 按总条数上限、最大天数、磁盘上限 MB 清理并安全删除对应 blob。
- 损坏数据库：`Storage.open` 捕获 SQLite 损坏错误后将原文件隔离为 `store.sqlite.corrupt-<ts>` 并在原目录重建；只读目录由 AppModel 回退到唯一 UUID 私有临时目录，不使用固定共享路径。

## 4. 剪贴板监听流程

`ClipboardMonitor` 由 0.5s Timer 驱动（RunLoop `.common`），比较 `NSPasteboard.general.changeCount`：

1. 自身写入通过 `markSelfWrite()` 在写入后同步 `lastChangeCount`；自身合成 ⌘C（新建笔记/加入 Stack/复制翻译/变换选中文本）通过计数器 `ownCopyCount` 的 `beginOwnCopy()`/`finishOwnCopy(captured:)` 精确抑制：计数期间定时器只同步 changeCount，结束后 captured 为真时无条件同步，重叠操作与定时器竞态都不会写入历史或吞掉下一次复制。
2. 读取 `ClipboardPayload`：文件 URL、文本、RTF、HTML、图片 PNG、颜色、Chromium source-url、Concealed 标记；应用忽略规则（应用黑/白名单、pasteboard types 精确或前缀匹配、正则）。
3. 过滤存储类型开关（文本/图片/文件）。
4. 文本命中自动规则时替换 `payload.text`，保留 `originalText`，并同步替换系统剪贴板（更新 `lastChangeCount`）。
5. Stack 打开且不重复入历史时，通过 `onNewCopyForStack` 只加入 Stack。
6. `storage.recordCopy` 入库 → `applyRetention` → 通知 `.clipcatDidCopyItem` / `.clipcatDataChanged` → 通知 Stack。

## 5. 热键、编辑快捷键与手势

- `HotkeyCenter` 在 `.cgSessionEventTap` / `.headInsertEventTap` / `.defaultTap` 创建事件 tap，监听 keyDown/keyUp/flagsChanged（需要辅助功能授权）；合成事件带 `eventSourceUserData` 标记被跳过；tap 超时自动重新启用。
- 热键规格存储为 `"keyCode:carbonModifiers"`，默认：popup ⌥⌘V、纯文本粘贴 ⇧⌘V、收藏 ⌥⌘C、预览 ⌥⌘Space、Stack ⌥⌘S、加入 Stack ⌃⌘S、从 Stack 粘贴 ⌃⌘V、取字 ⇧⌘2、截图翻译 ⇧⌘1、新笔记 ⌥⌘X、删除 ⌘⌫、固定 ⌥⌘P。
- 长按模式与双击修饰键（0.5s 阈值，二次按下 0.35s 判定 / 非修饰键取消）状态机；未匹配组合交给自定义变换/文件夹快捷键。
- 主 App 不设置 `NSApp.mainMenu`（避免加载重菜单服务，降低空闲内存）：`AppDelegate` 安装本地 keyDown monitor 处理 ⌘A/C/V/X/Z/⇧⌘Z/⌘Q/⌘W，按 `charactersIgnoringModifiers` 适配不同键盘布局；录制快捷键期间放行事件；Preview/Stack/Popup 等自带 monitor 的窗口不抢占其按键；可编辑 `NSTextView` 的 undo/redo 直接调用 `undoManager`；只读但可选的文本视图（指南、更新内容、笔记译文）仍支持 ⌘A/⌘C。`ShortcutRecorderButton` 使用 weak 集合并保证 deinit、切换分栏、关闭设置与弹窗都停止录制、计数归零。

## 6. 弹窗（Popup）与预览（Preview）

- 两者均为懒创建的自定义 `NSPanel`（borderless + nonactivatingPanel，`canBecomeKey = true`），`NSVisualEffectView(.popover)` 背景，圆角容器裁剪与紧凑模式随设置。
- 弹窗结构：标签栏 → 筛选按钮行 → 搜索框 → 表格 → 底部提示。位置按鼠标所在屏幕计算并 clamp 进 `visibleFrame`，支持 cursor / screenCenter / windowCenter / lastPosition。
- 弹窗支持列表拖出（文本/RTF/HTML/文件/PNG；masked 项禁止拖出）、右键菜单（含按分隔符拆分到 Stack/历史；masked 项不允许拆分）、搜索 4 模式与高亮、悬停预览、长按/双击选择粘贴。
- Stack 面板：列表/网格共用 cursor 与各自选择状态（网格 `gridSelectedIndex`、键盘 ↑↓/Enter/Delete 与可见网格一致）；masked 项禁止拆分/拖出；图片拖出/粘贴统一转真 PNG；showPanel 记录当前前台 App 以便关闭恢复。
- 预览面板：标题/元数据、操作按钮（复制/粘贴/打开·终端·写邮件·访达/收藏/编辑/应用/翻译）、流式换行变换 chips（`ChipFlowView`，最多 3 行）、文本/图片/颜色展示、图片 OCR（⇧Enter 粘贴文字，按钮提取为笔记）、图片拖出、查找替换、撤销/重做栈、翻译按钮（失败提示与过期回调保护）。

## 7. 粘贴引擎与选中文本变换

- `writeToPasteboard(item:plain:)`：按类型写图片、文件 URL、颜色、文本（+非纯文本附带 RTF/HTML）；纯文本/规则原文用 `originalText`；写完后通知 monitor `markSelfWrite()`。
- `sendPasteKeystroke()`：合成 ⌘V（带合成事件标记）；`paste()` 统计 pastes/plainPastes；弹窗粘贴前等待目标 App 成为前台（最多 15×50ms）。
- `performAfterAction` 支持 Stack 全部 After 动作；`typeText` 用 unicode 键盘事件分块输入。
- `transformSelection`：先快照完整剪贴板（所有 item/type 的原始数据），记录 changeCount 与合成复制抑制；仅当 changeCount 变化才读取选中文本；非文本复制也会恢复快照；变换后记录写入后的 changeCount 再粘贴，延迟恢复前校验 changeCount 未变以免覆盖用户的新复制。

## 8. OCR / 翻译 helper 与权限

- 主 App 通过 `ProcessRunner` 启动 `Contents/Helpers/ClipCatOCRTool` 或 `ClipCatTranslateTool`：并发读取 stdout/stderr、后台写 stdin、忽略 SIGPIPE、超时先 SIGTERM 后 SIGKILL、有界 group wait，活动进程登记并在 `applicationWillTerminate` 调用 `terminateAll()`；helper 自身也带独立 watchdog（OCR 35s、翻译 status 8s / translate 30s），结果与错误回调回主线程。
- `ClipCatOCRTool capture`：参数包含选区/屏幕 frame/scale/displayID/语言列表；ScreenCaptureKit 截屏裁剪后 Vision OCR 输出 UTF-8 文本；`ocr <file>` 用于预览图片 OCR。
- `ClipCatTranslateTool`：macOS 15+ 使用 SwiftUI `.translationTask` 隐藏宿主调用 Translation；`status` 返回 installed/supported/unsupported；`translate` 从 stdin 读文本输出译文；失败/超时/helper 启动失败在 App 侧映射为明确错误（不再误报“不支持该语言组合”）。
- 权限：全局热键与合成粘贴需要辅助功能；屏幕取字/截图翻译需要屏幕录制（helper 继承主 App TCC 授权，签名需一致）。
- 签名：`scripts/build-app.sh` 先逐个签名两个 helper，再 `--deep` 签主 App；`codesign --verify --deep --strict` 验证通过。

## 9. 系统集成、本地化与主题

- `LaunchAtLogin`（SMAppService.mainApp）、`SystemNotifier`（UserNotifications）、`WindowPrivacy`（`sharingType = .none/.readOnly` 应用到所有自建窗口含 Toast/QuickBar/Stack/Notes/设置/预览/弹窗）、`Toast`。
- 语言：`Localization.configure` 接受 `system` / `zh` / `zh-Hans` / `en` 等值，界面字符串统一 `L("English", "中文")`；设置修改后新生成的文案立即使用新语言，已打开窗口的旧文案在重启后统一刷新（设置页会提示重启）。
- 主题/字号/紧凑：设置变化通过 `.clipcatSettingsChanged` 触发弹窗/预览/Stack/笔记/设置/QuickBar 重排或重建、快捷键重载与窗口隐私重新应用。
- 自定义变换与规则：编辑器支持正则/内置步骤、忽略大小写、条件（类型/App/站点/内容模式）、快捷键（按键或双击修饰符）及冲突检查；全局热键/文件夹/自定义变换/双击修饰符统一走 `ShortcutConflict.owner` 并弹窗恢复原值。

## 10. 测试与构建

- `swift build`（全部 target）、`swift run ClipCatTests`（84 项核心测试）、Release `-warnings-as-errors`（主程序与两个 helper）、`./scripts/build-app.sh`、`codesign --verify --deep --strict`。
- CI：macOS 15 runner，安装/使用系统 Swift；构建、Release warnings-as-errors、单测、打包 `.app`。
- E2E：`scripts/test-reset.sh` 隔离 `/tmp/clipcat-e2e/data` 与 `app.clipcat.e2e` 偏好；`scripts/e2e/input.swift` 支持键鼠/修饰键/双击/Unicode 输入/PID 定向输入/窗口列表。
