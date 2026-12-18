<#
.SYNOPSIS
    Zero-dependency automated regression test suite for windows-disk-cleanup-skill (v1.2.0).
.DESCRIPTION
    Designed to run cleanly on both stock Windows PowerShell 5.1 and GitHub Actions (windows-latest).
    Verifies:
    1. PowerShell AST syntax for every *.ps1 script in the repository.
    2. SKILL.md YAML Frontmatter validity & required fields.
    3. scan-disk.ps1 read-only execution (`-DriveLetter All -Mode Overview -Json`) & JSON schema.
    4. Real NTFS Junction E2E guard tests (root junction + nested junction + KeepParent isolation +
       whitelist protection for C:\Windows, Program Files, .git repos, and chat directories).
    5. install.ps1 isolated install (copies only 3 skill files, preserves sibling config) & -Uninstall.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$repoRoot = Split-Path -Parent $PSScriptRoot
$passed = 0
$failed = 0

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if ($Condition) {
        $script:passed++
        Write-Output "  [PASS] $Message"
    } else {
        $script:failed++
        Write-Output "  [FAIL] $Message"
    }
}

Write-Output "=== Test 1: PowerShell AST Syntax Check (All *.ps1) ==="
$psFiles = Get-ChildItem -LiteralPath $repoRoot -Filter "*.ps1" -Recurse -File
foreach ($f in $psFiles) {
    $tokens = $null; $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors) | Out-Null
    $rel = $f.FullName.Substring($repoRoot.Length + 1)
    Assert-True ($errors.Count -eq 0) "AST syntax valid: $rel"
}

Write-Output "`n=== Test 2: SKILL.md YAML Frontmatter Validation ==="
$skillMd = Get-Content -LiteralPath (Join-Path $repoRoot "SKILL.md") -Raw -Encoding UTF8
Assert-True ($skillMd -match '(?s)^---\r?\nname: disk-cleanup\r?\ndescription: >-\r?\n  .+?\r?\n---') "SKILL.md has valid YAML frontmatter with name: disk-cleanup"
Assert-True ($skillMd -match 'safe-clean\.ps1') "SKILL.md references scripts/safe-clean.ps1"
Assert-True ($skillMd -match 'QuickAudit') "SKILL.md documents QuickAudit mode"

Write-Output "`n=== Test 3: scan-disk.ps1 Read-Only JSON Smoke Test ==="
$scanScript = Join-Path $repoRoot "scripts\scan-disk.ps1"
$jsonOut = (powershell -NoProfile -ExecutionPolicy Bypass -File $scanScript -DriveLetter All -Mode Overview -Json) -join "`n"
Assert-True ($LASTEXITCODE -eq 0) "scan-disk.ps1 exited with code 0"
$parsed = $jsonOut | ConvertFrom-Json
Assert-True ($parsed.Mode -eq "AllOverview") "JSON Mode == AllOverview"
Assert-True (@($parsed.Drives).Count -ge 1) "JSON contains at least 1 local drive"
Assert-True ($null -ne $parsed.RecycleBin) "JSON contains SID-based RecycleBin stats"

Write-Output "`n=== Test 4: safe-clean.ps1 Real NTFS Junction, Whitelist & KeepParent E2E ==="
$cleanScript = Join-Path $repoRoot "scripts\safe-clean.ps1"
$tmpRoot = Join-Path $env:TEMP ("disk_cleanup_ci_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$vaultDir       = Join-Path $tmpRoot "protected_vault"
$vaultFile      = Join-Path $vaultDir "important.bin"
$rootJunction   = Join-Path $tmpRoot "root_junction"
$nestedContainer = Join-Path $tmpRoot "nested_container"
$nestedInner    = Join-Path $nestedContainer "inner_junction"
$keepParentDir  = Join-Path $tmpRoot "cache_container"
$keepSafeChild  = Join-Path $keepParentDir "safe_garbage.tmp"
$keepLinkChild  = Join-Path $keepParentDir "nested_trap_dir"
$keepLinkInner  = Join-Path $keepLinkChild "trap_junction"
$gitRepoDir     = Join-Path $tmpRoot "my_project_repo"
$gitMetaDir     = Join-Path $gitRepoDir ".git"
$chatDir        = Join-Path $tmpRoot "Tencent Files\123456"
$safeDir        = Join-Path $tmpRoot "plain_safe_cache"
$safeFile       = Join-Path $safeDir "old_dump.tmp"

try {
    New-Item -ItemType Directory -Path $vaultDir, $nestedContainer, $keepLinkChild, $gitMetaDir, $chatDir, $safeDir -Force | Out-Null
    [System.IO.File]::WriteAllText($vaultFile, "DO_NOT_DELETE_VAULT")
    [System.IO.File]::WriteAllText($keepSafeChild, "SAFE_TO_CLEAR")
    [System.IO.File]::WriteAllText($safeFile, "PLAIN_GARBAGE")
    [System.IO.File]::WriteAllText((Join-Path $gitRepoDir "README.md"), "repo")
    [System.IO.File]::WriteAllText((Join-Path $chatDir "msg.db"), "chat")

    New-Item -ItemType Junction -Path $rootJunction -Target $vaultDir | Out-Null
    New-Item -ItemType Junction -Path $nestedInner -Target $vaultDir | Out-Null
    New-Item -ItemType Junction -Path $keepLinkInner -Target $vaultDir | Out-Null

    # 4a. Whitelist rejections: C:\Windows, C:\Program Files, .git repo, Tencent Files
    $wlJson = (& $cleanScript -Paths @("C:\Windows", "C:\Program Files", $gitRepoDir, $chatDir) -Action Delete -Json) -join "`n"
    $wlObj = $wlJson | ConvertFrom-Json
    Assert-True (@($wlObj.Items).Count -eq 4) "Whitelist tested all 4 protected paths"
    foreach ($it in $wlObj.Items) {
        Assert-True ($it.Status -eq "BLOCKED_WHITELIST") "Whitelist blocked: $($it.Path) ($($it.Note))"
    }
    Assert-True (Test-Path -LiteralPath $gitRepoDir) ".git repo directory still exists"
    Assert-True (Test-Path -LiteralPath $chatDir) "Tencent Files chat directory still exists"

    # 4b. Root & Nested ReparsePoint rejections
    $rpJson = (& $cleanScript -Paths @($rootJunction, $nestedContainer) -Action Delete -Json) -join "`n"
    $rpObj = $rpJson | ConvertFrom-Json
    Assert-True (@($rpObj.Items).Count -eq 2) "ReparsePoint guard tested both root & nested junctions"
    foreach ($it in $rpObj.Items) {
        Assert-True ($it.Status -eq "BLOCKED_REPARSEPOINT") "ReparsePoint guard blocked: $($it.Path)"
    }
    Assert-True (Test-Path -LiteralPath $vaultFile) "Protected vault file untouched after ReparsePoint block"

    # 4c. KeepParent mode: cleans safe sibling, preserves parent, blocks nested junction sibling
    $kpJson = (& $cleanScript -Paths @($keepParentDir) -Action Delete -KeepParent -Json) -join "`n"
    $kpObj = $kpJson | ConvertFrom-Json
    Assert-True ($kpObj.Items[0].Status -eq "CLEANED") "KeepParent status == CLEANED"
    Assert-True (Test-Path -LiteralPath $keepParentDir) "KeepParent preserved parent folder"
    Assert-True (-not (Test-Path -LiteralPath $keepSafeChild)) "KeepParent deleted safe child file"
    Assert-True (Test-Path -LiteralPath $keepLinkChild) "KeepParent blocked nested-junction child directory"
    Assert-True (Test-Path -LiteralPath $vaultFile) "Protected vault file STILL intact after KeepParent run"

    # 4d. Plain safe directory: -WhatIf does not delete (and emits valid JSON), real -Action Delete removes cleanly
    $wiJson = (& $cleanScript -Paths @($safeDir) -Action Delete -WhatIf -Json) -join "`n"
    $wiObj = $wiJson | ConvertFrom-Json
    Assert-True ($wiObj.WhatIf -eq $true -and $wiObj.Items[0].Status -eq "WHATIF" -and (Test-Path -LiteralPath $safeFile)) "WhatIf -Json emitted valid JSON and modified nothing"

    $delJson = (& $cleanScript -Paths @($safeDir) -Action Delete -Json) -join "`n"
    $delObj = $delJson | ConvertFrom-Json
    Assert-True ($delObj.Items[0].Status -eq "DELETED" -and (-not (Test-Path -LiteralPath $safeDir))) "Plain safe directory deleted cleanly"
} finally {
    # Safely unlink all test junctions non-recursively before removing temp root
    foreach ($j in @($rootJunction, $nestedInner, $keepLinkInner)) {
        if (Test-Path -LiteralPath $j) {
            try { [System.IO.Directory]::Delete($j, $false) } catch {}
        }
    }
    if (Test-Path -LiteralPath $tmpRoot) {
        Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Output "`n=== Test 5: install.ps1 Zero-Overwrite Install & Uninstall E2E ==="
$installer = Join-Path $repoRoot "install.ps1"
$instTmp   = Join-Path $env:TEMP ("disk_cleanup_install_ci_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
$sentinel  = Join-Path $instTmp "unrelated-config.json"

try {
    New-Item -ItemType Directory -Path $instTmp -Force | Out-Null
    [System.IO.File]::WriteAllText($sentinel, '{"preserved":true}')

    powershell -NoProfile -ExecutionPolicy Bypass -File $installer -CustomDir $instTmp | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "install.ps1 -CustomDir exited with code 0"
    Assert-True (Test-Path -LiteralPath (Join-Path $instTmp "SKILL.md")) "Installed SKILL.md"
    Assert-True (Test-Path -LiteralPath (Join-Path $instTmp "scripts\scan-disk.ps1")) "Installed scripts\scan-disk.ps1"
    Assert-True (Test-Path -LiteralPath (Join-Path $instTmp "scripts\safe-clean.ps1")) "Installed scripts\safe-clean.ps1"
    Assert-True ((Get-Content -LiteralPath $sentinel -Raw) -eq '{"preserved":true}') "Unrelated config preserved during install"

    powershell -NoProfile -ExecutionPolicy Bypass -File $installer -CustomDir $instTmp -Uninstall | Out-Null
    Assert-True ($LASTEXITCODE -eq 0) "install.ps1 -Uninstall exited with code 0"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $instTmp "SKILL.md"))) "Uninstalled SKILL.md"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $instTmp "scripts\safe-clean.ps1"))) "Uninstalled scripts\safe-clean.ps1"
    Assert-True ((Get-Content -LiteralPath $sentinel -Raw) -eq '{"preserved":true}') "Unrelated config STILL preserved after uninstall"
} finally {
    if (Test-Path -LiteralPath $instTmp) {
        Remove-Item -LiteralPath $instTmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Output ("`n=== Test Summary: {0} Passed, {1} Failed ===" -f $passed, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
