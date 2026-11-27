# Windows 文件选择框自动上传 / 保存 AI Skill

> **`win-file-dialog`** — 彻底解决 AI Agent（Antigravity / Claude Code / Codex / Cursor / Gemini CLI / Computer Use）在浏览器或桌面软件中点击“上传文件 / 另存为”弹出 Windows 文件资源管理器后**卡死、点错位置、被中文输入法打乱路径**的痛点。

*A universal, zero-dependency Agent Skill (`SKILL.md`) + Win32/UIA PowerShell helper that automates Windows native File Open, Multi-File Upload, Save As, and Folder Picker dialogs (`#32770`) across all Windows UI languages.*

---

## 为什么需要这个 Skill？

当 AI 操控 Chrome / Edge / Electron 等软件上传文件时，一旦弹出 Windows 原生「打开 / 另存为」模态弹窗：
- 网页 DOM 和浏览器脚本完全摸不到系统弹窗；
- 纯视觉鼠标点击（Computer Use）极易丢焦点、找不到文件或被中文输入法把 `C:\...` 打成拼音；
- 不同语言系统的弹窗标题不同（`打开` / `Open` / `開く`），硬编码标题极易失效。

**`win-file-dialog`** 内置了 **三层智能策略**，让 AI 按环境自动选择最稳的通道：

| 层级 | 适用场景 | 核心机制 |
| :--- | :--- | :--- |
| **Tier 1：协议层零弹窗注入** | Playwright / Chrome DevTools MCP（文件在工作区内） | 直接 `DOM.setFileInputFiles`，根本不弹资源管理器 |
| **Tier 2：桌面 UIA MCP 原子填单** | Shell 处于隔离沙箱桌面（如 Antigravity `local-desktop`） | 通过无障碍树 `ValuePattern` 直接写入完整路径，零输入法干扰 |
| **Tier 3：零依赖 PowerShell Win32 脚本** | 本地 Windows 终端（Claude Code / Codex / Cursor / Gemini CLI） | 纯原生 `user32.dll`，按 `#32770` + 固定控件 ID（`1148` / `1001` / `1152` + `IDOK=1`）跨语言精准 `WM_SETTEXT` + `BM_CLICK`，**无需安装 Python / AutoHotkey / Node** |

---

## 核心特点 / Features

- **零外部依赖**：纯 PowerShell + Windows 内置 .NET Win32 API，Windows 10 / 11 开箱即用。
- **全语言通用**：不依赖中英文窗口标题，精准识别 `#32770` + `1148`（打开）/ `1001`（另存为）/ `1152`（选文件夹）+ `IDOK=1`。
- **免疫中文输入法 & 不占剪贴板**：直接以 Unicode `WM_SETTEXT` / UIA `ValuePattern` 写入路径，绝不乱码、不污染用户剪贴板。
- **支持单文件 / 同目录多文件 / 另存为 / 选文件夹**：并自动校验文件存在性与弹窗关闭状态，输出标准 JSON 供 AI 判定结果。
- **安全防误触**：同时校验 `#32770` 窗口类、文件名输入框控件 ID 与确认按钮 ID，绝不误点无关系统警告框；支持 `-InspectOnly` 和 `-DryRun`。

---

## 快速安装 / Installation

### 一键安装到 AI Agent 全局技能目录

```powershell
git clone https://github.com/Enanke/win-file-dialog-skill.git
cd win-file-dialog-skill

# 安装到 Antigravity（默认）
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Target antigravity

# 或安装到 Claude Code / Codex / Cursor / Gemini CLI / 全部
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Target claude
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Target codex
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Target all
```

### 命令行单独测试脚本

```powershell
# 探测当前是否有打开的 Windows 文件对话框（只读）
powershell -NoProfile -ExecutionPolicy Bypass -File .\skills\win-file-dialog\scripts\win-file-dialog.ps1 -InspectOnly

# 自动填充单文件并确认上传
powershell -NoProfile -ExecutionPolicy Bypass -File .\skills\win-file-dialog\scripts\win-file-dialog.ps1 -Path "C:\path\to\file.exe" -ProcessName chrome

# 自动处理「另存为」弹窗
powershell -NoProfile -ExecutionPolicy Bypass -File .\skills\win-file-dialog\scripts\win-file-dialog.ps1 -Mode save -Path "C:\exports\output.pdf"
```

---

## 目录结构

```text
win-file-dialog-skill/
├── README.md
├── LICENSE
├── install.ps1
└── skills/
    └── win-file-dialog/
        ├── SKILL.md                       # AI Agent 技能规范与三层策略手册
        ├── scripts/
        │   └── win-file-dialog.ps1        # 零依赖 Windows 原生文件框自动化脚本
        └── references/
            └── troubleshooting.md         # 沙箱桌面、控件 ID 与多文件上传技术参考
```

## 开源协议 / License

本项目基于 [MIT License](./LICENSE) 开源。
