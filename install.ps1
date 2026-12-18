<#
.SYNOPSIS
    One-click installer & uninstaller for windows-disk-cleanup-skill (v1.2.0).
.DESCRIPTION
    Safely installs ONLY `SKILL.md`, `scripts\scan-disk.ps1`, and `scripts\safe-clean.ps1`
    into the standard global skill directories for Antigravity, Claude Code, and/or Codex
    without modifying or overwriting any unrelated configuration files.

    When `-Platform` is omitted (default: Auto), the script automatically detects which
    supported AI Agent config directories exist on this machine and prompts for confirmation.
    Supports `-WhatIf` dry-run preview and `-Uninstall` safe removal of skill files only.
.PARAMETER Platform
    Target AI Agent platform: Auto (default), Antigravity, ClaudeCode, Codex, or All.
.PARAMETER CustomDir
    Optional custom target directory (overrides -Platform when specified).
.PARAMETER Uninstall
    Remove only the installed disk-cleanup skill files from the target platform(s).
.PARAMETER NonInteractive
    Skip interactive confirmation prompt when using -Platform Auto.
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform Antigravity
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform All -WhatIf
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform All -Uninstall
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $false)]
    [ValidateSet("Auto", "Antigravity", "ClaudeCode", "Codex", "All")]
    [string]$Platform = "Auto",

    [Parameter(Mandatory = $false)]
    [string]$CustomDir = "",

    [Parameter(Mandatory = $false)]
    [switch]$Uninstall,

    [Parameter(Mandatory = $false)]
    [switch]$NonInteractive
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$repoRoot    = $PSScriptRoot
$srcSkillMd  = Join-Path $repoRoot "SKILL.md"
$srcScanPs1  = Join-Path $repoRoot "scripts\scan-disk.ps1"
$srcCleanPs1 = Join-Path $repoRoot "scripts\safe-clean.ps1"

if (-not $Uninstall) {
    foreach ($req in @($srcSkillMd, $srcScanPs1, $srcCleanPs1)) {
        if (-not (Test-Path -LiteralPath $req)) {
            Write-Error "Required source file not found: $req"
            exit 1
        }
    }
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
    $dstCleanPs1      = Join-Path $targetScriptsDir "safe-clean.ps1"
    $isUpdate         = (Test-Path -LiteralPath $dstSkillMd)

    if ($PSCmdlet.ShouldProcess($TargetDir, "Install disk-cleanup SKILL.md, scripts\scan-disk.ps1, and scripts\safe-clean.ps1")) {
        if (-not (Test-Path -LiteralPath $targetScriptsDir)) {
            New-Item -ItemType Directory -Path $targetScriptsDir -Force | Out-Null
        }
        Copy-Item -LiteralPath $srcSkillMd  -Destination $dstSkillMd  -Force
        Copy-Item -LiteralPath $srcScanPs1  -Destination $dstScanPs1  -Force
        Copy-Item -LiteralPath $srcCleanPs1 -Destination $dstCleanPs1 -Force

        $actionTag = if ($isUpdate) { "UPDATED" } else { "INSTALLED" }
        Write-Output ("  [{0}] {1,-12} -> {2}" -f $actionTag, $Label, $TargetDir)
    }
}

function Uninstall-SkillFromTarget {
    param(
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][string]$TargetDir
    )
    if (-not (Test-Path -LiteralPath $TargetDir)) {
        Write-Output ("  [NOT_FOUND] {0,-12} -> {1}" -f $Label, $TargetDir)
        return
    }
    $ownedFiles = @(
        (Join-Path $TargetDir "SKILL.md"),
        (Join-Path $TargetDir "scripts\scan-disk.ps1"),
        (Join-Path $TargetDir "scripts\safe-clean.ps1")
    )
    if ($PSCmdlet.ShouldProcess($TargetDir, "Uninstall only disk-cleanup owned files (preserving any unrelated files)")) {
        foreach ($f in $ownedFiles) {
            if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force }
        }
        $scriptsDir = Join-Path $TargetDir "scripts"
        if ((Test-Path -LiteralPath $scriptsDir) -and (@(Get-ChildItem -LiteralPath $scriptsDir -Force).Count -eq 0)) {
            Remove-Item -LiteralPath $scriptsDir -Force
        }
        if ((Test-Path -LiteralPath $TargetDir) -and (@(Get-ChildItem -LiteralPath $TargetDir -Force).Count -eq 0)) {
            Remove-Item -LiteralPath $TargetDir -Force
        }
        Write-Output ("  [REMOVED]   {0,-12} -> {1}" -f $Label, $TargetDir)
    }
}

Write-Output "=== Windows Disk Cleanup Skill Installer (v1.2.0) ==="
if ($Uninstall) {
    Write-Output "Uninstall mode: only disk-cleanup owned files will be removed; unrelated configs remain untouched.`n"
} else {
    Write-Output "Only SKILL.md, scripts\scan-disk.ps1, and scripts\safe-clean.ps1 will be copied; unrelated configs are never touched.`n"
}

if (-not [string]::IsNullOrWhiteSpace($CustomDir)) {
    if ($Uninstall) {
        Uninstall-SkillFromTarget -Label "Custom" -TargetDir $CustomDir
    } else {
        Install-SkillToTarget -Label "Custom" -TargetDir $CustomDir
        Write-Output "`nTip: Set `$env:DISK_CLEANUP_SKILL_DIR = `"$CustomDir`" so scripts resolve automatically."
    }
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
                $verb = if ($Uninstall) { "Uninstall from" } else { "Install to" }
                $choice = Read-Host "$verb detected platform(s) [$names]? (Y=Yes / A=All 3 platforms / N=Cancel) [Y]"
                if ([string]::IsNullOrWhiteSpace($choice) -or $choice -match '^[Yy]') {
                    $selectedTargets = $detected
                } elseif ($choice -match '^[Aa]') {
                    $selectedTargets = @($platformMap["Antigravity"], $platformMap["ClaudeCode"], $platformMap["Codex"])
                } else {
                    Write-Output "Operation cancelled. No files were modified."
                    exit 0
                }
            }
        } else {
            Write-Output "`nNo existing ~/.gemini, ~/.claude, or ~/.codex directory was detected."
            if ($NonInteractive) {
                Write-Output "Use -Platform Antigravity|ClaudeCode|Codex|All to specify a target explicitly."
                exit 0
            }
            Write-Output "Select target platform:"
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
                    Write-Output "Operation cancelled. No files were modified."
                    exit 0
                }
            }
        }
    }
}

Write-Output ""
foreach ($t in $selectedTargets) {
    if ($Uninstall) {
        Uninstall-SkillFromTarget -Label $t.Name -TargetDir $t.TargetDir
    } else {
        Install-SkillToTarget -Label $t.Name -TargetDir $t.TargetDir
    }
}

if (-not $Uninstall) {
    Write-Output "`nDone! Open a new session in your AI Agent and invoke /disk-cleanup or ask:"
    Write-Output '  "Scan my C: drive in read-only mode and categorize files into risk tiers without deleting anything."'
}
