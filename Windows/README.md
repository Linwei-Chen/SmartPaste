# SmartPaste for Windows

A portable clipboard manager for Windows 10 (22H2) and Windows 11 with .NET Framework 4.8. The app uses WPF and Windows APIs. It needs no administrator privileges, account, package manager or network connection.

## Run

Extract the ZIP to a folder you keep, then double-click **SmartPaste.exe**. The history window opens and a clipboard icon appears in the notification area, possibly under **Show hidden icons**. The app starts recording new copies. It does not import earlier Windows clipboard history.

Copy something, put the cursor where you want to paste and press **Ctrl+Alt+V**. Type to search, move with **↑ / ↓** and press **Enter**. Press **Space** with an empty search or **Ctrl+Space** to preview. **Shift+Enter** pastes plain text, file paths, or recognized text from an image. **Esc** clears the search or hides the window.

Right-click the tray icon to pause, ignore one copy, open settings or quit. Sign-in startup is off by default. Turn it off before moving or removing the EXE.

## Shortcuts

| Action | Default |
| --- | --- |
| Show history | Ctrl+Alt+V |
| Paste current clipboard as plain text | Ctrl+Alt+Shift+V |
| Open Stack | Ctrl+Alt+S |
| Paste next Stack item | Ctrl+Alt+Shift+S |
| New Markdown note | Ctrl+Alt+N |
| Select a screen region for OCR | Ctrl+Alt+2 |

Under **Settings → General** you can reopen your last tab and folder. Change global shortcuts in **Settings → Shortcuts**, including optional bindings for Favorites, Notes, the Quick Bar and pausing capture. Enter a combination such as `Ctrl+Shift+F8` or leave a field blank to disable it. If another app already uses a shortcut, open SmartPaste from the tray. Automatic paste sends Ctrl+V to the original foreground window. In elevated apps or programs with a different paste shortcut, use **Copy** and paste manually.

In the popup, **Ctrl+1…9** pastes by position, **Ctrl+D** toggles a favorite, **Ctrl+N** opens a new Markdown note from any tab, **Ctrl+S** adds to Stack, **Ctrl+Del** deletes, **Ctrl+P** keeps the popup open and **Ctrl+,** opens settings. Right-click a row for more actions.

## Workflows

- **History** stores text with HTML or RTF where available, images, and file references. Moving the original files can break their references. Search supports mixed, exact, fuzzy and regex modes. Pin items to protect them from retention.
- **Preview** offers all 36 built-in transforms, find/replace, undo/redo, export, image OCR and splitting to history or Stack. Set up regex replacements and chains of built-in transforms under **Settings → Rules**. An automatic rule changes your clipboard when you copy. Shift+Enter on that entry still pastes the original.
- **Favorites** holds independent copies and reusable snippets. Create a folder, then right-click an item to save it there. **Notes** autosaves Markdown source. Use Checklist to toggle a task and Export to save a file.
- **Stack** pastes in order. Enable **Collect copies** to append new copies until unchecked or quit. Choose an optional follow-up key, or use **Manage** to save or load a stack. The active queue and cursor survive restarts.
- **OCR** uses installed Windows OCR languages. Choose a language in **Settings → General**. Drag to select a region and press Esc to cancel. Screen capture is local. This port does not include Apple's translation service, live Markdown styling, drag-and-drop, or the Mac onboarding challenges.

## Privacy and storage

The app has no networking or telemetry. SmartPaste uses Windows data protection (DPAPI) for the local index and deduplicated binary files in `%LOCALAPPDATA%\SmartPaste`. Other software running as the same Windows user may access this data. Pasted items remain on the system clipboard. Windows clipboard history and other clipboard managers are separate from SmartPaste.

SmartPaste skips recognized password managers and copies marked excluded or disallowed for Windows clipboard history. Recognized card numbers and explicitly labeled password fields are permanently masked. In **Settings → Privacy** you can also list apps whose copies should always be masked. Use process names such as `Example.exe`, separated by commas. Exclusions take precedence. Right-click a history row and select **Mask permanently** to protect it and matching saved entries. Hidden values are excluded from search, previews, transforms, favorites and Stack collection. You can still paste a protected item directly from history. SmartPaste marks that paste as excluded from Windows clipboard history. The target program receives the actual value. You can opt out of recording recognized cards altogether.

Detection cannot identify every secret, especially in browser tabs. Pause capture or use app and text exclusions in **Settings → Privacy**. Windows are excluded from screen capture where supported by default. This is not a guarantee against all capture methods.

The default history limits are 200 entries and 256 MB of estimated payloads. Pinned entries, favorites, notes and saved or active stacks can exceed these limits. Clear unpinned history in **Settings → Clipboard**. To erase all SmartPaste data, quit the app and delete its local data folder.

The encrypted backup mirrors the latest saved index, including deletions. If the main index is unreadable, SmartPaste isolates it and restores the backup. If both are unreadable, the damaged files and encrypted blobs are moved into a `Recovery-…` subfolder. A new library starts paused so you can review your privacy settings first.

Windows only exposes the current clipboard. SmartPaste snapshots each accessible update immediately, releases the clipboard before encoding or saving, and processes snapshots in order. To limit memory use, a full queue (2,048 pending copies or 256 MB) skips new entries with a notification. A copy replaced before Windows delivers its notification cannot be recovered by a listener.

## Build and test

From a checkout of this branch, run the following in the repository root. The execution policy option applies only to this invocation.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\Windows\build.ps1 -Test
```

The script uses the system .NET Framework compiler and Windows metadata. It creates `dist\SmartPaste-Windows\SmartPaste.exe` and `dist\SmartPaste-Windows.zip`. The default tests use a unique temporary library and leave the clipboard untouched. The executable is unsigned.

- Add `-OcrTest` to recognize a generated image with an installed English Windows OCR language pack. A missing pack is reported as a skip.
- **Use `-NativeTest` only on a disposable desktop.** It replaces the Windows clipboard with test data and checks native formats, privacy markers, stale writes and a burst of clipboard notifications. The Windows workflow runs both options on a fresh GitHub-hosted runner, including lock contention, automatic rules and live WPF dialogs. It cancels the OCR region selector without capturing the desktop. CI requires an English OCR pack.

## 简体中文快速上手

解压后双击 **SmartPaste.exe**，无需安装或管理员权限。复制内容后，在目标窗口按 **Ctrl+Alt+V**，输入关键词搜索，上下键选择，回车粘贴，**Shift+回车** 粘贴纯文本。按 **Ctrl+空格** 预览和变换，**Ctrl+D** 收藏，**Ctrl+S** 加入堆栈。**Ctrl+Alt+Shift+S** 按顺序粘贴，**Ctrl+Alt+2** 框选屏幕文字。

右键托盘图标可以暂停记录、忽略下一次复制、打开设置或退出。在设置中可更改语言、快捷键、保存期限、隐私过滤和 OCR 语言。记录保存在当前用户的 `%LOCALAPPDATA%\SmartPaste`，由 Windows 帐户加密。银行卡号和带密码标签的文本会自动掩码。可在隐私设置中指定始终掩码的应用，或右键选择“永久掩码”。掩码条目仍可直接粘贴。复制其他敏感信息前建议暂停记录。主索引损坏时将自动从加密备份恢复，若两者均损坏则隔离原文件并暂停记录。
