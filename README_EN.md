**Language**: [简体中文](./README.md) | **English**

# Windows Disk Cleanup Skill

> **An engineering-grade, safety-first AI disk cleanup Skill tailored for Windows 10/11 (with deep adaptation for the Chinese Windows ecosystem)** — strictly read-only inspection first, 3-tier risk classification, 4 pre-delete safeguards, and human approval before touching a single byte.

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)
[![Version: v1.1.0](https://img.shields.io/badge/Version-v1.1.0-0ea5e9.svg)](#)
[![OS: Windows 10/11](https://img.shields.io/badge/OS-Windows%2010%2F11-0078D6.svg)](#)
[![PowerShell: 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE.svg)](#)
[![Compatible: Antigravity / Claude Code / Codex](https://img.shields.io/badge/Agent-Antigravity%20%7C%20Claude%20Code%20%7C%20Codex-blueviolet.svg)](#quick-install--multi-platform-setup)

---

## Why Do You Need This?

Asking an AI agent to "clean up my C: drive" without guardrails—or trusting aggressive one-click PC cleaners—frequently leads to real disasters on Windows:

- **Symlink / Junction Traversal**: In Windows PowerShell 5.1, running `Remove-Item -Recurse` on a folder that contains a nested NTFS Junction (such as Steam cross-drive libraries or third-party app-mover junctions) can traverse into and wipe real files on another drive.
- **Killing Live Runtimes**: A seemingly "old duplicate" `Microsoft Edge` folder on a secondary drive can actually be hosting the system's active `msedgewebview2.exe` runtime.
- **Mixed Download Folders**: Many developers install portable tools (VS Code, Git, Node, CAD tools) directly inside a custom browser download folder; wiping it blindly destroys active environments.
- **Missing the Real Space Hogs**: Conventional cleaners focus on a few hundred MB of browser cache while missing tens of GB of **abandoned WeGame / Steam `downloading` caches**, **NVIDIA App OTA installer leftovers**, **duplicate `.zip` + extracted installer folders**, and **`$WINDOWS.~TMP` upgrade remnants**.

### Core Engineering Safeguards

1. **100% Read-Only First**: The bundled [scripts/scan-disk.ps1](./scripts/scan-disk.ps1) contains zero write/delete operations. No file is touched until you explicitly approve item IDs.
2. **Mandatory 3-Tier Risk Classification**: Every scan produces structured tables split into **Low Risk (Safe to Clean)**, **Medium Risk (Requires Confirmation)**, and **High Risk (Protected Whitelist)** with exact paths, sizes, and last-modified dates.
3. **4 Pre-Delete Verification Checks**:
   - **PS 5.1 Nested `ReparsePoint` Stack Guard**: Runs a non-traversing stack-based directory check (`Test-HasReparsePoint`) across the target and all nested subdirectories before any recursive deletion.
   - **Active Process Detection**: Verifies `Get-Process` before deleting any suspected duplicate software folder.
   - **Registry, Env Var & Shortcut Verification**: Cross-checks `JAVA_HOME`, `PATH`, running database services (`SQL Server`, `MySQL`, etc.), game install registries, and `.lnk` targets.
   - **Graceful Privilege Degradation**: On non-elevated shells, skips restricted Windows system caches cleanly and directs you to **Windows Settings → Storage → Temporary Files**—never retries blindly or bypasses ACLs.
4. **Tiered & Reversible Deletion**: Low-risk pure caches are emptied while preserving parent folders; **medium-risk directories and large uncertain files default to `.NET SendToRecycleBin`** for one-click recovery.
5. **Deep Chinese Windows Ecosystem Adaptation**: Covers **WeChat (`xwechat`), QQ, Feishu (Lark), WPS, Quark, WeGame, Steam, NVIDIA App, VS Code, Python `uv-cache`/`pip`, Node/npm**, and app-mover symlink scenarios.

---

## Quick Install & Multi-Platform Setup

Follows the portable `SKILL.md` specification with automatic dynamic script path resolution—works out of the box on **Antigravity**, **Claude Code**, and **Codex**.

### Option A: One-Command Install (Recommended)

```powershell
git clone https://github.com/xiaolanghuo62/windows-disk-cleanup-skill.git; cd windows-disk-cleanup-skill; powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

By default, `install.ps1` auto-detects existing AI Agent config directories on your machine and prompts before installing. You can also target a specific platform directly:

```powershell
# Install for a specific platform (only copies SKILL.md & scripts\scan-disk.ps1)
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform Antigravity
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform ClaudeCode
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform Codex
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform All

# Dry-run preview without modifying anything
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform All -WhatIf
```

### Option B: Manual Copy Paths

| AI Platform | Global Skill Directory | Manual Copy Command (PowerShell) |
| --- | --- | --- |
| **Antigravity** | `~/.gemini/config/skills/disk-cleanup/` | `Copy-Item -Recurse .\windows-disk-cleanup-skill "$env:USERPROFILE\.gemini\config\skills\disk-cleanup"` |
| **Claude Code** | `~/.claude/skills/disk-cleanup/` | `Copy-Item -Recurse .\windows-disk-cleanup-skill "$env:USERPROFILE\.claude\skills\disk-cleanup"` |
| **Codex** | `~/.codex/skills/disk-cleanup/` (or `.agents/skills/disk-cleanup/`) | `Copy-Item -Recurse .\windows-disk-cleanup-skill "$env:USERPROFILE\.codex\skills\disk-cleanup"` |

> For custom installation locations, set `$env:DISK_CLEANUP_SKILL_DIR = "<your skill path>"` so `SKILL.md` resolves `scripts/scan-disk.ps1` automatically.

### Usage

In any new chat session, invoke `/disk-cleanup` or ask naturally:
- `"Scan my C: drive in read-only mode and categorize files into 3 risk tiers without deleting anything."`
- `"Check which drive is fullest and draft a phased cleanup/migration plan."`

---

## Workflow Overview

```text
1. Fast Multi-Drive Overview (-DriveLetter All -Mode Overview)
        │  < 2s: shows all drive capacities, free space, and pagefile.sys locations
        ▼
2. Threshold-Based Deep Scan (only user-specified or >= 80% used / < 30 GB free drives)
        │  DeepUser for C:, Installers for data/game drives (skipping ReparsePoints)
        ▼
3. Reference Verification & 3-Tier Report (-Mode VerifyRefs)
        │  Checks symlinks, live processes, JAVA_HOME/PATH, and active DB services
        ▼
4. Explicit Human Approval (e.g., "Clean L1~L8, send M1 to Recycle Bin")
        │  Confirms ambiguous delete-vs-migrate choices before taking action
        ▼
5. Tiered Cleanup & Space Verification
        └─ Clears low-risk caches / recycles medium-risk items -> outputs exact before/after table
```

---

## Results Preview

Sanitized demo run (see full 3-tier tables and cleanup breakdown in **[examples/sample-report.md](./examples/sample-report.md)**):

| Drive | Free Before | Free After | Net Reclaimed | Usage Change |
| --- | --- | --- | --- | --- |
| **C: (System)** | 16.20 GB | **24.53 GB** | **+8.33 GB** | 86.5% → **79.6%** |
| **D: (Data / Games)** | 87.50 GB | **170.45 GB** | **+82.95 GB** | 82.5% → **65.9%** |
| **E: (Archive)** | 181.60 GB | **181.60 GB** | +0.00 GB | 39.5% → **39.5%** |
| **Total** | 285.30 GB | **376.58 GB** | **+91.28 GB** | All drives healthy |

---

## Repository Structure

```text
windows-disk-cleanup-skill/
├── SKILL.md                   # Core AI Skill instructions (YAML Frontmatter, checklists & safeguards)
├── install.ps1                # One-click multi-platform installer (Antigravity / Claude Code / Codex)
├── scripts/
│   └── scan-disk.ps1          # 100% read-only PowerShell + inline C# scanner (ReparsePoint-safe)
├── examples/
│   └── sample-report.md       # Fully sanitized 3-tier report & cleanup verification sample
├── README.md                  # Chinese documentation
├── README_EN.md               # English documentation
├── LICENSE                    # MIT License
└── .gitignore                 # Git ignore rules
```

---

## Security & Disclaimer

- Released under the **[MIT License](./LICENSE)** on an "AS IS" basis without warranty of any kind.
- While this skill enforces read-only scanning, 3-tier risk reporting, nested `ReparsePoint` pre-checks, active process verification, and Recycle Bin safeguards, **disk cleanup is an inherently sensitive operation—always review every target path before approving deletion**.
- Back up irreplaceable personal documents, repositories, and chat histories before cleaning. The author is not liable for data loss caused by bypassing confirmation prompts, custom modifications, or misuse.
