<#
.SYNOPSIS
  One-click installer for the win-file-dialog Agent Skill across Antigravity,
  Claude Code, Codex, Cursor, and Gemini CLI on Windows.
#>
[CmdletBinding()]
param(
  [ValidateSet('antigravity', 'claude', 'codex', 'cursor', 'gemini', 'all')]
  [string]$Target = 'antigravity'
)

$ErrorActionPreference = 'Stop'
$srcSkill = Join-Path $PSScriptRoot 'skills\win-file-dialog'
if (-not (Test-Path (Join-Path $srcSkill 'SKILL.md'))) {
  throw "Skill source not found at: $srcSkill"
}

$targetMap = @{
  antigravity = Join-Path $env:USERPROFILE '.gemini\config\skills\win-file-dialog'
  gemini      = Join-Path $env:USERPROFILE '.gemini\skills\win-file-dialog'
  claude      = Join-Path $env:USERPROFILE '.claude\skills\win-file-dialog'
  codex       = Join-Path $env:USERPROFILE '.codex\skills\win-file-dialog'
  cursor      = Join-Path $env:USERPROFILE '.cursor\skills\win-file-dialog'
}

$keys = if ($Target -eq 'all') { $targetMap.Keys } else { @($Target) }

foreach ($k in $keys) {
  $dst = $targetMap[$k]
  New-Item -ItemType Directory -Path (Split-Path $dst -Parent) -Force | Out-Null
  if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
  Copy-Item -Path $srcSkill -Destination $dst -Recurse -Force
  Write-Host "[OK] Installed win-file-dialog skill for [$k] -> $dst" -ForegroundColor Green
}
