<#
.SYNOPSIS
    Strictly read-only, high-speed Windows disk usage scanner for windows-disk-cleanup-skill (v1.2.0).
.DESCRIPTION
    Compatible with Antigravity, Claude Code, Codex, and other SKILL.md-compatible AI Agents
    running on Windows 10/11 (Windows PowerShell 5.1+).

    v1.2.0 Enhancements:
    - Parallel C# directory sizing (Parallel.ForEach + Interlocked.Add) for 3x-5x faster scans.
    - Accurate per-user Recycle Bin sizing via $Recycle.Bin\<CurrentUserSID> (fixes the
      Shell.Application 0-byte bug for deleted folders).
    - Deduplicated `-Mode QuickAudit` combining drive overview, hotspots, symlinks, and ref checks.
    - Optional `-Json` structured output for deterministic AI Agent parsing.

    SAFETY GUARANTEE: This script is 100% READ-ONLY. It NEVER deletes, moves, renames, or
    modifies any file or registry key.
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter All -Mode Overview
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter C -Mode QuickAudit
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter C -Mode QuickAudit -Json
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter D -Mode Installers -MinSizeMB 100
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter D -Mode VerifyRefs
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$DriveLetter = "C",

    [Parameter(Mandatory = $false)]
    [ValidateSet("Overview", "DeepUser", "QuickAudit", "Installers", "VerifyRefs")]
    [string]$Mode = "Overview",

    [Parameter(Mandatory = $false)]
    [int]$MinSizeMB = 50,

    [Parameter(Mandatory = $false)]
    [int]$TopN = 25,

    [Parameter(Mandatory = $false)]
    [switch]$Json
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$csCode = @"
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

public static class DiskCleanupParallelScannerV2 {
    public static long GetSizeSerial(string path) {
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
                foreach (var fi in di.EnumerateFiles()) {
                    try { size += fi.Length; } catch {}
                }
                foreach (var sub in di.EnumerateDirectories()) {
                    try {
                        if ((sub.Attributes & FileAttributes.ReparsePoint) == 0) {
                            stack.Push(sub.FullName);
                        }
                    } catch {}
                }
            } catch {}
        }
        return size;
    }

    public static long GetSizeParallel(string path) {
        if (File.Exists(path)) {
            try { return new FileInfo(path).Length; } catch { return 0; }
        }
        long total = 0;
        var subDirs = new List<string>();
        try {
            var di = new DirectoryInfo(path);
            if ((di.Attributes & FileAttributes.ReparsePoint) != 0) return 0;
            foreach (var fi in di.EnumerateFiles()) {
                try { total += fi.Length; } catch {}
            }
            foreach (var sub in di.EnumerateDirectories()) {
                try {
                    if ((sub.Attributes & FileAttributes.ReparsePoint) == 0) {
                        subDirs.Add(sub.FullName);
                    }
                } catch {}
            }
        } catch {}

        if (subDirs.Count > 1) {
            Parallel.ForEach(subDirs, subPath => {
                long subSize = GetSizeSerial(subPath);
                Interlocked.Add(ref total, subSize);
            });
        } else if (subDirs.Count == 1) {
            total += GetSizeSerial(subDirs[0]);
        }
        return total;
    }

    public static List<FileInfo> FindLargeFiles(string rootPath, long minBytes, HashSet<string> extensions) {
        var results = new ConcurrentBag<FileInfo>();
        var topDirs = new List<string>();
        try {
            var di = new DirectoryInfo(rootPath);
            if ((di.Attributes & FileAttributes.ReparsePoint) != 0) return new List<FileInfo>();
            foreach (var fi in di.EnumerateFiles()) {
                try {
                    if (fi.Length >= minBytes && extensions.Contains(fi.Extension.ToLowerInvariant())) {
                        results.Add(fi);
                    }
                } catch {}
            }
            foreach (var sub in di.EnumerateDirectories()) {
                try {
                    if ((sub.Attributes & FileAttributes.ReparsePoint) == 0) {
                        topDirs.Add(sub.FullName);
                    }
                } catch {}
            }
        } catch {}

        Parallel.ForEach(topDirs, dirPath => {
            var stack = new Stack<string>();
            stack.Push(dirPath);
            while (stack.Count > 0) {
                var current = stack.Pop();
                try {
                    var di = new DirectoryInfo(current);
                    if ((di.Attributes & FileAttributes.ReparsePoint) != 0) continue;
                    foreach (var fi in di.EnumerateFiles()) {
                        try {
                            if (fi.Length >= minBytes && extensions.Contains(fi.Extension.ToLowerInvariant())) {
                                results.Add(fi);
                            }
                        } catch {}
                    }
                    foreach (var sub in di.EnumerateDirectories()) {
                        try {
                            if ((sub.Attributes & FileAttributes.ReparsePoint) == 0) {
                                stack.Push(sub.FullName);
                            }
                        } catch {}
                    }
                } catch {}
            }
        });
        return new List<FileInfo>(results);
    }

    public static List<string> FindReparsePoints(string rootPath) {
        var found = new List<string>();
        var stack = new Stack<string>();
        stack.Push(rootPath);
        while (stack.Count > 0) {
            var curr = stack.Pop();
            try {
                var di = new DirectoryInfo(curr);
                if ((di.Attributes & FileAttributes.ReparsePoint) != 0) {
                    found.Add(di.FullName);
                    continue;
                }
                foreach (var sub in di.EnumerateDirectories()) {
                    try {
                        if ((sub.Attributes & FileAttributes.ReparsePoint) != 0) {
                            found.Add(sub.FullName);
                        } else {
                            stack.Push(sub.FullName);
                        }
                    } catch {}
                }
            } catch {}
        }
        return found;
    }
}
"@

if (-not ("DiskCleanupParallelScannerV2" -as [type])) {
    Add-Type -TypeDefinition $csCode
}

function Get-DriveSummaries {
    $list = @()
    Get-PSDrive -PSProvider FileSystem | Where-Object { $null -ne $_.Used } | ForEach-Object {
        $total = ([double]$_.Used + [double]$_.Free) / 1GB
        $used  = ([double]$_.Used) / 1GB
        $free  = ([double]$_.Free) / 1GB
        $pct   = if ($total -gt 0) { [math]::Round(($used / $total) * 100, 1) } else { 0 }
        $list += [PSCustomObject]@{
            Drive   = $_.Name
            TotalGB = [math]::Round($total, 2)
            UsedGB  = [math]::Round($used, 2)
            FreeGB  = [math]::Round($free, 2)
            UsedPct = $pct
        }
    }
    return $list
}

function Get-RecycleBinStats {
    $sid = $null
    try { $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value } catch {}
    $totalBytes = [int64]0
    $perDrive = @()

    if ($sid) {
        Get-PSDrive -PSProvider FileSystem | Where-Object { $null -ne $_.Used } | ForEach-Object {
            $rbPath = "{0}:\`$Recycle.Bin\{1}" -f $_.Name, $sid
            if (Test-Path -LiteralPath $rbPath) {
                $sz = [DiskCleanupParallelScannerV2]::GetSizeSerial($rbPath)
                if ($sz -gt 0) {
                    $totalBytes += $sz
                    $perDrive += [PSCustomObject]@{
                        Drive  = $_.Name
                        SizeGB = [math]::Round($sz / 1GB, 2)
                        SizeMB = [math]::Round($sz / 1MB, 1)
                    }
                }
            }
        }
    }

    $itemCount = 0
    try {
        $shell = New-Object -ComObject Shell.Application
        $rb = $shell.NameSpace(0x0a)
        $itemCount = $rb.Items().Count
        if ($totalBytes -eq 0 -and $itemCount -gt 0) {
            foreach ($it in $rb.Items()) { $totalBytes += [int64]$it.Size }
        }
    } catch {}

    return [PSCustomObject]@{
        ItemCount = $itemCount
        TotalGB   = [math]::Round($totalBytes / 1GB, 2)
        TotalMB   = [math]::Round($totalBytes / 1MB, 1)
        PerDrive  = $perDrive
    }
}

function Get-TopSubdirs {
    param(
        [string]$RootPath,
        [int]$Limit = 25,
        [int]$MinMB = 20,
        [string[]]$SkipNames = @()
    )
    if (-not (Test-Path -LiteralPath $RootPath)) { return @() }
    $entries = @()
    Get-ChildItem -LiteralPath $RootPath -Directory -Force | ForEach-Object {
        if ($SkipNames -contains $_.Name) { return }
        $isLink = (($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
        $sz = if ($isLink) { [int64]0 } else { [DiskCleanupParallelScannerV2]::GetSizeParallel($_.FullName) }
        $entries += [PSCustomObject]@{
            Type      = if ($isLink) { "Symlink" } else { "Directory" }
            Path      = $_.FullName
            SizeGB    = [math]::Round($sz / 1GB, 2)
            SizeMB    = [math]::Round($sz / 1MB, 1)
            Bytes     = $sz
            LastWrite = $_.LastWriteTime.ToString("yyyy-MM-dd")
            Target    = if ($isLink) { ($_.Target -join "; ") } else { "" }
        }
    }
    Get-ChildItem -LiteralPath $RootPath -File -Force | Where-Object { $_.Length -ge ($MinMB * 1MB) } | ForEach-Object {
        $entries += [PSCustomObject]@{
            Type      = "File"
            Path      = $_.FullName
            SizeGB    = [math]::Round($_.Length / 1GB, 2)
            SizeMB    = [math]::Round($_.Length / 1MB, 1)
            Bytes     = [int64]$_.Length
            LastWrite = $_.LastWriteTime.ToString("yyyy-MM-dd")
            Target    = ""
        }
    }
    return @(
        $entries |
            Sort-Object Bytes -Descending |
            Where-Object { $_.SizeMB -ge $MinMB -or $_.Type -eq "Symlink" } |
            Select-Object -First $Limit
    )
}

function Write-SubdirSection {
    param([string]$Title, [object[]]$Entries)
    Write-Output "`n=== $Title ==="
    if (-not $Entries -or $Entries.Count -eq 0) {
        Write-Output "(No entries >= threshold)"
        return
    }
    foreach ($e in $Entries) {
        if ($e.Type -eq "Symlink") {
            "  [SYMLINK]  {0} -> {1}" -f $e.Path, $e.Target
        } elseif ($e.Type -eq "File") {
            "{0,8:N2} GB ({1,8:N1} MB) | {2} | [FILE] {3}" -f $e.SizeGB, $e.SizeMB, $e.LastWrite, $e.Path
        } else {
            "{0,8:N2} GB ({1,8:N1} MB) | {2} | {3}" -f $e.SizeGB, $e.SizeMB, $e.LastWrite, $e.Path
        }
    }
}

function Get-HotspotReport {
    $profile = $env:USERPROFILE
    $hotspots = @(
        "C:\ProgramData\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts",
        "C:\ProgramData\NVIDIA Corporation\Downloader",
        (Join-Path $profile "AppData\Local\Temp"),
        (Join-Path $profile "AppData\Local\NVIDIA\DXCache"),
        (Join-Path $profile "AppData\Local\Microsoft\Edge\User Data\Default\Cache"),
        (Join-Path $profile "AppData\Local\Microsoft\Edge\User Data\Default\Code Cache"),
        (Join-Path $profile "AppData\Local\Google\Chrome\User Data\Default\Cache"),
        (Join-Path $profile "AppData\Local\pip\Cache"),
        (Join-Path $profile "AppData\Local\uv\cache"),
        (Join-Path $profile "AppData\Roaming\Code\Crashpad"),
        "C:\Windows\Temp",
        "C:\Windows\SoftwareDistribution\Download"
    )
    $list = @()
    foreach ($h in $hotspots) {
        if (Test-Path -LiteralPath $h) {
            $sz = [DiskCleanupParallelScannerV2]::GetSizeParallel($h)
            $nested = [DiskCleanupParallelScannerV2]::FindReparsePoints($h)
            $list += [PSCustomObject]@{
                Path             = $h
                SizeGB           = [math]::Round($sz / 1GB, 2)
                SizeMB           = [math]::Round($sz / 1MB, 1)
                HasReparsePoints = ($nested.Count -gt 0)
                ReparsePoints    = @($nested)
            }
        }
    }
    return $list
}

function Get-RefVerification {
    param([string]$RootPath)
    $javaUser = [Environment]::GetEnvironmentVariable("JAVA_HOME", "User")
    $javaMach = [Environment]::GetEnvironmentVariable("JAVA_HOME", "Machine")
    $pathRefs = @(
        ([Environment]::GetEnvironmentVariable("Path", "User") + ";" + [Environment]::GetEnvironmentVariable("Path", "Machine")) -split ";" |
            Where-Object { $_ -and $_ -like "$RootPath*" } |
            Select-Object -Unique
    )
    $procs = @(
        Get-Process | Where-Object { $_.Path -and $_.Path -like "$RootPath*" } |
            Select-Object Name, Path -Unique |
            Sort-Object Path
    )
    $svcs = @(
        Get-Service | Where-Object { $_.Status -eq 'Running' -and $_.Name -match 'SQL|MySQL|PostgreSQL|Mongo|Redis|WeChat|QQPC|NVDisplay|AMDRyzen|Docker|WSL' } |
            Select-Object Name, Status, StartType
    )
    return [PSCustomObject]@{
        JavaHomeUser    = $javaUser
        JavaHomeMachine = $javaMach
        PathReferences  = $pathRefs
        RunningProcess  = $procs
        RunningServices = $svcs
    }
}

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$drives    = Get-DriveSummaries
$pagefiles = @(Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize, CurrentUsage, PeakUsage)
$rbStats   = Get-RecycleBinStats

if ($DriveLetter -eq "All") {
    $sw.Stop()
    if ($Json) {
        [PSCustomObject]@{
            Mode       = "AllOverview"
            ElapsedSec = [math]::Round($sw.Elapsed.TotalSeconds, 2)
            Drives     = $drives
            Pagefiles  = $pagefiles
            RecycleBin = $rbStats
        } | ConvertTo-Json -Depth 5
        exit 0
    }
    Write-Output "=== All Local Drives Overview ==="
    foreach ($d in $drives) {
        "{0}: Total {1,6:N2} GB | Used {2,6:N2} GB ({3,5:N1}%) | Free {4,6:N2} GB" -f $d.Drive, $d.TotalGB, $d.UsedGB, $d.UsedPct, $d.FreeGB
    }
    Write-Output "`n=== Active Pagefiles (CIM) ==="
    $pagefiles | Format-Table -AutoSize
    Write-Output ("Recycle Bin (Current User SID): {0} items | {1:N2} GB ({2:N1} MB)" -f $rbStats.ItemCount, $rbStats.TotalGB, $rbStats.TotalMB)
    exit 0
}

$root = ($DriveLetter.TrimEnd(':', '\')) + ":\"
if (-not (Test-Path -LiteralPath $root)) {
    Write-Error "Drive $root not found."
    exit 1
}

$resultObj = [ordered]@{
    Mode       = $Mode
    Drive      = $root
    Drives     = $drives
    Pagefiles  = $pagefiles
    RecycleBin = $rbStats
}

switch ($Mode) {
    "Overview" {
        $top = Get-TopSubdirs -RootPath $root -Limit $TopN -MinMB $MinSizeMB
        $resultObj["TopEntries"] = $top
        $sw.Stop()
        $resultObj["ElapsedSec"] = [math]::Round($sw.Elapsed.TotalSeconds, 2)

        if ($Json) { [PSCustomObject]$resultObj | ConvertTo-Json -Depth 5; exit 0 }

        Write-Output "=== All Local Drives Overview ==="
        foreach ($d in $drives) {
            "{0}: Total {1,6:N2} GB | Used {2,6:N2} GB ({3,5:N1}%) | Free {4,6:N2} GB" -f $d.Drive, $d.TotalGB, $d.UsedGB, $d.UsedPct, $d.FreeGB
        }
        Write-Output ("`nRecycle Bin (Current User SID): {0} items | {1:N2} GB ({2:N1} MB)" -f $rbStats.ItemCount, $rbStats.TotalGB, $rbStats.TotalMB)
        Write-SubdirSection -Title $root -Entries $top
        Write-Output ("`n[Completed in {0:N2}s]" -f $sw.Elapsed.TotalSeconds)
    }

    "DeepUser" {
        $profile = $env:USERPROFILE
        $sections = [ordered]@{
            UserProfile   = Get-TopSubdirs -RootPath $profile -Limit 25 -MinMB 20
            AppDataLocal  = Get-TopSubdirs -RootPath (Join-Path $profile "AppData\Local") -Limit 25 -MinMB 30
            AppDataRoam   = Get-TopSubdirs -RootPath (Join-Path $profile "AppData\Roaming") -Limit 25 -MinMB 30
            Documents     = Get-TopSubdirs -RootPath (Join-Path $profile "Documents") -Limit 15 -MinMB 20
            Desktop       = Get-TopSubdirs -RootPath (Join-Path $profile "Desktop") -Limit 15 -MinMB 10
            Downloads     = Get-TopSubdirs -RootPath (Join-Path $profile "Downloads") -Limit 15 -MinMB 10
            ProgramData   = Get-TopSubdirs -RootPath "C:\ProgramData" -Limit 20 -MinMB 30
        }
        $hotspots = Get-HotspotReport
        $resultObj["Sections"] = $sections
        $resultObj["Hotspots"] = $hotspots
        $sw.Stop()
        $resultObj["ElapsedSec"] = [math]::Round($sw.Elapsed.TotalSeconds, 2)

        if ($Json) { [PSCustomObject]$resultObj | ConvertTo-Json -Depth 6; exit 0 }

        foreach ($k in $sections.Keys) { Write-SubdirSection -Title $k -Entries $sections[$k] }
        Write-Output "`n=== Common Known Cache Hotspots (with Nested ReparsePoint Detection) ==="
        foreach ($h in $hotspots) {
            $flag = if ($h.HasReparsePoints) { " [NESTED SYMLINK DETECTED!]" } else { "" }
            "{0,8:N2} GB ({1,8:N1} MB) | {2}{3}" -f $h.SizeGB, $h.SizeMB, $h.Path, $flag
            foreach ($rp in $h.ReparsePoints) { "    -> [REPARSEPOINT] $rp" }
        }
        Write-Output ("`n[Completed in {0:N2}s]" -f $sw.Elapsed.TotalSeconds)
    }

    "QuickAudit" {
        # Deduplicated single-pass audit: avoids scanning C:\Users twice and skips slow WinSxS deep scan when only auditing user/cache areas
        $topRoot = if ($root -ieq "C:\") {
            Get-TopSubdirs -RootPath $root -Limit 15 -MinMB 50 -SkipNames @("Users", "Windows")
        } else {
            Get-TopSubdirs -RootPath $root -Limit $TopN -MinMB $MinSizeMB
        }
        $resultObj["TopRoot"] = $topRoot

        if ($root -ieq "C:\") {
            $profile = $env:USERPROFILE
            $resultObj["UserProfile"]  = Get-TopSubdirs -RootPath $profile -Limit 20 -MinMB 30 -SkipNames @("AppData")
            $resultObj["AppDataLocal"] = Get-TopSubdirs -RootPath (Join-Path $profile "AppData\Local") -Limit 20 -MinMB 30
            $resultObj["AppDataRoam"]  = Get-TopSubdirs -RootPath (Join-Path $profile "AppData\Roaming") -Limit 20 -MinMB 30
            $resultObj["ProgramData"]  = Get-TopSubdirs -RootPath "C:\ProgramData" -Limit 15 -MinMB 30
            $resultObj["Hotspots"]     = Get-HotspotReport
        }
        $resultObj["Refs"] = Get-RefVerification -RootPath $root
        $sw.Stop()
        $resultObj["ElapsedSec"] = [math]::Round($sw.Elapsed.TotalSeconds, 2)

        if ($Json) { [PSCustomObject]$resultObj | ConvertTo-Json -Depth 6; exit 0 }

        Write-Output "=== All Local Drives Overview ==="
        foreach ($d in $drives) {
            "{0}: Total {1,6:N2} GB | Used {2,6:N2} GB ({3,5:N1}%) | Free {4,6:N2} GB" -f $d.Drive, $d.TotalGB, $d.UsedGB, $d.UsedPct, $d.FreeGB
        }
        Write-Output ("`nRecycle Bin (Current User SID): {0} items | {1:N2} GB ({2:N1} MB)" -f $rbStats.ItemCount, $rbStats.TotalGB, $rbStats.TotalMB)
        if ($root -ieq "C:\") {
            Write-SubdirSection -Title "C:\ (excl. Users/Windows, audited below)" -Entries $resultObj["TopRoot"]
            Write-SubdirSection -Title "$env:USERPROFILE (excl. AppData, audited below)" -Entries $resultObj["UserProfile"]
            Write-SubdirSection -Title "AppData\Local" -Entries $resultObj["AppDataLocal"]
            Write-SubdirSection -Title "AppData\Roaming" -Entries $resultObj["AppDataRoam"]
            Write-SubdirSection -Title "C:\ProgramData" -Entries $resultObj["ProgramData"]
            Write-Output "`n=== Cache Hotspots & Nested ReparsePoint Guard ==="
            foreach ($h in $resultObj["Hotspots"]) {
                $flag = if ($h.HasReparsePoints) { " [NESTED SYMLINK DETECTED!]" } else { "" }
                "{0,8:N2} GB ({1,8:N1} MB) | {2}{3}" -f $h.SizeGB, $h.SizeMB, $h.Path, $flag
                foreach ($rp in $h.ReparsePoints) { "    -> [REPARSEPOINT] $rp" }
            }
        } else {
            Write-SubdirSection -Title $root -Entries $resultObj["TopRoot"]
        }
        Write-Output ("`n[QuickAudit completed in {0:N2}s]" -f $sw.Elapsed.TotalSeconds)
    }

    "Installers" {
        $extSet = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($e in @(".exe", ".msi", ".zip", ".rar", ".7z", ".iso", ".cab", ".esd", ".ppkg", ".crdownload")) {
            [void]$extSet.Add($e)
        }
        $found = [DiskCleanupParallelScannerV2]::FindLargeFiles($root, ([int64]$MinSizeMB * 1MB), $extSet)
        $topFiles = @(
            $found | Sort-Object Length -Descending | Select-Object -First $TopN | ForEach-Object {
                [PSCustomObject]@{
                    Path      = $_.FullName
                    SizeGB    = [math]::Round($_.Length / 1GB, 2)
                    SizeMB    = [math]::Round($_.Length / 1MB, 1)
                    LastWrite = $_.LastWriteTime.ToString("yyyy-MM-dd")
                }
            }
        )
        $gameCaches = @()
        foreach ($rel in @("WeGameApps\downloading", "SteamLibrary\steamapps\downloading", "`$WINDOWS.~TMP", "DeliveryOptimization\Cache")) {
            $gc = Join-Path $root $rel
            if (Test-Path -LiteralPath $gc) {
                $sz = [DiskCleanupParallelScannerV2]::GetSizeParallel($gc)
                $gameCaches += [PSCustomObject]@{
                    Path   = $gc
                    SizeGB = [math]::Round($sz / 1GB, 2)
                    SizeMB = [math]::Round($sz / 1MB, 1)
                }
            }
        }
        $resultObj["LargeInstallers"] = $topFiles
        $resultObj["GameAndStaging"]  = $gameCaches
        $sw.Stop()
        $resultObj["ElapsedSec"] = [math]::Round($sw.Elapsed.TotalSeconds, 2)

        if ($Json) { [PSCustomObject]$resultObj | ConvertTo-Json -Depth 5; exit 0 }

        Write-Output "`n=== Large Installers & Archives on $root (>= ${MinSizeMB}MB, skipping ReparsePoints) ==="
        foreach ($f in $topFiles) {
            "{0,8:N2} GB ({1,8:N1} MB) | {2} | {3}" -f $f.SizeGB, $f.SizeMB, $f.LastWrite, $f.Path
        }
        Write-Output "`n=== Game Download Caches & Staging Folders on $root ==="
        foreach ($gc in $gameCaches) {
            "{0,8:N2} GB ({1,8:N1} MB) | {2}" -f $gc.SizeGB, $gc.SizeMB, $gc.Path
        }
        Write-Output ("`n[Completed in {0:N2}s]" -f $sw.Elapsed.TotalSeconds)
    }

    "VerifyRefs" {
        $refs = Get-RefVerification -RootPath $root
        $resultObj["Refs"] = $refs
        $sw.Stop()
        $resultObj["ElapsedSec"] = [math]::Round($sw.Elapsed.TotalSeconds, 2)

        if ($Json) { [PSCustomObject]$resultObj | ConvertTo-Json -Depth 5; exit 0 }

        Write-Output "`n=== Environment Variables (JAVA_HOME & PATH referencing $root) ==="
        Write-Output ("JAVA_HOME (User)   : " + $refs.JavaHomeUser)
        Write-Output ("JAVA_HOME (Machine): " + $refs.JavaHomeMachine)
        foreach ($p in $refs.PathReferences) { Write-Output "  PATH: $p" }

        Write-Output "`n=== Running Processes Originating from $root ==="
        $refs.RunningProcess | Format-Table -AutoSize

        Write-Output "`n=== Running Database / Hardware / Core Services ==="
        $refs.RunningServices | Format-Table -AutoSize
        Write-Output ("[Completed in {0:N2}s]" -f $sw.Elapsed.TotalSeconds)
    }
}
