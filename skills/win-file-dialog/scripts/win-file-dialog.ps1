<#
.SYNOPSIS
  Language-agnostic Windows native File Open / Save As / Folder Picker dialog automator.
  Zero external dependencies (pure PowerShell + built-in .NET Win32 user32.dll).

.DESCRIPTION
  Finds an active Windows Common Item Dialog (#32770 — Open, Save As, Select Folder)
  from Chrome, Edge, Firefox, Electron, or any desktop app, injects the full file/folder
  path directly into the filename Edit control via WM_SETTEXT (immune to Chinese/IME
  interference and mouse coordinates), clicks Confirm (IDOK = 1), and verifies closure.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File win-file-dialog.ps1 -Path "C:\path\to\app.exe"

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File win-file-dialog.ps1 -Mode save -Path "C:\out\report.pdf" -ProcessName chrome

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File win-file-dialog.ps1 -InspectOnly
#>

[CmdletBinding()]
param(
  [ValidateSet('open', 'save', 'folder')]
  [string]$Mode = 'open',

  [string]$Path = '',

  [string[]]$Paths = @(),

  [string]$ProcessName = '',

  [int]$TimeoutSec = 10,

  [switch]$InspectOnly,

  [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Validate inputs early unless inspecting
$targetPaths = @()
if ($Paths.Count -gt 0) {
  $targetPaths = $Paths
} elseif (-not [string]::IsNullOrWhiteSpace($Path)) {
  $targetPaths = @($Path)
}

if (-not $InspectOnly) {
  if ($targetPaths.Count -eq 0) {
    Write-Output (@{ ok = $false; error = 'Missing -Path or -Paths parameter.' } | ConvertTo-Json -Compress)
    exit 2
  }
  if ($Mode -eq 'open') {
    foreach ($p in $targetPaths) {
      if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
        Write-Output (@{ ok = $false; error = "Target file does not exist: $p" } | ConvertTo-Json -Compress)
        exit 3
      }
    }
  } elseif ($Mode -eq 'folder') {
    if (-not (Test-Path -LiteralPath $targetPaths[0] -PathType Container)) {
      Write-Output (@{ ok = $false; error = "Target folder does not exist: $($targetPaths[0])" } | ConvertTo-Json -Compress)
      exit 3
    }
  }
}

# Resolve canonical full paths
$resolvedPaths = @()
foreach ($p in $targetPaths) {
  if ($Mode -eq 'save') {
    $resolvedPaths += [System.IO.Path]::GetFullPath($p)
  } else {
    $resolvedPaths += (Resolve-Path -LiteralPath $p).Path
  }
}

# For multi-file selection in the same directory, verify shared parent folder
$sharedDir = ''
$multiNames = ''
if ($resolvedPaths.Count -gt 1) {
  $dirs = $resolvedPaths | ForEach-Object { [System.IO.Path]::GetDirectoryName($_) } | Select-Object -Unique
  if ($dirs.Count -ne 1) {
    Write-Output (@{ ok = $false; error = 'All files in -Paths must be located in the same parent directory.' } | ConvertTo-Json -Compress)
    exit 4
  }
  $sharedDir = $dirs[0]
  $multiNames = ($resolvedPaths | ForEach-Object { '"' + [System.IO.Path]::GetFileName($_) + '"' }) -join ' '
}

$csCode = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

public static class WinFileDialogHelper
{
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumChildWindows(IntPtr hWndParent, EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool IsWindow(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

    [DllImport("user32.dll")]
    public static extern int GetDlgCtrlID(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, string lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    public const uint WM_SETTEXT = 0x000C;
    public const uint WM_COMMAND = 0x0111;
    public const uint BM_CLICK = 0x00F5;
    public const uint WM_KEYDOWN = 0x0100;
    public const uint WM_KEYUP = 0x0101;
    public const int VK_RETURN = 0x0D;

    public class DialogMatch
    {
        public IntPtr DialogHwnd;
        public IntPtr EditHwnd;
        public int EditControlId;
        public IntPtr ConfirmHwnd;
        public string Title;
        public string ProcessName;
        public uint ProcessId;
        public string ConfirmText;
    }

    private static string GetClass(IntPtr hWnd)
    {
        var sb = new StringBuilder(256);
        GetClassName(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }

    private static string GetText(IntPtr hWnd)
    {
        var sb = new StringBuilder(512);
        GetWindowText(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }

    private static string GetProcName(uint pid)
    {
        try { return Process.GetProcessById((int)pid).ProcessName; }
        catch { return ""; }
    }

    public static List<DialogMatch> FindFileDialogs(string processFilter)
    {
        var results = new List<DialogMatch>();
        string normFilter = string.IsNullOrWhiteSpace(processFilter)
            ? ""
            : processFilter.Trim().Replace(".exe", "").ToLowerInvariant();

        EnumWindows((hWnd, lParam) =>
        {
            if (!IsWindowVisible(hWnd)) return true;
            if (GetClass(hWnd) != "#32770") return true;

            uint pid;
            GetWindowThreadProcessId(hWnd, out pid);
            string proc = GetProcName(pid);
            if (!string.IsNullOrEmpty(normFilter) && proc.ToLowerInvariant() != normFilter)
                return true;

            IntPtr edit1148 = IntPtr.Zero;
            IntPtr edit1001 = IntPtr.Zero;
            IntPtr edit1152 = IntPtr.Zero;
            IntPtr confirmBtn = IntPtr.Zero;

            EnumChildWindows(hWnd, (child, cp) =>
            {
                string cls = GetClass(child);
                int cid = GetDlgCtrlID(child);

                if (cls == "Edit")
                {
                    if (cid == 1148 && edit1148 == IntPtr.Zero) edit1148 = child;
                    else if (cid == 1001 && edit1001 == IntPtr.Zero) edit1001 = child;
                    else if (cid == 1152 && edit1152 == IntPtr.Zero) edit1152 = child;
                }
                else if (cls == "Button" && cid == 1 && confirmBtn == IntPtr.Zero)
                {
                    confirmBtn = child;
                }
                return true;
            }, IntPtr.Zero);

            IntPtr chosenEdit = IntPtr.Zero;
            int chosenId = 0;
            if (edit1148 != IntPtr.Zero) { chosenEdit = edit1148; chosenId = 1148; }
            else if (edit1001 != IntPtr.Zero) { chosenEdit = edit1001; chosenId = 1001; }
            else if (edit1152 != IntPtr.Zero) { chosenEdit = edit1152; chosenId = 1152; }

            // Strictly require BOTH a known file-dialog filename Edit control AND the IDOK (1) button
            if (chosenEdit != IntPtr.Zero && confirmBtn != IntPtr.Zero)
            {
                results.Add(new DialogMatch
                {
                    DialogHwnd = hWnd,
                    EditHwnd = chosenEdit,
                    EditControlId = chosenId,
                    ConfirmHwnd = confirmBtn,
                    Title = GetText(hWnd),
                    ProcessName = proc,
                    ProcessId = pid,
                    ConfirmText = GetText(confirmBtn)
                });
            }
            return true;
        }, IntPtr.Zero);

        return results;
    }

    public static void SetEditAndConfirm(IntPtr dialogHwnd, IntPtr editHwnd, IntPtr confirmHwnd, string value)
    {
        // Directly set Unicode text in Edit control — completely immune to IME or keyboard layout
        SendMessage(editHwnd, WM_SETTEXT, IntPtr.Zero, value);
        // Notify parent dialog & trigger IDOK confirm button
        PostMessage(confirmHwnd, BM_CLICK, IntPtr.Zero, IntPtr.Zero);
    }

    public static void ForceIdOk(IntPtr dialogHwnd, IntPtr editHwnd)
    {
        // Fallback for Save As dialogs where DirectUI listens for WM_COMMAND IDOK or Enter key
        PostMessage(dialogHwnd, WM_COMMAND, (IntPtr)1, IntPtr.Zero);
        PostMessage(editHwnd, WM_KEYDOWN, (IntPtr)VK_RETURN, IntPtr.Zero);
        PostMessage(editHwnd, WM_KEYUP, (IntPtr)VK_RETURN, IntPtr.Zero);
    }
}
'@

if (-not ('WinFileDialogHelper' -as [type])) {
  Add-Type -TypeDefinition $csCode -Language CSharp
}

# Poll until a matching Windows File Dialog appears
$deadline = (Get-Date).AddSeconds([Math]::Max(1, $TimeoutSec))
$matches = @()
do {
  $matches = [WinFileDialogHelper]::FindFileDialogs($ProcessName)
  if ($matches.Count -gt 0) { break }
  if ($InspectOnly) { break }
  Start-Sleep -Milliseconds 180
} while ((Get-Date) -lt $deadline)

if ($InspectOnly) {
  $list = @()
  foreach ($m in $matches) {
    $list += @{
      hwnd          = "0x$($m.DialogHwnd.ToString('X'))"
      title         = $m.Title
      processName   = $m.ProcessName
      processId     = $m.ProcessId
      editControlId = $m.EditControlId
      confirmText   = $m.ConfirmText
    }
  }
  Write-Output (@{ ok = $true; count = $list.Count; dialogs = $list } | ConvertTo-Json -Depth 4 -Compress)
  exit 0
}

if ($matches.Count -eq 0) {
  Write-Output (@{
    ok          = $false
    error       = "No active Windows file dialog (#32770) found within ${TimeoutSec}s."
    processName = $ProcessName
    hint        = 'If your shell runs in an isolated sandbox desktop (e.g. exebox), use a desktop UIA MCP tool (local-desktop) instead.'
  } | ConvertTo-Json -Compress)
  exit 1
}

$dlg = $matches[0]

if ($DryRun) {
  Write-Output (@{
    ok            = $true
    dryRun        = $true
    dialogTitle   = $dlg.Title
    processName   = $dlg.ProcessName
    editControlId = $dlg.EditControlId
    confirmText   = $dlg.ConfirmText
    paths         = $resolvedPaths
  } | ConvertTo-Json -Depth 4 -Compress)
  exit 0
}

# Inject path(s)
if ($resolvedPaths.Count -eq 1) {
  [WinFileDialogHelper]::SetEditAndConfirm($dlg.DialogHwnd, $dlg.EditHwnd, $dlg.ConfirmHwnd, $resolvedPaths[0])
} else {
  # Multi-file flow: step 1 navigate into shared parent directory, step 2 submit quoted filenames
  [WinFileDialogHelper]::SetEditAndConfirm($dlg.DialogHwnd, $dlg.EditHwnd, $dlg.ConfirmHwnd, $sharedDir)
  Start-Sleep -Milliseconds 450
  [WinFileDialogHelper]::SetEditAndConfirm($dlg.DialogHwnd, $dlg.EditHwnd, $dlg.ConfirmHwnd, $multiNames)
}

# Wait up to 2.5s for the dialog to close; issue IDOK fallback once at 700ms if still open
$closed = $false
$waitDeadline = (Get-Date).AddMilliseconds(2500)
$didFallback = $false
while ((Get-Date) -lt $waitDeadline) {
  Start-Sleep -Milliseconds 150
  if (-not [WinFileDialogHelper]::IsWindow($dlg.DialogHwnd) -or -not [WinFileDialogHelper]::IsWindowVisible($dlg.DialogHwnd)) {
    $closed = $true
    break
  }
  if (-not $didFallback -and ((Get-Date) -gt $waitDeadline.AddMilliseconds(-1800))) {
    $didFallback = $true
    [WinFileDialogHelper]::ForceIdOk($dlg.DialogHwnd, $dlg.EditHwnd)
  }
}

Write-Output (@{
  ok            = $closed
  mode          = $Mode
  dialogTitle   = $dlg.Title
  processName   = $dlg.ProcessName
  editControlId = $dlg.EditControlId
  paths         = $resolvedPaths
  closed        = $closed
  note          = if ($closed) { 'File dialog confirmed and closed.' } else { 'Dialog remained visible (possible overwrite prompt or validation error).' }
} | ConvertTo-Json -Depth 4 -Compress)

if (-not $closed) { exit 5 }
exit 0
