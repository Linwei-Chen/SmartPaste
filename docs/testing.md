# 测试指南

## 自动化单元测试

项目使用自带断言运行器（不依赖 XCTest），在只有 Command Line Tools 的环境也能直接运行：

```bash
swift build
swift run ClipCatTests
```

当前共有 **86 项测试**，成功输出类似：

```text
Tests: 86 passed, 0 failed, 86 total
```

测试覆盖：

- **`CoreTests.swift`**：24 类内容分类、路径/命令/卡号/身份证边界、精确/模糊/正则/混合搜索与高亮、36 个内置变换、颜色解析、拆分规则、自定义变换引擎与条件、Stack 队列、Notes Markdown、敏感条目预览掩码、文本清洗与修复。
- **`StorageEngineTests.swift`**：SQLite CRUD、去重、保留策略（条数/置顶/天数/磁盘）、图片 blob 内容寻址与引用保护、Stack 独立图片副本、事务批量插入与回滚、损坏数据库隔离重建、大文本/大图往返、写入错误抛出、密码掩码、文件夹/Snippet/Note/Stack/自定义变换、Snippet 最新在前排序与旧库一次性迁移回滚、设置默认值、HotkeySpec、屏幕几何换算、语言检测、本地化、ProcessRunner 超时与清理。

## 构建应用

```bash
./scripts/build-app.sh          # release 构建 → dist/SmartPaste.app
open dist/SmartPaste.app
```

- 应用图标由 `scripts/make-icon.swift` 首次构建时生成到 `Resources/AppIcon.icns`（不入库）。
- 需要本地反复重建时保持 TCC 权限稳定，可使用本地签名证书：

  ```bash
  SIGN_IDENTITY="Your Local Cert" ./scripts/build-app.sh
  ```

- 构建脚本会逐项签名两个 helper，再对主 App 做深度签名。校验：

  ```bash
  codesign --verify --deep --strict dist/SmartPaste.app
  ```

## 权限

- 全局快捷键与合成粘贴需要 **辅助功能** 权限（系统设置 → 隐私与安全性 → 辅助功能）。
- 屏幕取字与截图翻译需要 **屏幕录制** 权限。
- 权限授予后热键自动生效；若使用 ad-hoc 签名且重新构建，可能需要在系统设置中关闭再打开授权开关。

## 测试隔离

`scripts/test-reset.sh` 只会清理测试数据目录与测试 defaults suite，拒绝真实数据目录、`..`、相对路径和符号链接绕过：

```bash
export CLIPCAT_DATA_DIR="/tmp/clipcat-e2e/data"
export CLIPCAT_DEFAULTS_SUITE="app.clipcat.e2e"
export CLIPCAT_TEST_MODE=1    # 仅测试用：防止弹窗/预览因失焦自动关闭
./scripts/test-reset.sh
```

- `CLIPCAT_DATA_DIR`：覆盖数据目录。
- `CLIPCAT_DEFAULTS_SUITE`：使用独立偏好 suite。
- `CLIPCAT_TEST_MODE=1`：自动化测试期间保持窗口打开；正常使用不要设置。

## E2E 辅助工具

`scripts/e2e/input.swift` 可合成键鼠、修饰键、Unicode 输入、PID 定向输入与窗口列表，说明见 `scripts/e2e/README.md`。

测试时注意：

1. 先退出其它剪贴板管理器，避免互相干扰。
2. 使用唯一标记文本核对 SQLite、剪贴板和窗口状态，不要只看“事件是否发送成功”。
3. 本机同时存在其它自动化操作时，可分别在干净窗口重试，并以数据库、`defaults`、窗口可见性与截图作为客观证据。
4. 测试结束删除临时数据目录与测试偏好；测试运行器也会自动清理 `Storage.temporary()` 和测试 defaults suite。

## CI

`.github/workflows/ci.yml` 在 macOS 15 runner 上执行：

1. `swift --version`
2. `swift build`
3. Release `-warnings-as-errors`（主程序 + 两个 helper）
4. `swift run ClipCatTests`
5. `./scripts/build-app.sh`
