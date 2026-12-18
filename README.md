**语言 / Language**：**简体中文** | [English](./README_EN.md)

# Windows Disk Cleanup Skill

> **专为中文 Windows 生态打造的 AI 安全磁盘清理 Skill** — 先只读盘点、三类风险分级、四重防误删核验，再由你拍板释放上百 GB 空间。

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)
[![Version: v1.2.0](https://img.shields.io/badge/Version-v1.2.0-0ea5e9.svg)](#)
[![CI](https://github.com/xiaolanghuo62/windows-disk-cleanup-skill/actions/workflows/ci.yml/badge.svg)](https://github.com/xiaolanghuo62/windows-disk-cleanup-skill/actions/workflows/ci.yml)
[![OS: Windows 10/11](https://img.shields.io/badge/OS-Windows%2010%2F11-0078D6.svg)](#)
[![PowerShell: 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE.svg)](#)
[![Compatible: Antigravity / Claude Code / Codex](https://img.shields.io/badge/Agent-Antigravity%20%7C%20Claude%20Code%20%7C%20Codex-blueviolet.svg)](#快速安装与多平台配置)

---

## 为什么需要它？

让 AI 直接跑一条清理命令删文件，或者用第三方清理软件“一键强力瘦身”，在中文 Windows 环境下极易踩坑：
- **误穿符号链接**：用 PowerShell 5.1 直接 `Remove-Item -Recurse` 删目录，可能顺着腾讯电脑管家“软件搬家”或 Steam 跨盘联接点把本体一起删光。
- **误杀活跃运行时**：某些非系统盘里看起来像“旧副本”的 `Microsoft Edge` 目录，实际可能是当前系统正在运行的 `msedgewebview2.exe` 运行时。
- **下载目录混装灾难**：不少用户习惯直接把 VS Code、Git、Node 或设计软件装进浏览器下载目录，暴力清空等于直接毁掉工作环境。
- **找不到真正的大头**：普通清理工具只盯着几百 MB 的浏览器缓存，却经常漏掉动辄几十 GB 的 **WeGame / Steam 中断下载缓存**、**NVIDIA App 历史 OTA 驱动包**、**双份解压安装包**和 **`$WINDOWS.~TMP` 升级残骸**。

### 核心工程级安全设计（v1.2.0）

1. **默认 100% 只读先行 + C# 并行加速**：配套 [scripts/scan-disk.ps1](./scripts/scan-disk.ps1) 内嵌 C# `Parallel.ForEach` 并行统计引擎，提速 3~5 倍；新增 `QuickAudit` 单遍去重快扫、基于用户 SID 的精准回收站文件夹体积统计与 `-Json` 结构化输出。
2. **清晰四层分级（`L` / `M` / `G` / `H`），彻底隔离软件内置项**：把“可由 AI 回收站处理的中风险（`M`）”与“只能走软件内置清理/迁移的微信、QQ、飞书、大型游戏（`G`）”严格分离编号，杜绝批量点名时误删聊天记录。
3. **代码层确定性安全引擎 [scripts/safe-clean.ps1](./scripts/safe-clean.ps1)**（不再只靠 Prompt 软约束）：
   - **硬编码保护白名单**：代码层直接拒绝 `C:\Windows`、`Program Files`、`pagefile.sys`、聊天记录与含 `.git` 的代码仓库；
   - **PS 5.1 顶层 + 嵌套 `ReparsePoint` 栈式防穿透预检**：递归删除前自动用非穿透栈遍历所有子目录，遇联接点立即拦截；
   - **运行中进程实时拦截**：自动核查 `Get-Process`，绝不误伤正在运行的 `msedgewebview2.exe` 等组件；
   - **默认 `-Action Recycle`（`.NET SendToRecycleBin`）+ `-WhatIf` 预演**：中风险默认进回收站可一键反悔，并区分“立即释放物理空间”与“回收站占用空间”。
4. **Windows CI 自动化回归测试**：内置 [tests/test-skill.ps1](./tests/test-skill.ps1) 与 GitHub Actions (`windows-latest`)，每次提交真实创建顶层与嵌套 NTFS Junction 验证防穿透与白名单拦截。
5. **深度适配中文 Windows 生态**：覆盖 **微信 (`xwechat`) / QQ / 飞书 / WPS / 夸克 / WeGame / Steam / NVIDIA App / Python `uv-cache` / Node / VS Code** 及国内“软件搬家”符号链接场景。

---

## 快速安装与多平台配置

本项目遵循通用 `SKILL.md` 规范，脚本路径会自动基于 Skill 安装目录动态定位，支持 **Antigravity**、**Claude Code**、**Codex** 等主流 AI Agent。

### 1. 一行命令完成安装（推荐）

```powershell
git clone https://github.com/xiaolanghuo62/windows-disk-cleanup-skill.git; cd windows-disk-cleanup-skill; powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

`install.ps1` 默认会自动检测本机已存在的 AI Agent 配置目录（`~/.gemini`、`~/.claude`、`~/.codex`）并提示确认安装，**仅复制 `SKILL.md`、`scripts\scan-disk.ps1` 与 `scripts\safe-clean.ps1`，绝不触碰或覆盖无关配置**（也支持 `-Uninstall` 安全卸载本 Skill）。也可直接传参指定目标平台：

```powershell
# 指定单个或全部平台安装
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform Antigravity
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform ClaudeCode
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform Codex
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform All

# 预览将安装的路径（不写入任何文件）
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Platform All -WhatIf
```

### 2. 手动复制路径对照（备选）

| AI 平台 | 全局安装路径（推荐） | 快速复制命令（PowerShell） |
| --- | --- | --- |
| **Antigravity** | `~/.gemini/config/skills/disk-cleanup/` | `Copy-Item -Recurse .\windows-disk-cleanup-skill "$env:USERPROFILE\.gemini\config\skills\disk-cleanup"` |
| **Claude Code** | `~/.claude/skills/disk-cleanup/` | `Copy-Item -Recurse .\windows-disk-cleanup-skill "$env:USERPROFILE\.claude\skills\disk-cleanup"` |
| **Codex** | `~/.codex/skills/disk-cleanup/`（或项目 `.agents/skills/disk-cleanup/`） | `Copy-Item -Recurse .\windows-disk-cleanup-skill "$env:USERPROFILE\.codex\skills\disk-cleanup"` |

> 如安装在自定义路径，可设置环境变量 `$env:DISK_CLEANUP_SKILL_DIR = "<你的 Skill 目录>"`，脚本将优先读取该路径。

### 3. 调用方式

安装完成后，在任意新对话中直接输入自然语言或斜杠指令即可触发：

```text
/disk-cleanup
```
或直接对话：
- “帮我只读排查 C 盘空间占用，分成三类给我看，不要删任何文件。”
- “全盘扫描一下哪个盘最满，给我制定一份安全的分阶段清理计划。”
- “只读检查 D 盘的大安装包和中断的游戏下载缓存。”

---

## 工作流示意

```text
1. 全盘快览 (-DriveLetter All -Mode Overview)
        │  耗时 < 2s，获取各盘容量、占用率与 pagefile.sys 分布
        ▼
2. 按阈值渐进下钻 (仅深扫用户指定盘或占用 ≥ 80% / 可用 < 30 GB 的盘符)
        │  C 盘跑 DeepUser，数据/游戏盘跑 Installers，避免全盘暴力遍历卡顿
        ▼
3. 依赖核验 + 三类分级报告 (-Mode VerifyRefs)
        │  自动检测符号链接、运行进程、环境变量与数据库服务，输出三类风险表格
        ▼
4. 人工逐项授权 (用户明确指定编号，如 "清理 L1~L8，M1 移入回收站")
        │  有 "删除 vs 跨盘迁移" 歧义时先二次确认，绝不擅自做主
        ▼
5. 分级清理与空间验收
        └─ 低风险精准清空 / 中风险默认进回收站 → 输出清理明细表与前后空间对比
```

---

## 效果预览

以下为脱敏示例环境的单次清理验收对比（完整三类分级扫描表格与清理明细请查看 **[examples/sample-report.md](./examples/sample-report.md)**）：

| 盘符 | 清理前可用 | 清理后可用 | 本次净释放 | 占用率变化 |
| --- | --- | --- | --- | --- |
| **C 盘（系统盘）** | 16.20 GB | **24.53 GB** | **+8.33 GB** | 86.5% → **79.6%** |
| **D 盘（数据/游戏盘）** | 87.50 GB | **170.45 GB** | **+82.95 GB** | 82.5% → **65.9%** |
| **E 盘（归档盘）** | 181.60 GB | **181.60 GB** | +0.00 GB | 39.5% → **39.5%** |
| **全盘合计** | 285.30 GB | **376.58 GB** | **+91.28 GB** | 各盘均回归健康区间 |

---

## 目录结构

```text
windows-disk-cleanup-skill/
├── SKILL.md                   # Skill 核心指令（YAML Frontmatter、L/M/G/H 分层与安全红线）
├── install.ps1                # 一键多平台安装/卸载脚本（自动检测、-Platform、-WhatIf、-Uninstall）
├── scripts/
│   ├── scan-disk.ps1          # 100% 纯只读并行扫描脚本（C# Parallel + SID 回收站统计 + QuickAudit）
│   └── safe-clean.ps1         # 代码层安全清理引擎（硬编码白名单 + 嵌套 ReparsePoint 预检 + 回收站默认）
├── tests/
│   └── test-skill.ps1         # 端到端回归测试（AST 校验 + 真实 NTFS Junction 防穿透 + 零覆盖安装测试）
├── examples/
│   └── sample-report.md       # 完全脱敏的 L/M/G/H 分层与双栏空间验收示例报告
├── .github/
│   ├── workflows/ci.yml       # Windows GitHub Actions 自动回归 CI
│   └── ISSUE_TEMPLATE/        # 中英双语缓存规则共建与 Bug 反馈模板
├── README.md                  # 中文说明文档
├── README_EN.md               # 英文说明文档
├── LICENSE                    # MIT 开源协议
└── .gitignore                 # Git 忽略规则
```

---

## 安全与免责声明

- 本项目基于 **[MIT License](./LICENSE)** 开源，按“现状（AS IS）”提供，不附带任何明示或暗示的担保。
- 尽管本项目在脚本与指令层面设计了只读先行、三类分级、嵌套 `ReparsePoint` 预检、运行进程核验与回收站可逆删除等多重保护机制，**磁盘清理本质上属于高敏感系统操作，执行任何删除命令前必须由用户本人逐项核对路径与内容**。
- 在清理重要目录前，建议对个人文档、代码仓库与聊天记录做好独立备份。因用户绕过人工确认流程、自行修改脚本或误操作导致的任何数据丢失或系统异常，项目作者不承担相应责任。
