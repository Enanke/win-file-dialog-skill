# Troubleshooting & Architecture Notes

## 1. Why `win-file-dialog.ps1` Returns `count: 0` Inside Sandboxed Agents

Some AI coding environments run shell commands inside an isolated Windows virtual desktop (e.g. `exebox-*`) separate from the user's interactive `Default` desktop. Win32 `EnumWindows` only enumerates windows within the caller's own desktop session.

**How to verify:**
If a file dialog is visibly open on screen, yet `win-file-dialog.ps1 -InspectOnly` returns `{"ok":true,"count":0}`, your shell is in an isolated desktop. Switch to **Tier 2 (Desktop UIA MCP)** or **Tier 1 (CDP/Playwright `setFileInputFiles`)**.

## 2. Standard Windows File Dialog Control IDs (Language-Agnostic)

| Dialog Type | Win32 Class | Filename Edit Control ID | Confirm Button ID |
| :--- | :--- | :--- | :--- |
| File Open (`IFileOpenDialog` / `GetOpenFileName`) | `#32770` | `1148` (`0x047C`) | `1` (`IDOK`) |
| Save As (`IFileSaveDialog` / Vista+ DirectUI) | `#32770` | `1001` (inside `FloatNotifySink` → `ComboBox`) | `1` (`IDOK`) |
| Select Folder (`FOS_PICKFOLDERS`) | `#32770` | `1152` (`0x0480`) | `1` (`IDOK`) |

Matching by `#32770` + Edit Control ID + `IDOK (1)` works identically on Chinese (`打开` / `另存为`), English (`Open` / `Save As`), Japanese (`開く`), and other Windows locales without fragile title matching, while guaranteeing the script will never accidentally click unrelated alert dialogs.

## 3. Why `WM_SETTEXT` / UIA `ValuePattern` Beats Typing & Mouse Clicking

- **Zero IME corruption**: Chinese/Japanese/Korean IMEs frequently intercept ASCII keystrokes (`C:\...` becomes full-width or Pinyin candidates). `WM_SETTEXT` and UIA `ValuePattern` write Unicode text directly into the control buffer.
- **Zero clipboard clobbering**: Does not overwrite what the user currently has in their clipboard.
- **Zero DPI / monitor coordinate fragility**: Works identically across mixed-DPI multi-monitor setups (e.g. 100% + 150% scaling).

## 4. Uploading Entire Nested Directories in a Web Browser

Windows native File Open dialogs cannot select mixed files and nested subdirectories in one shot unless the `<input>` has `webkitdirectory`. When uploading a small source tree to web apps that support `<file-attachment directory="true">` (such as GitHub Web Upload), prefer `git` / `gh` CLI when available, or construct a `DataTransfer` with `webkitGetAsEntry()` virtual directory entries.
