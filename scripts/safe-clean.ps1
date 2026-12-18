<#
.SYNOPSIS
    Code-enforced safe cleanup engine for windows-disk-cleanup-skill (v1.2.0).
.DESCRIPTION
    Moves safety guardrails from LLM prompt instructions into deterministic PowerShell 5.1 code:
    1. Built-in Hardcoded Protection Whitelist (rejects Windows core, Program Files, pagefile/hiberfil,
       user root folders, chat histories, and directories containing .git repositories).
    2. Top-Level + Nested ReparsePoint Stack Pre-Check (prevents PS 5.1 Remove-Item -Recurse from
       traversing NTFS junctions or symlinks).
    3. Active Process Guard (blocks deleting any directory currently hosting a running process).
    4. Defaults to `-Action Recycle` (.NET Microsoft.VisualBasic SendToRecycleBin) for reversible
       safety; permanent deletion requires explicit `-Action Delete`.
    5. Supports `-KeepParent` (cleans safe children individually while preserving the parent cache
       folder and isolating any nested-symlink child) and native `-WhatIf` dry-run preview.
    6. Accurate scalar before/after Get-PSDrive delta separating Immediate Physical Freed GB from
       Recycled Logical GB.
.EXAMPLE
    # Dry-run preview (modifies nothing)
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\safe-clean.ps1" -Paths "C:\Users\Demo\Downloads\old.zip" -WhatIf

    # Medium-risk item: default Action=Recycle (sends to Recycle Bin)
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\safe-clean.ps1" -Paths "C:\Users\Demo\AppData\Roaming\OldApp"

    # Low-risk cache folder: clear safe children, keep parent dir, auto-block nested symlinks
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\safe-clean.ps1" -Paths "$env:LOCALAPPDATA\Temp" -Action Delete -KeepParent
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [string[]]$Paths,

    [Parameter(Mandatory = $false)]
    [ValidateSet("Recycle", "Delete")]
    [string]$Action = "Recycle",

    [Parameter(Mandatory = $false)]
    [switch]$KeepParent,

    [Parameter(Mandatory = $false)]
    [switch]$Json
)

$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName Microsoft.VisualBasic

$sizerCode = @"
using System;
using System.Collections.Generic;
using System.IO;

public static class SafeCleanHelperV2 {
    public static long GetSize(string path) {
        if (File.Exists(path)) {
            try { return new FileInfo(path).Length; } catch { return 0; }
        }
        long size = 0;
        var stack = new Stack<string>();
        stack.Push(path);
        while (stack.Count > 0) {
            var curr = stack.Pop();
            try {
                var di = new DirectoryInfo(curr);
                if ((di.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                foreach (var fi in di.EnumerateFiles()) { try { size += fi.Length; } catch {} }
                foreach (var sub in di.EnumerateDirectories()) {
                    try { if ((sub.Attributes & FileAttributes.ReparsePoint) == 0) stack.Push(sub.FullName); } catch {}
                }
            } catch {}
        }
        return size;
    }

    public static bool HasReparsePoint(string path) {
        try {
            var attr = File.GetAttributes(path);
            if ((attr & FileAttributes.ReparsePoint) != 0) return true;
            if ((attr & FileAttributes.Directory) == 0) return false;
        } catch { return false; }

        var stack = new Stack<string>();
        stack.Push(path);
        while (stack.Count > 0) {
            var curr = stack.Pop();
            try {
                var di = new DirectoryInfo(curr);
                foreach (var sub in di.EnumerateDirectories()) {
                    try {
                        if ((sub.Attributes & FileAttributes.ReparsePoint) != 0) return true;
                        stack.Push(sub.FullName);
                    } catch {}
                }
            } catch {}
        }
        return false;
    }

    public static bool ContainsGitRepo(string path) {
        if (!Directory.Exists(path)) return false;
        if (Directory.Exists(Path.Combine(path, ".git"))) return true;
        var stack = new Stack<string>();
        stack.Push(path);
        int depthGuard = 0;
        while (stack.Count > 0 && depthGuard < 5000) {
            depthGuard++;
            var curr = stack.Pop();
            try {
                var di = new DirectoryInfo(curr);
                if ((di.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                foreach (var sub in di.EnumerateDirectories()) {
                    try {
                        if (sub.Name.Equals(".git", StringComparison.OrdinalIgnoreCase)) return true;
                        if ((sub.Attributes & FileAttributes.ReparsePoint) == 0) stack.Push(sub.FullName);
                    } catch {}
                }
            } catch {}
        }
        return false;
    }
}
"@

if (-not ("SafeCleanHelperV2" -as [type])) {
    Add-Type -TypeDefinition $sizerCode
}

function Get-WhitelistBlockReason {
    param([string]$FullPath)
    $norm = $FullPath.TrimEnd('\')
    if ($norm -match '^[A-Za-z]:$') { return "Drive root is strictly protected" }

    # Protected system files on any drive
    if ($norm -match '^[A-Za-z]:\\(pagefile\.sys|hiberfil\.sys|swapfile\.sys)$') {
        return "Windows virtual memory / hibernation system file is protected"
    }

    # Explicitly allowed Windows cache leaf dirs
    $allowedWinCaches = @(
        "C:\Windows\Temp",
        "C:\Windows\SoftwareDistribution\Download",
        "C:\Windows\Logs"
    )
    $isAllowedWinCache = $false
    foreach ($aw in $allowedWinCaches) {
        if ($norm -ieq $aw -or $norm -ilike "$aw\*") { $isAllowedWinCache = $true; break }
    }
    if (-not $isAllowedWinCache -and ($norm -ieq "C:\Windows" -or $norm -ilike "C:\Windows\*")) {
        return "C:\Windows core directory is protected"
    }

    # Protected program & system structures
    $protectedPrefixes = @(
        "C:\Program Files",
        "C:\Program Files (x86)",
        "C:\ProgramData\Microsoft",
        "C:\ProgramData\Package Cache",
        "C:\ProgramData\NVIDIA\NGX"
    )
    foreach ($pp in $protectedPrefixes) {
        if ($norm -ieq $pp -or $norm -ilike "$pp\*") {
            return "Protected system/program prefix: $pp"
        }
    }

    if ($norm -match '^[A-Za-z]:\\(WindowsApps|WpSystem|System Volume Information|Recovery)(\\|$)') {
        return "Protected Windows system volume / Store directory"
    }

    # Never allow wiping entire user root folders directly
    $exactBlocked = @(
        $env:USERPROFILE.TrimEnd('\'),
        (Join-Path $env:USERPROFILE "Desktop"),
        (Join-Path $env:USERPROFILE "Documents"),
        (Join-Path $env:USERPROFILE "Downloads"),
        (Join-Path $env:USERPROFILE "Pictures"),
        (Join-Path $env:USERPROFILE "Videos"),
        (Join-Path $env:USERPROFILE "AppData"),
        (Join-Path $env:USERPROFILE "AppData\Local"),
        (Join-Path $env:USERPROFILE "AppData\Roaming"),
        (Join-Path $env:USERPROFILE "AppData\LocalLow"),
        (Join-Path $env:USERPROFILE "AppData\Local\Packages"),
        (Join-Path $env:USERPROFILE "AppData\Local\Programs"),
        (Join-Path $env:USERPROFILE "AppData\Roaming\Tencent"),
        (Join-Path $env:USERPROFILE "AppData\Roaming\Tencent\xwechat"),
        (Join-Path $env:USERPROFILE "AppData\Roaming\LarkShell")
    )
    foreach ($eb in $exactBlocked) {
        if ($norm -ieq $eb) {
            return "Whole user/app root folder cannot be deleted directly (target a specific safe subfolder or use in-app settings)"
        }
    }

    # Chat history stores are strictly protected
    if ($norm -match '\\(Tencent Files|WeChat Files|xwechat_files|微信聊天文件)(\\|$)') {
        return "Personal chat history directory is protected by whitelist"
    }

    # Protect any directory containing a .git repository
    if ((Test-Path -LiteralPath $FullPath -PathType Container) -and [SafeCleanHelperV2]::ContainsGitRepo($FullPath)) {
        return "Contains a .git repository (protected against accidental code loss)"
    }

    return $null
}

# Snapshot running process paths once for fast checks
$runningProcPaths = @(
    Get-Process | Where-Object { $_.Path } | ForEach-Object { $_.Path.ToLowerInvariant() } | Select-Object -Unique
)

function Get-RunningProcessBlocker {
    param([string]$FullPath)
    $prefix = $FullPath.TrimEnd('\').ToLowerInvariant()
    foreach ($pp in $runningProcPaths) {
        if ($pp -eq $prefix -or $pp.StartsWith("$prefix\")) {
            return $pp
        }
    }
    return $null
}

function Invoke-SingleRemoval {
    param([string]$ItemPath, [string]$ModeAction)
    $isDir = Test-Path -LiteralPath $ItemPath -PathType Container
    if ($ModeAction -eq "Recycle") {
        if ($isDir) {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory(
                $ItemPath,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
            )
        } else {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
                $ItemPath,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
            )
        }
    } else {
        if ($isDir) {
            Remove-Item -LiteralPath $ItemPath -Recurse -Force -ErrorAction Stop
        } else {
            Remove-Item -LiteralPath $ItemPath -Force -ErrorAction Stop
        }
    }
}

# Snapshot scalar free bytes before cleanup for all involved drives
$driveLetters = @(
    $Paths | ForEach-Object {
        if ($_ -match '^([A-Za-z]):') { $Matches[1].ToUpperInvariant() }
    } | Select-Object -Unique
)
$beforeFreeMap = @{}
$totalMap      = @{}
foreach ($dl in $driveLetters) {
    $drv = Get-PSDrive -Name $dl -ErrorAction SilentlyContinue
    if ($drv) {
        $beforeFreeMap[$dl] = [double]$drv.Free
        $totalMap[$dl]      = [double]($drv.Used + $drv.Free)
    }
}

$itemReports = @()
$totalRecycledBytes = [int64]0
$totalDeletedBytes  = [int64]0

foreach ($rawPath in $Paths) {
    if (-not (Test-Path -LiteralPath $rawPath)) {
        $itemReports += [PSCustomObject]@{
            Path     = $rawPath
            Action   = $Action
            Status   = "NOT_FOUND"
            BeforeMB = 0.0
            AfterMB  = 0.0
            FreedMB  = 0.0
            Skipped  = 0
            Note     = "Path does not exist"
        }
        continue
    }

    $fullPath = (Get-Item -LiteralPath $rawPath -Force).FullName

    # Guard 1: Whitelist check (short-circuit immediately without wasting I/O scanning C:\Windows)
    $wlReason = Get-WhitelistBlockReason -FullPath $fullPath
    if ($wlReason) {
        $itemReports += [PSCustomObject]@{
            Path     = $fullPath
            Action   = $Action
            Status   = "BLOCKED_WHITELIST"
            BeforeMB = $null
            AfterMB  = $null
            FreedMB  = 0.0
            Skipped  = 0
            Note     = $wlReason
        }
        continue
    }

    # Guard 2: Active process check (short-circuit immediately)
    $procHit = Get-RunningProcessBlocker -FullPath $fullPath
    if ($procHit) {
        $itemReports += [PSCustomObject]@{
            Path     = $fullPath
            Action   = $Action
            Status   = "BLOCKED_ACTIVE_PROCESS"
            BeforeMB = $null
            AfterMB  = $null
            FreedMB  = 0.0
            Skipped  = 0
            Note     = "Running process detected: $procHit"
        }
        continue
    }

    $isDir = Test-Path -LiteralPath $fullPath -PathType Container
    $beforeBytes = [SafeCleanHelperV2]::GetSize($fullPath)

    if ($KeepParent -and $isDir) {
        # Root itself must not be a ReparsePoint
        $rootAttr = [System.IO.File]::GetAttributes($fullPath)
        if (($rootAttr -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            $itemReports += [PSCustomObject]@{
                Path     = $fullPath
                Action   = $Action
                Status   = "BLOCKED_REPARSEPOINT"
                BeforeMB = 0.0; AfterMB = 0.0; FreedMB = 0.0; Skipped = 0
                Note     = "Target directory itself is a ReparsePoint (symlink/junction)"
            }
            continue
        }

        $lockedSkipped  = 0
        $guardBlocked   = @()
        $children = Get-ChildItem -LiteralPath $fullPath -Force
        foreach ($child in $children) {
            $cPath = $child.FullName
            if ([SafeCleanHelperV2]::HasReparsePoint($cPath)) {
                $guardBlocked += $child.Name
                continue
            }
            if ((Get-WhitelistBlockReason -FullPath $cPath) -or (Get-RunningProcessBlocker -FullPath $cPath)) {
                $guardBlocked += $child.Name
                continue
            }
            $shouldRun = if ($WhatIfPreference -and $Json) { $false } else { $PSCmdlet.ShouldProcess($cPath, "$Action (KeepParent child)") }
            if ($shouldRun) {
                try {
                    Invoke-SingleRemoval -ItemPath $cPath -ModeAction $Action
                } catch {
                    $lockedSkipped++
                }
            }
        }
        $afterBytes = [SafeCleanHelperV2]::GetSize($fullPath)
        $freedBytes = [math]::Max([int64]0, $beforeBytes - $afterBytes)
        if ($Action -eq "Recycle") { $totalRecycledBytes += $freedBytes } else { $totalDeletedBytes += $freedBytes }

        $notes = @()
        if ($WhatIfPreference) { $notes += "WhatIf dry-run" }
        if ($lockedSkipped -gt 0) { $notes += "Skipped $lockedSkipped locked/ACL item(s)" }
        if ($guardBlocked.Count -gt 0) { $notes += "ReparsePoint/Safety blocked: [$($guardBlocked -join ', ')]" }
        if ($notes.Count -eq 0) { $notes += "Parent preserved, children cleared" }

        $itemReports += [PSCustomObject]@{
            Path     = $fullPath
            Action   = "$Action (KeepParent)"
            Status   = if ($WhatIfPreference) { "WHATIF" } else { "CLEANED" }
            BeforeMB = [math]::Round($beforeBytes / 1MB, 1)
            AfterMB  = [math]::Round($afterBytes / 1MB, 1)
            FreedMB  = [math]::Round($freedBytes / 1MB, 1)
            Skipped  = $lockedSkipped
            Note     = ($notes -join "; ")
        }
    } else {
        # Guard 3: Top-level + nested ReparsePoint pre-check
        if ([SafeCleanHelperV2]::HasReparsePoint($fullPath)) {
            $itemReports += [PSCustomObject]@{
                Path     = $fullPath
                Action   = $Action
                Status   = "BLOCKED_REPARSEPOINT"
                BeforeMB = [math]::Round($beforeBytes / 1MB, 1)
                AfterMB  = [math]::Round($beforeBytes / 1MB, 1)
                FreedMB  = 0.0
                Skipped  = 0
                Note     = "Top-level or nested ReparsePoint detected; recursive removal aborted"
            }
            continue
        }

        $skipped = 0
        $errMsg = $null
        $shouldRun = if ($WhatIfPreference -and $Json) { $false } else { $PSCmdlet.ShouldProcess($fullPath, $Action) }
        if ($shouldRun) {
            try {
                Invoke-SingleRemoval -ItemPath $fullPath -ModeAction $Action
            } catch {
                $skipped++
                $errMsg = $_.Exception.Message
            }
        }
        $afterBytes = if (Test-Path -LiteralPath $fullPath) { [SafeCleanHelperV2]::GetSize($fullPath) } else { [int64]0 }
        $freedBytes = [math]::Max([int64]0, $beforeBytes - $afterBytes)
        if ($Action -eq "Recycle") { $totalRecycledBytes += $freedBytes } else { $totalDeletedBytes += $freedBytes }

        $itemReports += [PSCustomObject]@{
            Path     = $fullPath
            Action   = $Action
            Status   = if ($WhatIfPreference) { "WHATIF" } elseif ($skipped -eq 0) { if ($Action -eq "Recycle") { "RECYCLED" } else { "DELETED" } } else { "PARTIAL_OR_SKIPPED" }
            BeforeMB = [math]::Round($beforeBytes / 1MB, 1)
            AfterMB  = [math]::Round($afterBytes / 1MB, 1)
            FreedMB  = [math]::Round($freedBytes / 1MB, 1)
            Skipped  = $skipped
            Note     = if ($WhatIfPreference) { "WhatIf dry-run" } elseif ($errMsg) { "Skipped: $errMsg" } elseif ($Action -eq "Recycle") { "Moved to Recycle Bin (reversible)" } else { "Permanently deleted" }
        }
    }
}

# Compute physical drive deltas
$driveDeltas = @()
foreach ($dl in $driveLetters) {
    if (-not $beforeFreeMap.ContainsKey($dl)) { continue }
    $drvAfter  = Get-PSDrive -Name $dl -ErrorAction SilentlyContinue
    $afterFree = [double]$drvAfter.Free
    $tot       = $totalMap[$dl]
    $usedAfter = $tot - $afterFree
    $driveDeltas += [PSCustomObject]@{
        Drive                    = $dl
        BeforeFreeGB             = [math]::Round($beforeFreeMap[$dl] / 1GB, 2)
        AfterFreeGB              = [math]::Round($afterFree / 1GB, 2)
        ImmediatePhysicalFreedGB = [math]::Round(($afterFree - $beforeFreeMap[$dl]) / 1GB, 2)
        UsedPctAfter             = [math]::Round(($usedAfter / $tot) * 100, 1)
    }
}

$summary = [PSCustomObject]@{
    WhatIf                    = [bool]$WhatIfPreference
    ImmediateDeletedLogicalGB = [math]::Round($totalDeletedBytes / 1GB, 2)
    RecycledLogicalGB         = [math]::Round($totalRecycledBytes / 1GB, 2)
    Items                     = $itemReports
    Drives                    = $driveDeltas
}

if ($Json) {
    $summary | ConvertTo-Json -Depth 5
    exit 0
}

Write-Output "=== Safe Clean Summary ==="
$itemReports | Select-Object Status, Action, BeforeMB, AfterMB, FreedMB, Path, Note | Format-Table -AutoSize
Write-Output ("Logical Deleted (immediate) : {0:N2} GB" -f $summary.ImmediateDeletedLogicalGB)
Write-Output ("Logical Recycled (undoable) : {0:N2} GB (physical space reclaimed after emptying Recycle Bin)" -f $summary.RecycledLogicalGB)
Write-Output "`n=== Drive Space Delta ==="
$driveDeltas | Format-Table -AutoSize
