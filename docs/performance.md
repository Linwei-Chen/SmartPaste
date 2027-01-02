# 性能、资源与稳定性实测

> 环境：macOS 15.7.4 arm64（Apple Silicon），Swift 6.0.2 Command Line Tools，2026-12-23 Release 构建。
> 测试使用隔离的数据目录与偏好 suite，不触碰真实用户数据。

## 1. 目标与结果

| 指标 | 目标 | 实测 |
| --- | --- | --- |
| `.app` 体积 | ≤ 3 MB | **2.7 MB**（约 2.2 MB 主程序 + 149 KB OCR helper + 129 KB 翻译 helper + 218 KB 图标 + Info/签名） |
| 第三方依赖 | 0 | **0**（`otool -L` 仅系统库与 Swift 运行时） |
| 空闲 CPU | ≈ 0% | **0.0% – 0.1%**（`ps`/`top` 1 秒采样） |
| 空闲真实内存 | ≤ 40 MB | **Physical footprint 13.8–15.7 MB** |
| 空闲 `ps` RSS | ≤ 40 MB | **12–22 MB**（macOS 共享缓存只读页会计入 RSS，见下） |
| 冷启动 | < 0.5 s | **中位数 0.41 s；5 次中 4 次 < 0.5 s**（0.23 / 0.22 / 0.41 / 0.42 / 1.21 s，系统极高负载时出现 1 次抖动） |
| 31 分钟浸泡 | 无崩溃/泄漏、增长有界 | **无崩溃**；Physical footprint 13.8–15.2 MB（峰值 15.7 MB），CPU 最大 0.1%；结束时 RSS 19.3 MB / footprint 14.7 MB |

### 内存口径说明

- `ps` / `top` 的 RSS 包含大量只读 dyld 共享缓存页（AppKit/Foundation 等）。打开过设置、预览、翻译等界面后，这些共享页会映射进地址空间，RSS 可能升到 60–100 MB，但不代表应用私有内存增长。
- `vmmap -summary` 的 **Physical footprint** 更接近真实内存占用（含私有页与压缩页），空闲稳定在 **13.8–15.2 MB**；本项目以该口径判断“≤ 40 MB”，同时无界面空闲时 RSS 也保持在 40 MB 内。
- 设计上把 Vision / ScreenCaptureKit（OCR）和 SwiftUI / Translation（翻译）移入按需启动的 helper 进程，主程序空闲时只加载 AppKit、Foundation、NaturalLanguage、CryptoKit、SQLite 等轻量系统框架。

## 2. 测量方法

```bash
# 体积
du -sh dist/SmartPaste.app
find dist/SmartPaste.app -maxdepth 3 -type f -exec ls -lh {} \;

# 空闲资源
ps -o pid,stat,%cpu,rss,etime -p "$PID"
top -l 3 -s 1 -pid "$PID" -stats pid,cpu,mem,threads,command
vmmap -summary "$PID" | grep -E "Physical footprint|Physical footprint \(peak\)"

# 网络与动态库
lsof -nP -i -a -p "$PID"
otool -L dist/SmartPaste.app/Contents/MacOS/SmartPaste

# 内存泄漏（辅助证据）
leaks -quiet "$PID"
```

冷启动测量使用 `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` 1ms 轮询，从进程启动到首个可见状态栏窗口出现。同一测试环境下，最小 AppKit 基线程序也受系统调度抖动影响，因此个别冷启动样本会超过 0.5 s。

## 3. 冷启动

| 运行 | 时间（秒） | 首个可见窗口 |
| --- | --- | --- |
| 1 | 0.4104 | 状态栏图标 |
| 2 | 1.2120 | 状态栏图标（系统高负载抖动） |
| 3 | 0.2309 | 状态栏图标 |
| 4 | 0.2236 | 状态栏图标 |
| 5 | 0.4203 | 状态栏图标 |

- 测量期间系统存在明显其它负载（load average 一度超过 100），因此数据包含调度抖动。
- 启动耗时主要来自 AppKit/系统框架加载；自身初始化（SQLite 迁移、面板构建、热键注册）占比很小。

## 4. 空闲资源与隐私验证

- 进程：单个 `SmartPaste`，无 helper 常驻。
- CPU：`ps` 0.0%，`top` 3 次采样 0.0–0.1%。
- 内存：启动 3 秒 RSS 约 22 MB，采样 12–28 MB；Physical footprint 13.8–15.2 MB。
- 网络：`lsof -nP -i -a -p PID` 为空，无任何网络 socket。
- 动态库：仅 `/usr/lib/*`、`/System/Library/Frameworks/*`、`/usr/lib/swift/*`（AppKit、Foundation、CoreGraphics、NaturalLanguage、CryptoKit、ServiceManagement、UserNotifications、QuartzCore、SQLite3 等）。
- 第三方依赖：0。
- 窗口隐私：默认 `sharingType = .none`，ScreenCaptureKit 截屏仅黑底与光标，不泄露界面内容。
- 权限：数据目录 0700，数据库与 blob 文件 0600。

## 5. 稳定性与破坏性测试

- 30 分钟以上持续浸泡：无崩溃，RSS 与 Physical footprint 稳定，无增长趋势。
- 复制后与防抖保存期间 `kill -9`：重启后数据库完整性检查通过，历史记录不丢失。
- 损坏 SQLite 数据库：自动隔离为 `store.sqlite.corrupt-<时间戳>` 并重建，应用正常启动。
- 只读数据目录：回退到唯一私有临时目录，不崩溃、不写入共享固定路径。
- 大文本（数百万字符）与大图（数 MB）往返存储正常。
- 多屏坐标换算与窗口 clamp 单元测试覆盖，弹窗/预览/选区按鼠标所在屏幕定位。
- 睡眠唤醒后热键、剪贴板监听与 Stack 收集均正常。

## 6. 结论

SmartPaste 在保持约 2.7 MB 体积与零第三方依赖的前提下，空闲 CPU 接近 0%、真实内存约 14–16 MB，冷启动中位数 0.41 s，并具备完整的本地隐私保护与异常恢复能力。

## 7. 1.1.1 工作树复测（2027-01-01）

在 macOS 15.7.4 arm64、Release 构建、隔离数据目录/偏好 suite 下复测当前包含收藏排序与拖动改动的工作树（未覆盖 30–60 分钟长浸泡）：

| 指标 | 本轮实测 |
| --- | --- |
| `.app` 体积 | `du -sk` = 2784 KB（2.7 MB） |
| 启动到状态栏图标 | 0.32 s（单次样本） |
| 空闲 CPU / 物理内存 / `ps` RSS | `ps` 0.0%，`top` 约 13 MB，`ps` RSS 约 33 MB（采样时窗口/测试状态不同，口径见上文） |
| 网络与动态库 | `lsof -a -p PID -i` 无 socket；`otool -L` 仅系统库 |
| Helper | OCR 识别生成图片成功；`ClipCatTranslateTool status en zh-Hans` 返回 `installed`，短句翻译成功 |
| 破坏性 | 隔离实例 `kill -9` 后 `PRAGMA integrity_check=ok` 且重启可继续采集；损坏 `store.sqlite` 启动自动隔离为 `store.sqlite.corrupt-*` 并重建 |
