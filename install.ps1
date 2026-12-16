<#
.SYNOPSIS
    One-click installer for windows-disk-cleanup-skill (v1.1.0).
.DESCRIPTION
    Safely installs ONLY `SKILL.md` and `scripts/scan-disk.ps1` into the standard global
    skill directories for Antigravity, Claude Code, and/or Codex without modifying or
    overwriting any unrelated configuration files.

    When `-Platform` is omitted (default: Auto), the script automatically detects which
    supported AI Agent config directories exist on this machine and prompts for confirmation.
.PARAMETER Platform
    Target AI Agent platform: Auto (default), Antigravity, ClaudeCode, Codex, or All.
.PARAMETER CustomDir
    Optional custom target directory (overrides -Platform when specified).
.PARAMETER NonInteractive
    Skip interactive confirmation prompt when using -Platform Auto.
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform Antigravity
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform ClaudeCode
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform Codex
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform All
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform All -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $false)]
    [ValidateSet("Auto", "Antigravity", "ClaudeCode", "Codex", "All")]
    [string]$Platform = "Auto",

    [Parameter(Mandatory = $false)]
    [string]$CustomDir = "",

    [Parameter(Mandatory = $false)]
    [switch]$NonInteractive
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$repoRoot    = $PSScriptRoot
$srcSkillMd  = Join-Path $repoRoot "SKILL.md"
$srcScanPs1  = Join-Path $repoRoot "scripts\scan-disk.ps1"

if (-not (Test-Path -LiteralPath $srcSkillMd) -or -not (Test-Path -LiteralPath $srcScanPs1)) {
    Write-Error "Required source files (SKILL.md or scripts\scan-disk.ps1) were not found under: $repoRoot"
    exit 1
}

$platformMap = [ordered]@{
    Antigravity = [PSCustomObject]@{
        Name       = "Antigravity"
        DetectRoot = (Join-Path $env:USERPROFILE ".gemini")
        TargetDir  = (Join-Path $env:USERPROFILE ".gemini\config\skills\disk-cleanup")
    }
    ClaudeCode = [PSCustomObject]@{
        Name       = "ClaudeCode"
        DetectRoot = (Join-Path $env:USERPROFILE ".claude")
        TargetDir  = (Join-Path $env:USERPROFILE ".claude\skills\disk-cleanup")
    }
    Codex = [PSCustomObject]@{
        Name       = "Codex"
        DetectRoot = (Join-Path $env:USERPROFILE ".codex")
        TargetDir  = (Join-Path $env:USERPROFILE ".codex\skills\disk-cleanup")
    }
}

function Install-SkillToTarget {
    param(
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][string]$TargetDir
    )
    $targetScriptsDir = Join-Path $TargetDir "scripts"
    $dstSkillMd       = Join-Path $TargetDir "SKILL.md"
    $dstScanPs1       = Join-Path $targetScriptsDir "scan-disk.ps1"
    $isUpdate         = (Test-Path -LiteralPath $dstSkillMd)

    if ($PSCmdlet.ShouldProcess($TargetDir, "Install disk-cleanup SKILL.md and scripts\scan-disk.ps1")) {
        if (-not (Test-Path -LiteralPath $targetScriptsDir)) {
            New-Item -ItemType Directory -Path $targetScriptsDir -Force | Out-Null
        }
        Copy-Item -LiteralPath $srcSkillMd -Destination $dstSkillMd -Force
        Copy-Item -LiteralPath $srcScanPs1 -Destination $dstScanPs1 -Force

        $actionTag = if ($isUpdate) { "UPDATED" } else { "INSTALLED" }
        Write-Output ("  [{0}] {1,-12} -> {2}" -f $actionTag, $Label, $TargetDir)
    }
}

Write-Output "=== Windows Disk Cleanup Skill Installer (v1.1.0) ==="
Write-Output "Only SKILL.md and scripts\scan-disk.ps1 will be copied; unrelated configs are never touched.`n"

# Custom directory mode
if (-not [string]::IsNullOrWhiteSpace($CustomDir)) {
    Install-SkillToTarget -Label "Custom" -TargetDir $CustomDir
    Write-Output "`nTip: Set `$env:DISK_CLEANUP_SKILL_DIR = `"$CustomDir`" so the script resolves automatically."
    exit 0
}

$selectedTargets = @()

switch ($Platform) {
    "Antigravity" { $selectedTargets += $platformMap["Antigravity"] }
    "ClaudeCode"  { $selectedTargets += $platformMap["ClaudeCode"] }
    "Codex"       { $selectedTargets += $platformMap["Codex"] }
    "All"         {
        $selectedTargets += $platformMap["Antigravity"]
        $selectedTargets += $platformMap["ClaudeCode"]
        $selectedTargets += $platformMap["Codex"]
    }
    "Auto" {
        Write-Output "Detecting installed AI Agent config directories..."
        $detected = @()
        foreach ($key in $platformMap.Keys) {
            $entry = $platformMap[$key]
            $exists = Test-Path -LiteralPath $entry.DetectRoot
            $status = if ($exists) { "FOUND" } else { "not found" }
            Write-Output ("  - {0,-12} ({1}) : {2}" -f $entry.Name, $status, $entry.TargetDir)
            if ($exists) { $detected += $entry }
        }

        if ($detected.Count -gt 0) {
            if ($NonInteractive) {
                $selectedTargets = $detected
            } else {
                Write-Output ""
                $names = ($detected | ForEach-Object { $_.Name }) -join ", "
                $choice = Read-Host "Install to detected platform(s) [$names]? (Y=Yes / A=All 3 platforms / N=Cancel) [Y]"
                if ([string]::IsNullOrWhiteSpace($choice) -or $choice -match '^[Yy]') {
                    $selectedTargets = $detected
                } elseif ($choice -match '^[Aa]') {
                    $selectedTargets = @($platformMap["Antigravity"], $platformMap["ClaudeCode"], $platformMap["Codex"])
                } else {
                    Write-Output "Installation cancelled. No files were modified."
                    exit 0
                }
            }
        } else {
            Write-Output "`nNo existing ~/.gemini, ~/.claude, or ~/.codex directory was detected."
            if ($NonInteractive) {
                Write-Output "Use -Platform Antigravity|ClaudeCode|Codex|All to specify a target explicitly."
                exit 0
            }
            Write-Output "Select target platform to install:"
            Write-Output "  [1] Antigravity  (~/.gemini/config/skills/disk-cleanup/)"
            Write-Output "  [2] ClaudeCode   (~/.claude/skills/disk-cleanup/)"
            Write-Output "  [3] Codex        (~/.codex/skills/disk-cleanup/)"
            Write-Output "  [4] All 3 platforms"
            Write-Output "  [Q] Cancel"
            $pick = Read-Host "Enter choice [1/2/3/4/Q]"
            switch ($pick.Trim().ToUpperInvariant()) {
                "1" { $selectedTargets += $platformMap["Antigravity"] }
                "2" { $selectedTargets += $platformMap["ClaudeCode"] }
                "3" { $selectedTargets += $platformMap["Codex"] }
                "4" { $selectedTargets = @($platformMap["Antigravity"], $platformMap["ClaudeCode"], $platformMap["Codex"]) }
                default {
                    Write-Output "Installation cancelled. No files were modified."
                    exit 0
                }
            }
        }
    }
}

Write-Output "`nInstalling files..."
foreach ($t in $selectedTargets) {
    Install-SkillToTarget -Label $t.Name -TargetDir $t.TargetDir
}

Write-Output "`nDone! Open a new session in your AI Agent and invoke /disk-cleanup or ask:"
Write-Output '  "Scan my C: drive in read-only mode and categorize files into 3 risk tiers without deleting anything."'
