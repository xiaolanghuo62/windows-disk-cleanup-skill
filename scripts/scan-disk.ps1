<#
.SYNOPSIS
    Strictly read-only Windows disk usage scanner for the disk-cleanup AI Agent skill.
.DESCRIPTION
    Compatible with Antigravity, Claude Code, Codex, and other SKILL.md-compatible AI Agents
    running on Windows 10/11 (Windows PowerShell 5.1+).
    Scans disk space, top-level files/folders (skipping ReparsePoints to avoid double counting
    and infinite loops), user caches/AppData, large installers/archives, and verifies running
    processes, environment variables, active services, and pagefiles.

    SAFETY GUARANTEE: This script is 100% READ-ONLY. It NEVER deletes, moves, renames, or
    modifies any file or registry key.
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter All -Mode Overview
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter C -Mode Overview
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter C -Mode DeepUser
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter D -Mode Installers -MinSizeMB 100
    powershell -NoProfile -ExecutionPolicy Bypass -File "<SKILL_DIR>\scripts\scan-disk.ps1" -DriveLetter D -Mode VerifyRefs
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$DriveLetter = "C",

    [Parameter(Mandatory = $false)]
    [ValidateSet("Overview", "DeepUser", "Installers", "VerifyRefs")]
    [string]$Mode = "Overview",

    [Parameter(Mandatory = $false)]
    [int]$MinSizeMB = 50,

    [Parameter(Mandatory = $false)]
    [int]$TopN = 25
)

$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$csCode = @"
using System;
using System.Collections.Generic;
using System.IO;

public static class DiskCleanupReadOnlyScanner {
    public static long GetSize(string path) {
        if (File.Exists(path)) {
            try { return new FileInfo(path).Length; } catch { return 0; }
        }
        long size = 0;
        try {
            var di = new DirectoryInfo(path);
            if ((di.Attributes & FileAttributes.ReparsePoint) != 0) return 0;
            foreach (var fi in di.EnumerateFiles()) {
                try { size += fi.Length; } catch {}
            }
            foreach (var sub in di.EnumerateDirectories()) {
                try {
                    if ((sub.Attributes & FileAttributes.ReparsePoint) == 0) {
                        size += GetSize(sub.FullName);
                    }
                } catch {}
            }
        } catch {}
        return size;
    }

    public static List<FileInfo> FindLargeFiles(string rootPath, long minBytes, HashSet<string> extensions) {
        var results = new List<FileInfo>();
        var stack = new Stack<string>();
        stack.Push(rootPath);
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
        return results;
    }
}
"@

if (-not ("DiskCleanupReadOnlyScanner" -as [type])) {
    Add-Type -TypeDefinition $csCode
}

function Show-DriveSummary {
    Write-Output "=== All Local Drives Overview ==="
    Get-PSDrive -PSProvider FileSystem | Where-Object { $null -ne $_.Used } | ForEach-Object {
        $total = ($_.Used + $_.Free) / 1GB
        $used = $_.Used / 1GB
        $free = $_.Free / 1GB
        $pct = if ($total -gt 0) { ($used / $total) * 100 } else { 0 }
        "{0}: Total {1,6:N2} GB | Used {2,6:N2} GB ({3,5:N1}%) | Free {4,6:N2} GB" -f $_.Name, $total, $used, $pct, $free
    }
}

function Show-TopSubdirs {
    param([string]$RootPath, [int]$Limit = 25, [int]$MinMB = 20)
    Write-Output "`n=== $RootPath ==="
    if (-not (Test-Path -LiteralPath $RootPath)) {
        Write-Output "(Path not found)"
        return
    }
    $dirs = Get-ChildItem -LiteralPath $RootPath -Directory -Force | ForEach-Object {
        $isLink = (($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
        $sz = if ($isLink) { 0 } else { [DiskCleanupReadOnlyScanner]::GetSize($_.FullName) }
        [PSCustomObject]@{
            Path   = $_.FullName
            SizeGB = $sz / 1GB
            SizeMB = $sz / 1MB
            Bytes  = $sz
            LW     = $_.LastWriteTime.ToString("yyyy-MM-dd")
            IsLink = $isLink
            Target = if ($isLink) { ($_.Target -join "; ") } else { "" }
        }
    }
    $dirs | Sort-Object Bytes -Descending | Select-Object -First $Limit | Where-Object { $_.SizeMB -ge $MinMB -or $_.IsLink } | ForEach-Object {
        if ($_.IsLink) {
            "  [SYMLINK]  {0} -> {1}" -f $_.Path, $_.Target
        } else {
            "{0,8:N2} GB ({1,8:N1} MB) | {2} | {3}" -f $_.SizeGB, $_.SizeMB, $_.LW, $_.Path
        }
    }
    $files = Get-ChildItem -LiteralPath $RootPath -File -Force | Where-Object { $_.Length -ge ($MinMB * 1MB) } | Sort-Object Length -Descending | Select-Object -First 10
    foreach ($f in $files) {
        "{0,8:N2} GB ({1,8:N1} MB) | {2} | [FILE] {3}" -f ($f.Length / 1GB), ($f.Length / 1MB), $f.LastWriteTime.ToString("yyyy-MM-dd"), $f.FullName
    }
}

Show-DriveSummary

if ($DriveLetter -eq "All") {
    Write-Output "`n=== Active Pagefiles (CIM) ==="
    Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize, CurrentUsage, PeakUsage | Format-Table -AutoSize
    exit 0
}

$root = ($DriveLetter.TrimEnd(':', '\')) + ":\"
if (-not (Test-Path -LiteralPath $root)) {
    Write-Error "Drive $root not found."
    exit 1
}

switch ($Mode) {
    "Overview" {
        Write-Output "`n=== Active Pagefiles & Recycle Bin ==="
        Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize, CurrentUsage | Format-Table -AutoSize
        try {
            $shell = New-Object -ComObject Shell.Application
            $rb = $shell.NameSpace(0x0a)
            $rbItems = $rb.Items()
            $rbSize = 0
            foreach ($item in $rbItems) { $rbSize += $item.Size }
            Write-Output ("Recycle Bin Total: {0} items | {1:N2} MB" -f $rbItems.Count, ($rbSize / 1MB))
        } catch {}

        Write-Output "`n=== $root Top-Level Files (incl. Hidden/System) ==="
        Get-ChildItem -LiteralPath $root -File -Force | Sort-Object Length -Descending | Select-Object -First 20 | ForEach-Object {
            "{0,8:N2} GB ({1,8:N1} MB) | {2} | {3}" -f ($_.Length / 1GB), ($_.Length / 1MB), $_.LastWriteTime.ToString("yyyy-MM-dd"), $_.Name
        }

        Show-TopSubdirs -RootPath $root -Limit $TopN -MinMB $MinSizeMB
    }

    "DeepUser" {
        $profile = $env:USERPROFILE
        Show-TopSubdirs -RootPath $profile -Limit 25 -MinMB 20
        Show-TopSubdirs -RootPath (Join-Path $profile "AppData\Local") -Limit 25 -MinMB 30
        Show-TopSubdirs -RootPath (Join-Path $profile "AppData\Roaming") -Limit 25 -MinMB 30
        Show-TopSubdirs -RootPath (Join-Path $profile "Documents") -Limit 15 -MinMB 20
        Show-TopSubdirs -RootPath (Join-Path $profile "Desktop") -Limit 15 -MinMB 10
        Show-TopSubdirs -RootPath (Join-Path $profile "Downloads") -Limit 15 -MinMB 10
        Show-TopSubdirs -RootPath "C:\ProgramData" -Limit 20 -MinMB 30

        Write-Output "`n=== Common Known Cache Hotspots ==="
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
        foreach ($h in $hotspots) {
            if (Test-Path -LiteralPath $h) {
                $sz = [DiskCleanupReadOnlyScanner]::GetSize($h)
                "{0,8:N2} GB ({1,8:N1} MB) | {2}" -f ($sz / 1GB), ($sz / 1MB), $h
            }
        }
    }

    "Installers" {
        Write-Output "`n=== Large Installers & Archives on $root (>= ${MinSizeMB}MB, skipping ReparsePoints) ==="
        $extSet = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($e in @(".exe", ".msi", ".zip", ".rar", ".7z", ".iso", ".cab", ".esd", ".ppkg", ".crdownload")) {
            [void]$extSet.Add($e)
        }
        $found = [DiskCleanupReadOnlyScanner]::FindLargeFiles($root, ([int64]$MinSizeMB * 1MB), $extSet)
        $found | Sort-Object Length -Descending | Select-Object -First $TopN | ForEach-Object {
            "{0,8:N2} GB ({1,8:N1} MB) | {2} | {3}" -f ($_.Length / 1GB), ($_.Length / 1MB), $_.LastWriteTime.ToString("yyyy-MM-dd"), $_.FullName
        }

        Write-Output "`n=== Game Download Caches & Staging Folders on $root ==="
        $gameCaches = @(
            (Join-Path $root "WeGameApps\downloading"),
            (Join-Path $root "SteamLibrary\steamapps\downloading"),
            (Join-Path $root "`$WINDOWS.~TMP"),
            (Join-Path $root "DeliveryOptimization\Cache")
        )
        foreach ($gc in $gameCaches) {
            if (Test-Path -LiteralPath $gc) {
                $sz = [DiskCleanupReadOnlyScanner]::GetSize($gc)
                "{0,8:N2} GB ({1,8:N1} MB) | {2}" -f ($sz / 1GB), ($sz / 1MB), $gc
            }
        }
    }

    "VerifyRefs" {
        Write-Output "`n=== Environment Variables (JAVA_HOME & PATH referencing $root) ==="
        Write-Output ("JAVA_HOME (User)   : " + [Environment]::GetEnvironmentVariable("JAVA_HOME", "User"))
        Write-Output ("JAVA_HOME (Machine): " + [Environment]::GetEnvironmentVariable("JAVA_HOME", "Machine"))
        ([Environment]::GetEnvironmentVariable("Path", "User") + ";" + [Environment]::GetEnvironmentVariable("Path", "Machine")) -split ";" |
            Where-Object { $_ -and $_ -like "$root*" } |
            Select-Object -Unique |
            ForEach-Object { "  PATH: $_" }

        Write-Output "`n=== Running Processes Originating from $root ==="
        Get-Process | Where-Object { $_.Path -and $_.Path -like "$root*" } |
            Select-Object Name, Path -Unique |
            Sort-Object Path |
            Format-Table -AutoSize

        Write-Output "`n=== Running Database / Hardware / Core Services ==="
        Get-Service | Where-Object { $_.Status -eq 'Running' -and $_.Name -match 'SQL|MySQL|PostgreSQL|Mongo|Redis|WeChat|QQPC|NVDisplay|AMDRyzen|Docker|WSL' } |
            Select-Object Name, Status, StartType |
            Format-Table -AutoSize
    }
}
