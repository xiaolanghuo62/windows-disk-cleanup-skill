---
name: disk-cleanup
description: >-
  扫描本机 Windows 各盘符的磁盘空间占用，定位大文件、软件冗余缓存、旧安装包、中断的游戏下载缓存与系统更新残留，输出按风险分级的清单并制定及执行安全的分阶段清理或跨盘迁移方案。当用户要求排查磁盘占用、清理 C 盘/其他盘符或制定电脑存储瘦身计划时触发。不用于日常软件开发中的项目代码删除、Git 清理、构建产物操作或单个业务文件的常规增删改。
---

# Windows 磁盘空间排查与安全清理（disk-cleanup v1.2.0）

## 1. 目标与适用系统

- **适用环境**：Windows 10 / 11，Shell 为 **Windows PowerShell 5.1+**（兼容单盘及多盘符环境，如 `C:` 系统盘及 `D:`/`E:`/`F:` 数据与游戏盘）。
- **兼容平台**：遵循通用 `SKILL.md` 规范，兼容 **Antigravity**、**Claude Code**、**Codex** 等支持 Skill / Agent 指令的 AI 助手。
- **核心目标**：在不破坏系统稳定性、硬件驱动、已安装软件和个人数据的前提下，通过**“只读快扫 → 四类清晰分层（L/M/G/H）→ 依赖核验 → 授权后由确定性脚本安全执行”**的标准化流程，高效释放存储空间。
- **配套确定性脚本**：
  - [scan-disk.ps1](./scripts/scan-disk.ps1)：100% 纯只读扫描脚本，内嵌 C# `Parallel.ForEach` 并行引擎（提速 3~5 倍）、自动跳过 `ReparsePoint` 符号链接、按当前用户 SID 精准统计回收站文件夹体积，支持 `QuickAudit` 去重单遍扫描与 `-Json` 输出。
  - [safe-clean.ps1](./scripts/safe-clean.ps1)：代码层强制安全清理引擎，内置硬编码白名单拒绝器、顶层+嵌套 `ReparsePoint` 栈式预检、运行中进程拦截、默认 `-Action Recycle`（`.NET SendToRecycleBin` 可逆）与 `-WhatIf` 干跑预演。

---

## 2. 标准扫描流程与检查清单

### 2.1 执行只读扫描（动态路径定位 + 并行渐进扫描 + 权限降级）

> **跨目录与跨平台路径定位约定**：无论当前工作区位于哪个目录，调用脚本时**必须优先基于当前 `SKILL.md` 所在目录动态定位 `scripts\scan-disk.ps1` 与 `scripts\safe-clean.ps1` 的绝对路径**；若运行环境未自动提供 Skill 根目录变量，按 `$env:DISK_CLEANUP_SKILL_DIR` 或各平台默认安装路径兜底，**禁止**直接使用依赖工作目录的 `.\scripts\...` 相对路径。

**默认扫描节奏（渐进去重，通常 10 秒内完成）**：
1. **第一步（全盘快览）**：先运行 `-DriveLetter All -Mode Overview` 获取所有盘符容量、占用率、虚拟内存分布与精准回收站体积。
2. **第二步（按需下钻）**：仅对**用户指定盘符**或**空间告急盘符**（占用率 ≥ 80% 或可用 < 30 GB）运行：
   - 系统盘 `C:` 优先运行 `-DriveLetter C -Mode QuickAudit`（单遍去重，合并用户目录、热点缓存、嵌套 `ReparsePoint` 预警与引用核验，避免重复扫 `C:\Users` 和耗时遍历 `WinSxS`）；
   - 数据/游戏盘运行 `-Mode Overview` 与 `-Mode Installers -MinSizeMB 100`。
3. **第三步（引用核验）**：如清理非系统盘疑似旧软件目录，先运行 `-Mode VerifyRefs` 核对 `JAVA_HOME`、`PATH`、运行中进程与活跃数据库服务。

```powershell
# 动态定位 Skill 根目录（兼容环境变量、Antigravity / Claude Code / Codex 与工作区安装）
$SkillDirs = @(
    $env:DISK_CLEANUP_SKILL_DIR,
    (Join-Path $env:USERPROFILE ".gemini\config\skills\disk-cleanup"),
    (Join-Path $env:USERPROFILE ".claude\skills\disk-cleanup"),
    (Join-Path $env:USERPROFILE ".codex\skills\disk-cleanup"),
    (Join-Path (Get-Location).Path ".agents\skills\disk-cleanup"),
    (Get-Location).Path
)
$SkillRoot = $SkillDirs | Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path $_ "scripts\scan-disk.ps1")) } | Select-Object -First 1
if (-not $SkillRoot) { throw "未找到 disk-cleanup Skill 目录，请确认安装路径或设置 DISK_CLEANUP_SKILL_DIR。" }

$ScanScript  = Join-Path $SkillRoot "scripts\scan-disk.ps1"
$CleanScript = Join-Path $SkillRoot "scripts\safe-clean.ps1"

# 1. 全盘快览（< 2 秒，含基于用户 SID 的精准回收站统计）
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter All -Mode Overview

# 2. C 盘单遍去重深度快扫（推荐默认，支持加 -Json 供机器解析）
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter C -Mode QuickAudit

# 3. 数据/游戏盘大安装包与游戏下载缓存排查（按需替换盘符）
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter D -Mode Installers -MinSizeMB 100

# 4. 清理前环境变量、运行进程与数据库服务核验
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter D -Mode VerifyRefs
```

**权限降级规则**：
- 涉及管理员权限保护的系统目录（如 `C:\Windows\SoftwareDistribution\Download`、`*\DeliveryOptimization\Cache`、`C:\Windows\Temp`、`C:\Windows\WinSxS` 等），若当前终端为非管理员权限并触发拒绝访问，**必须立即跳过受限文件，严禁反复重试或绕过权限**；在报告中引导用户通过 **Windows 设置 → 系统 → 存储 → 临时文件** 由系统自身安全完成。

### 2.2 标准扫描清单（常见高频路径 + 通用排查规则）

#### A. 国内 Windows 高频软件缓存路径
- **显卡驱动与着色器**：`C:\ProgramData\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts`（历史 OTA 安装包）、`C:\ProgramData\NVIDIA Corporation\Downloader`、`%LOCALAPPDATA%\NVIDIA\DXCache`（DirectX 着色器缓存）及 AMD/Intel 着色器缓存。
- **主流浏览器**：Edge（`%LOCALAPPDATA%\Microsoft\Edge\User Data\Default\Cache`、`Code Cache`）、Chrome（`%LOCALAPPDATA%\Google\Chrome\User Data\Default\Cache`）、夸克（`%LOCALAPPDATA%\Quark\User Data`）。
- **即时通讯与办公软件（归入 `G` 类指引，走软件内置管理）**：新版微信（`%APPDATA%\Tencent\xwechat`）、QQ（`Documents\Tencent Files`、`%APPDATA%\Tencent\QQ`）、飞书（`%APPDATA%\LarkShell`）；WPS 多年未动的历史插件池（`%APPDATA%\Kingsoft\wps\addons\pool`）归入 `M` 类。
- **游戏平台下载缓存**：WeGame（`*\WeGameApps\downloading\*`、`*\WeGameApps\rail_apps\*\tiny_cache`）、Steam（`*\SteamLibrary\steamapps\downloading\*`、`shadercache`）。
- **常见创作 / 直播 / 影音类桌面软件缓存示例**：Electron/CEF 客户端常在 `%APPDATA%` 或 `%LOCALAPPDATA%` 堆积数百 MB 至数 GB 网页缓存、更新安装包与日志（如 `gecko_cache`、`app_shell_cache_*`、`Service Worker`、`Cache`），清理时仅删缓存子目录，保留账号与工程配置。

#### B. 开发工具与包管理器缓存
- **Python / Node / Java 包管理器**：Python `uv-cache`（`%LOCALAPPDATA%\uv\cache` 及各工具内嵌 `uv-cache`）、`pip`（`%LOCALAPPDATA%\pip\Cache`）、npm/Node 缓存（`%LOCALAPPDATA%\npm-cache`、`node_cache`）、pnpm store、Maven（`~/.m2`）、Gradle（`~/.gradle/caches`）。
- **IDE 与 AI 工具临时文件**：VS Code 崩溃转储（`%APPDATA%\Code\Crashpad`）、各类 AI 编程助手的 `.tmp` / updater 临时缓存（**切勿误删会话记录、配置与运行环境**）。

#### C. 通用大文件、旧安装包与冗余工具排查规则
- **大体积安装包与双份归档**：全盘排查 ≥ 100 MB 且后缀为 `.exe`/`.msi`/`.zip`/`.rar`/`.7z`/`.iso` 的文件，重点识别“压缩包与解压后的安装目录同时保留”、已解压可运行软件/游戏旁残留的原压缩包，以及软件已装妥后留下的离线部署包。
- **陈年孤立软件与重复程序副本**：排查超过 6 个月未修改、在注册表 `Uninstall` 中已无活跃项且无快捷方式/进程指向的旧软件目录，以及 `%LOCALAPPDATA%\Programs` 下与当前运行路径重复的旧版副本。
- **大型游戏空间平衡**：归入 `G` 类指引——对比各盘空闲空间，优先建议通过 Steam（`属性 → 已安装文件 → 移动安装文件夹`）无损迁移；若用户明确卸载 Steam 游戏，须同步核对并移除对应 `appmanifest_<AppID>.acf` 防止下次启动自动重下。

#### D. 系统临时与升级残留
- 用户临时目录：`%LOCALAPPDATA%\Temp`（清理时必须加 `-KeepParent` 逐项检测，隔离含嵌套符号链接的子目录）。
- Windows 临时与更新目录：`C:\Windows\Temp`、`C:\Windows\SoftwareDistribution\Download`、`C:\Windows\Logs`（遵循 2.1 权限降级规则）。
- 跨盘升级与分发残留：各盘符根目录 `\$WINDOWS.~TMP`、`\DeliveryOptimization\Cache`、各盘 `$RECYCLE.BIN`。
- 历史系统迁移/备份包（归入 `M` 类需确认）：排查非 `C:\Recovery` 路径、普通存档属性且多年未改动的 `.ppkg`/`.wim`/`.esd` 大文件。

---

## 3. 硬性安全红线与代码层执行规范（不可跳过）

1. **只读先行原则**：第一步**只能**执行只读扫描与依赖核查，**严禁**在未获得用户明确批准前删除、移动、重命名或修改任何文件。
2. **强制清晰分层输出（`L` / `M` / `G` / `H`）**：每次排查后必须输出带**精确路径、体积估算、最后活跃时间与风险说明**的 Markdown 表格，并严格把“AI 可直接执行项”与“软件内置操作项”隔离编号，防止用户批量点名时误伤：
   - **🟢 低风险（`L` 编号：明显可清理）**：临时文件、旧安装包、中断下载缓存、纯应用缓存/日志。授权后走 `safe-clean.ps1 -Action Delete`。
   - **🟡 中风险（`M` 编号：需确认，AI 可安全回收）**：老旧孤立软件目录、双份安装包、陈年插件池、旧备份归档。授权后**默认走 `safe-clean.ps1 -Action Recycle`（`.NET SendToRecycleBin` 移入回收站，可一键反悔）**。
   - **🔵 软件内置 / 迁移指引（`G` 编号：Guided，禁止 AI 直接删目录）**：微信 `xwechat`、QQ `Tencent Files`、飞书 `LarkShell`、大型端游无损迁移、含 `.git` 的个人工作项目。**绝不混入 `M` 编号**，仅提供内置清理菜单或跨盘迁移指引。
   - **🔴 高风险（`H`：白名单严禁触碰）**：系统核心、硬件驱动、虚拟内存、运行中数据库、活跃进程目录与 `ReparsePoint` 搬家链接。
3. **强制通过 `scripts\safe-clean.ps1` 执行清理（禁止手写裸 `Remove-Item -Recurse`）**：
   - `safe-clean.ps1` 在代码层强制执行：硬编码白名单拒绝、顶层+嵌套 `ReparsePoint` 栈式预检、运行中进程路径拦截、以及 `.git` 代码仓库保护，彻底消除 AI 现场拼命令漏写安全检查的风险。
   - 支持 `-WhatIf` 干跑预演；清理 `Temp`/`Cache` 等容器目录时必须传 `-KeepParent`，既保留父目录又能对每个子目录独立触发嵌套 `ReparsePoint` 拦截。

```powershell
# 示例 1：中风险 M 项默认进回收站（支持一次传多路径，先可加 -WhatIf 预演）
& $CleanScript -Paths @("C:\Users\DemoUser\AppData\Roaming\OldApp") -Action Recycle

# 示例 2：低风险 L 项清空安全子项并保留父目录（自动跳过锁文件与含嵌套符号链接的子目录）
& $CleanScript -Paths @("$env:LOCALAPPDATA\Temp") -Action Delete -KeepParent

# 示例 3：低风险明确废弃目录批量彻底删除（支持加 -Json 输出结构化结果）
& $CleanScript -Paths @("D:\WeGameApps\downloading\2000001", "D:\$WINDOWS.~TMP") -Action Delete
```

4. **明确授权与二次确认**：必须等待用户明确指定允许清理的编号（如“清理 L1~L5，将 M1 移入回收站”）；遇到“无损迁移 vs 彻底删除”存在歧义的大文件或游戏，必须先向用户二次确认。
5. **优雅处理锁文件与权限**：遇到被进程占用或系统权限受限的文件，必须跳过并如实记录在结果报告中；**严禁**反复重试、强行结束未知系统进程或绕过系统权限控制。

---

## 4. 保护白名单（代码层 + 规则层双重锁定）

以下目录和文件类型默认由 `safe-clean.ps1` 硬编码拒绝且列入规则白名单，严禁直接删除：

- **Windows 系统核心与组件**：`C:\Windows`（除明确允许的 `Temp`/`Logs`/`SoftwareDistribution\Download` 缓存叶目录外，严禁触碰 `WinSxS`、`DriverStore`、`Installer`）、`C:\ProgramData\Microsoft`、`C:\ProgramData\Package Cache`、`WindowsApps`、`WpSystem`、`System Volume Information`、`Recovery`。
- **硬件驱动与 OEM 备份**：`C:\ProgramData\NVIDIA\NGX`、主板/笔记本厂商硬件控制服务目录、出厂驱动备份目录（如 `eSupport\eDriver`）。
- **虚拟内存与运行中服务**：所有盘符根目录的 `pagefile.sys`、`hiberfil.sys`、`swapfile.sys`，以及处于 `Running` 状态的数据库/容器/系统服务目录（`MSSQL*`、`MySQL`、`PostgreSQL`、WSL/Docker 虚拟磁盘）。
- **已安装程序与搬家链接本体**：`C:\Program Files`、`C:\Program Files (x86)`、正在运行的 `%LOCALAPPDATA%\Programs`、任何检测出活跃进程或 `ReparsePoint` 指向的目录。
- **个人资产与聊天记录**：用户根目录（`Desktop`/`Documents`/`Downloads`/`AppData` 整目录）、含 `.git` 的代码仓库、微信/QQ 聊天记录及附件目录（`Tencent Files`、`WeChat Files`、`xwechat_files`、`微信聊天文件`）、`xwechat` 与 `LarkShell` 根目录。

---

## 5. 清理后输出格式（区分物理释放与回收站占用）

`safe-clean.ps1` 已自动以独立标量记录清理前后的磁盘空间，清理完成后必须按以下结构汇报，**明确区分“立即释放物理空间”与“移入回收站（清空回收站后释放）”**：

1. **核心摘要**：一句话给出本次**立即释放物理空间（GB）**、**移入回收站大小（GB）**、目标盘符可用空间变化以及防穿透拦截 / 跳过提示。
2. **本次清理明细表**：

| 编号 / 清理项 | 处理方式 | 清理前 | 清理后 | 移出/释放大小 | 备注 |
| --- | --- | --- | --- | --- | --- |
| `<路径或项目名>` | 彻底清空 / **移入回收站** | `X.XX GB` | `0.0 MB` | **`X.XX GB`** | 已清空 / 可一键还原 / 防穿透拦截 `[子目录]` |

3. **磁盘当前状态汇总表**：

| 盘符 | 清理前可用 | 清理后可用 | 立即释放物理空间 | 已移入回收站（清空后可再释放） | 当前占用率 |
| --- | --- | --- | --- | --- | --- |
| `<盘符>` | `XX.XX GB` | **`XX.XX GB`** | **`+XX.XX GB`** | `X.XX GB` | `XX.X%` |
