**语言 / Language**：**简体中文** | [English](./README_EN.md)

# Windows Disk Cleanup Skill

> **专为中文 Windows 生态打造的 AI 安全磁盘清理 Skill** — 先只读盘点、三类风险分级、四重防误删核验，再由你拍板释放上百 GB 空间。

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](./LICENSE)
[![Version: v1.1.0](https://img.shields.io/badge/Version-v1.1.0-0ea5e9.svg)](#)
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

### 核心工程级安全设计

1. **默认 100% 只读先行**：配套 [scripts/scan-disk.ps1](./scripts/scan-disk.ps1) 不含任何删除/修改逻辑；未获用户明确授权前，AI 严禁改动任何文件。
2. **强制三类风险分级**：所有扫描结果统一划分为 **低风险（明显可清理）** / **中风险（需人工确认）** / **高风险（保护白名单）**，并附精确路径、体积与最后活跃时间。
3. **删前 4 项硬核防误删核验**：
   - **PS 5.1 顶层 + 嵌套 `ReparsePoint` 栈式防穿透预检**：递归删除前用非穿透栈遍历检查所有子目录，遇到符号链接/联接点立即中断保护。
   - **运行中进程检测**：删除任何疑似“旧软件副本”前核对 `Get-Process` 路径，防止误伤正在运行的组件（如 `msedgewebview2.exe`）。
   - **注册表 / 环境变量 / 快捷方式核验**：清理游戏下载缓存前跨盘确认本体与注册表位置；清理开发目录前核对 `JAVA_HOME`、`PATH` 与 `.lnk` 快捷方式。
   - **权限降级与锁文件礼貌跳过**：非管理员终端遇到系统受限目录立即跳过并引导使用 Windows 设置清理，严禁反复重试或绕过权限。
4. **分级执行与可逆保护**：低风险纯缓存精准清空并保留父目录；**中风险目录或用户存疑的大文件默认通过 `.NET SendToRecycleBin` 移入回收站**，留足反悔余地。
5. **深度适配中文 Windows 生态**：内置对 **微信 (`xwechat`) / QQ / 飞书 / WPS / 夸克 / WeGame / Steam / NVIDIA App / Python `uv-cache` / Node / VS Code** 及国内“软件搬家”符号链接场景的专项规则。

---

## 快速安装与多平台配置

本项目遵循通用 `SKILL.md` 规范，脚本路径会自动基于 Skill 安装目录动态定位，支持 **Antigravity**、**Claude Code**、**Codex** 等主流 AI Agent。

### 1. 一行命令完成安装（推荐）

```powershell
git clone https://github.com/xiaolanghuo62/windows-disk-cleanup-skill.git; cd windows-disk-cleanup-skill; powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

`install.ps1` 默认会自动检测本机已存在的 AI Agent 配置目录（`~/.gemini`、`~/.claude`、`~/.codex`）并提示确认安装，**仅复制 `SKILL.md` 与 `scripts\scan-disk.ps1`，绝不触碰或覆盖无关配置**。也可直接传参指定目标平台：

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
├── SKILL.md                   # Skill 核心指令（含 YAML Frontmatter、扫描清单与安全红线）
├── install.ps1                # 一键多平台安装脚本（支持自动检测与指定平台安装）
├── scripts/
│   └── scan-disk.ps1          # 100% 纯只读 PowerShell 扫描脚本（跳过 ReparsePoint）
├── examples/
│   └── sample-report.md       # 完全脱敏的三类分级与清理验收示例报告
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
