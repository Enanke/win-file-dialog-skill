---
name: win-file-dialog
description: >-
  Automate Windows native File Open, Multi-File Upload, Save As, and Folder Picker
  dialogs (#32770 / IFileOpenDialog / IFileSaveDialog) when browsers or desktop apps
  pop up Windows File Explorer. Use whenever an AI agent needs to upload files in
  Chrome/Edge/Firefox/Electron or save files through a native Windows modal dialog
  without brittle mouse clicking or Chinese IME path corruption.
---

# Windows File Dialog Automator (`win-file-dialog`)

Reliably handle Windows native File Open / Save As / Folder Picker dialogs without mouse hunting or IME breakage. Follow the 3-tier priority order below — always prefer the highest tier available in your environment.

---

## Tier 1 — Bypass the OS Dialog Completely (Fastest, Zero Popup)

Before clicking a web page's upload button, check if your browser tool supports protocol-level file injection (`DOM.setFileInputFiles`):

- **Chrome DevTools MCP**: call `upload_file(pageId, uid, filePaths)` directly on the `<input type="file">` or file-chooser trigger when the file is inside an allowed workspace root.
- **Playwright MCP / Playwright**: call `setInputFiles` / `fileChooser.setFiles`.
- **Sandboxed browser subagent**: stage the file into the designated `uploads/` staging folder and pass its basename.

Only move to Tier 2 or Tier 3 if Tier 1 is blocked (e.g., workspace root restriction, non-standard desktop app, or a native `#32770` dialog is already open).

---

## Tier 2 — Desktop UI Automation MCP (Required When Shell Runs in a Sandbox Desktop)

If your terminal runs in an isolated virtual desktop (e.g. `exebox-*`), a shell script cannot see windows on the user's `Default` desktop. Use your Desktop UIA MCP (`local-desktop` / `agent-desktop`) instead:

1. **Locate the modal dialog** via `desktop_list_windows` (look for `title: "打开"` / `"Open"` / `"另存为"` / `"Save As"` / `"选择文件夹"` owned by `chrome.exe`, `msedge.exe`, `electron.exe`, etc.).
2. **Capture interactive refs** via `desktop_snapshot(window_id=<id>, interactive_only=true, compact=true)`.
3. **Set the full path atomically via UIA `ValuePattern`** (NEVER use character-by-character typing, which breaks under Chinese/CJK IME!):
   - Find the `文件名(N):` / `File name:` Edit box (typically `AutomationId=1148` on Open dialogs, `1001` on Save As dialogs, `1152` on Folder pickers).
   - Call `desktop_set_value(ref_id=<edit_ref>, value="C:\\full\\path\\to\\file.ext")`.
4. **Confirm** by calling `desktop_click(ref_id=<open_or_save_button_ref>)` (`打开(O)` / `Open` / `保存(S)` / `Save`, `AutomationId=1`).
5. **Verify** the dialog closed via `desktop_list_windows` or by checking the web page's upload progress indicator.

---

## Tier 3 — Zero-Dependency PowerShell Win32 Script (Local Windows Shells: Claude Code, Codex, Cursor, Gemini CLI)

When running on the same interactive Windows desktop as the browser/app, run [win-file-dialog.ps1](./scripts/win-file-dialog.ps1). It requires **zero Python, zero AutoHotkey, zero npm/pip installs**, matches dialogs by Win32 class `#32770` + standard control IDs (`1148` / `1001` / `1152` + `IDOK=1`), works on **any Windows UI language**, and is immune to IME.

### Commands

```powershell
# 1. Inspect currently open Windows file dialogs (read-only)
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\scripts\win-file-dialog.ps1" -InspectOnly

# 2. Upload a single file (Open dialog)
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\scripts\win-file-dialog.ps1" `
  -Path "C:\path\to\release.exe" -ProcessName chrome -TimeoutSec 10

# 3. Upload multiple files from the same folder
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\scripts\win-file-dialog.ps1" `
  -Paths @("C:\pics\a.png", "C:\pics\b.png") -ProcessName chrome

# 4. Handle a Save As dialog
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\scripts\win-file-dialog.ps1" `
  -Mode save -Path "C:\exports\report.pdf"

# 5. Handle a Select Folder dialog
powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\scripts\win-file-dialog.ps1" `
  -Mode folder -Path "C:\Projects\my-app"
```

### Verification & Safety Rules

- The script outputs a single JSON line (`{"ok":true,"closed":true,...}`). Treat `ok: true` and `closed: true` as confirmation.
- If `closed: false`, check whether a Windows overwrite confirmation prompt ("文件已存在，是否替换？") or filename validation error appeared before retrying.
- Never use `-Path` pointing to non-existent files in `open` mode (the script validates existence first and exits with code `3`).
- For edge cases (sandbox desktop detection, Electron/UWP dialogs, nested folder uploads), read [references/troubleshooting.md](./references/troubleshooting.md).
