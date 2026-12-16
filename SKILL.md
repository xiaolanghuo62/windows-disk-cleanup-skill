---
name: disk-cleanup
description: >-
  扫描本机 Windows 各盘符的磁盘空间占用，定位大文件、软件冗余缓存、旧安装包、中断的游戏下载缓存与系统更新残留，输出按风险分级的清单并制定及执行安全的分阶段清理或跨盘迁移方案。当用户要求排查磁盘占用、清理 C 盘/其他盘符或制定电脑存储瘦身计划时触发。不用于日常软件开发中的项目代码删除、Git 清理、构建产物操作或单个业务文件的常规增删改。
---

# Windows 磁盘空间排查与安全清理（disk-cleanup）

## 1. 目标与适用系统

- **适用环境**：Windows 10 / 11，Shell 为 **Windows PowerShell 5.1+**（兼容单盘及多盘符环境，如 `C:` 系统盘及 `D:`/`E:`/`F:` 数据与游戏盘）。
- **兼容平台**：遵循通用 `SKILL.md` 规范，兼容 **Antigravity**、**Claude Code**、**Codex** 等支持 Skill / Agent 指令的 AI 助手。
- **核心目标**：在不破坏系统稳定性、硬件驱动、已安装软件和个人数据的前提下，通过**“只读扫描 → 三类分级 → 依赖核验 → 分阶段授权清理 / 无损迁移”**的标准化流程，安全释放本机存储空间。
- **配套只读脚本**：[scan-disk.ps1](./scripts/scan-disk.ps1)（100% 纯只读脚本，内置 C# 快速体积统计与文件查找，自动跳过 `ReparsePoint` 符号链接，避免跨盘重复计数或死循环）。

---

## 2. 标准扫描流程与检查清单

### 2.1 执行只读扫描（动态路径定位 + 按盘符渐进扫描 + 权限降级）

> **跨目录与跨平台路径定位约定**：无论当前工作区位于哪个目录，调用扫描脚本时**必须优先基于当前 `SKILL.md` 所在目录动态定位 `scripts/scan-disk.ps1` 的绝对路径**；若运行环境未自动提供 Skill 根目录变量，则按环境变量 `DISK_CLEANUP_SKILL_DIR` 或各平台默认安装目录兜底查找，**禁止**直接使用依赖当前工作目录的 `.\scripts\...` 相对路径。

**默认扫描节奏（渐进式，避免全盘深度遍历耗时过长）**：
1. **第一步（全盘快览）**：先运行 `-DriveLetter All -Mode Overview` 获取本机所有盘符的总容量、已用/剩余空间及虚拟内存分布。
2. **第二步（按需深扫）**：仅针对**用户明确指定的盘符**，或**空间告急的盘符**（如占用率 ≥ 80% 或可用空间 < 30 GB），再依次执行单盘 `Overview`、`DeepUser`（系统盘用户目录与缓存热点）或 `Installers`（大体积安装包与游戏下载缓存）。
3. **第三步（清理前核验）**：在确定候选清理项后、执行清理前，对目标盘运行 `VerifyRefs` 检查环境变量、运行中进程与活跃服务。

```powershell
# 动态定位 scan-disk.ps1（优先读取环境变量，其次自动兼容 Antigravity / Claude Code / Codex 与工作区路径）
$Candidates = @(
    $(if ($env:DISK_CLEANUP_SKILL_DIR) { Join-Path $env:DISK_CLEANUP_SKILL_DIR "scripts\scan-disk.ps1" }),
    (Join-Path $env:USERPROFILE ".gemini\config\skills\disk-cleanup\scripts\scan-disk.ps1"),
    (Join-Path $env:USERPROFILE ".claude\skills\disk-cleanup\scripts\scan-disk.ps1"),
    (Join-Path $env:USERPROFILE ".codex\skills\disk-cleanup\scripts\scan-disk.ps1"),
    (Join-Path (Get-Location).Path ".agents\skills\disk-cleanup\scripts\scan-disk.ps1"),
    (Join-Path (Get-Location).Path "scripts\scan-disk.ps1")
)
$ScanScript = $Candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $ScanScript) { throw "未找到 scan-disk.ps1，请确认 Skill 安装路径或设置 DISK_CLEANUP_SKILL_DIR 环境变量。" }

# 1. 全盘快览（必先执行，耗时极短）
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter All -Mode Overview

# 2. 目标盘一级目录与隐藏系统文件排查（按需替换盘符）
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter C -Mode Overview

# 3. C 盘深度排查（仅对系统盘或用户要求深扫时执行）
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter C -Mode DeepUser

# 4. 目标盘大安装包、压缩包与游戏下载缓存排查（按需替换盘符）
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter D -Mode Installers -MinSizeMB 100

# 5. 清理前依赖、运行进程与数据库服务核验
powershell -NoProfile -ExecutionPolicy Bypass -File $ScanScript -DriveLetter D -Mode VerifyRefs
```

**权限降级规则**：
- 涉及管理员权限保护的系统目录（如 `C:\Windows\SoftwareDistribution\Download`、`*\DeliveryOptimization\Cache`、`C:\Windows\Temp`、`C:\Windows\WinSxS` 等），若当前终端为非管理员权限并触发拒绝访问，**必须立即跳过受限文件，严禁反复重试或尝试绕过权限**；在报告中引导用户通过 **Windows 设置 → 系统 → 存储 → 临时文件**（勾选“传递优化文件 / Windows 更新清理”）由系统自身安全完成。

### 2.2 标准扫描清单（常见高频路径 + 通用排查规则）

#### A. 国内 Windows 高频软件缓存路径
- **显卡驱动与着色器**：`C:\ProgramData\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts`（驱动与客户端 OTA 历史包）、`C:\ProgramData\NVIDIA Corporation\Downloader`、`%LOCALAPPDATA%\NVIDIA\DXCache`（DirectX 着色器缓存）及 AMD/Intel 对应着色器缓存。
- **主流浏览器**：Edge（`%LOCALAPPDATA%\Microsoft\Edge\User Data\Default\Cache`、`Code Cache`）、Chrome（`%LOCALAPPDATA%\Google\Chrome\User Data\Default\Cache`）、夸克（`%LOCALAPPDATA%\Quark\User Data`）。
- **即时通讯与办公软件（优先走软件内置“存储空间 / 清理缓存”）**：新版微信（`%APPDATA%\Tencent\xwechat`）、QQ（`Documents\Tencent Files`、`%APPDATA%\Tencent\QQ`）、飞书（`%APPDATA%\LarkShell`）、WPS 历史插件池（`%APPDATA%\Kingsoft\wps\addons\pool`）。
- **游戏平台下载缓存**：WeGame（`*\WeGameApps\downloading\*`、`*\WeGameApps\rail_apps\*\tiny_cache`）、Steam（`*\SteamLibrary\steamapps\downloading\*`、`shadercache`）。
- **常见创作 / 直播 / 影音类桌面软件缓存示例**：基于 Electron/CEF 的客户端常在 `%APPDATA%` 或 `%LOCALAPPDATA%` 堆积数百 MB 至数 GB 的网页缓存、更新安装包与日志（例如直播类软件的 `gecko_cache` / `app_shell_cache_*`、影音客户端的 `Cache`、3D/室内设计客户端的 `Service Worker` 与 `Cache` 等），清理时仅删缓存子目录，保留账号与工程配置。

#### B. 开发工具与包管理器缓存
- **Python / Node / Java 包管理器**：Python `uv-cache`（`%LOCALAPPDATA%\uv\cache` 及各工具内嵌 `uv-cache`）、`pip`（`%LOCALAPPDATA%\pip\Cache`）、npm/Node 缓存（`%LOCALAPPDATA%\npm-cache`、`node_cache`）、pnpm store、Maven（`~/.m2`）、Gradle（`~/.gradle/caches`）。
- **IDE 与 AI 工具临时文件**：VS Code 崩溃转储（`%APPDATA%\Code\Crashpad`）、各类 AI 编程助手的临时目录（如 `.tmp` / updater 缓存，**切勿误删会话记录、配置与运行环境**）。

#### C. 通用大文件、旧安装包与冗余工具排查规则
- **大体积安装包与双份归档**：全盘排查 ≥ 100 MB 且后缀为 `.exe`/`.msi`/`.zip`/`.rar`/`.7z`/`.iso` 的文件，重点识别“压缩包与解压后的安装目录同时保留”、已解压可运行软件/游戏旁残留的原压缩包，以及软件已装妥后留下的离线部署包（如 Office 离线部署包、大型 IDE 安装包、JDK 安装包）。
- **陈年孤立软件与重复程序副本**：排查超过 6 个月未修改、在注册表 `Uninstall` 中已无活跃项且无快捷方式/进程指向的旧软件目录，以及 `%LOCALAPPDATA%\Programs` 下与当前运行路径重复的旧版程序副本；同时留意第三方软件残留的遥测上传缓存或非活跃 WebView2 缓存。
- **大型游戏空间平衡**：对比各盘空闲空间，若单盘拥挤而他盘充裕，优先建议通过 Steam（`属性 → 已安装文件 → 移动安装文件夹`）无损迁移；若用户明确要求卸载 Steam 游戏，须同步核对并移除对应的 `appmanifest_<AppID>.acf` 防止下次启动自动重下。

#### D. 系统临时与升级残留
- 用户临时目录：`%LOCALAPPDATA%\Temp`（临时快照与自动更新残留）。
- Windows 临时与更新目录：`C:\Windows\Temp`、`C:\Windows\SoftwareDistribution\Download`、`C:\Windows\Logs`（遵循 2.1 权限降级规则）。
- 跨盘升级与分发残留：各盘符根目录 `\$WINDOWS.~TMP`（功能更新 ESD/CAB 暂存）、`\DeliveryOptimization\Cache`（传递优化缓存）、各盘 `$RECYCLE.BIN`（回收站）。
- 历史系统迁移/备份包（归入中风险需确认）：排查位于非 `C:\Recovery` 路径、普通存档属性且多年未改动的 `.ppkg`/`.wim`/`.esd` 大文件。

---

## 3. 硬性安全红线（不可跳过）

1. **只读先行原则**：第一步**只能**执行只读扫描与依赖核查，**严禁**在未获得用户明确批准前删除、移动、重命名或修改任何文件。
2. **强制三类分级输出**：每次排查后，必须将结果清晰划分为以下三类，并以 Markdown 表格呈现**精确路径、体积估算、最后活跃时间与风险说明**：
   - **低风险（第一类：明显可清理）**：临时文件、旧安装包、中断下载缓存、纯应用缓存/日志、回收站。
   - **中风险（第二类：需要确认）**：个人文件、桌面大文件、聊天记录、AI 工具运行时、老旧软件目录、大型游戏与迁移候选。
   - **高风险（第三类：千万不能删除）**：系统核心、硬件驱动、虚拟内存、运行中数据库与活跃软件本体。
3. **清理前必须执行 4 项防误删核验**：
   - **顶层与嵌套符号链接检测（ReparsePoint）**：PowerShell 5.1 的 `Remove-Item -Recurse` 存在误穿透嵌套联接点/符号链接的风险。删除任何目录前，**必须同时检查目标本身及其所有子目录**是否带有 `FileAttributes.ReparsePoint`；一旦发现任何符号链接或嵌套联接点（如第三方管家“软件搬家”链接、Steam 跨盘链接），必须中断对该目录的递归删除并逐项跳过保护。
   - **运行进程检测**：删除任何疑似“旧软件副本”前，必须通过 `Get-Process` 核查是否有活跃进程正从该路径运行（例如某非系统盘下的 `Microsoft Edge` 目录可能正在承载系统级 `msedgewebview2.exe` 运行时）。
   - **注册表、环境变量与快捷方式核验**：清理游戏下载缓存前必须跨盘确认游戏本体和注册表安装位置；清理开发目录前必须核对 `JAVA_HOME`、`PATH` 与桌面/开始菜单 `.lnk` 快捷方式指向。
   - **混装目录防误伤**：自定义的浏览器下载目录可能直接安装有软件本体（VS Code、Git、Node、设计软件等）或工作项目，**绝对禁止整目录删除**，必须逐项精确到具体安装包或纯缓存子目录。
4. **明确授权与分级删除策略**：
   - **严格等待授权**：必须等待用户明确指定允许清理的类别或具体项目编号（如“清理第一类”、“清理 A1~A8”），才能执行删除；对于“无损迁移 vs 彻底删除”存在歧义的大文件或游戏，必须先向用户二次确认。
   - **低风险纯缓存/临时文件**：通过上述核验后可使用彻底删除（`Remove-Item`），清空内容并保留父级缓存根目录。
   - **中风险目录或用户存疑的大文件**：**默认优先调用 .NET `SendToRecycleBin` 移入回收站**（便于误删后一键还原），或在执行前明确询问用户是否彻底删除（若单个文件/目录过大超出回收站配额，需先告知用户再确认彻底删除）。

```powershell
# 递归删除前的顶层+嵌套 ReparsePoint 安全预检（不穿透符号链接，返回 $true 则禁止直接 Remove-Item -Recurse）
function Test-HasReparsePoint([string]$TargetPath) {
    $root = Get-Item -LiteralPath $TargetPath -Force -ErrorAction SilentlyContinue
    if (-not $root) { return $false }
    if (($root.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $true }
    if (-not $root.PSIsContainer) { return $false }
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push($root.FullName)
    while ($stack.Count -gt 0) {
        $curr = $stack.Pop()
        try {
            foreach ($sub in ([IO.DirectoryInfo]$curr).EnumerateDirectories()) {
                if (($sub.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return $true }
                $stack.Push($sub.FullName)
            }
        } catch {}
    }
    return $false
}

# 中风险文件/目录默认安全移入回收站（可逆）
Add-Type -AssemblyName Microsoft.VisualBasic
# 文件：[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'OnlyErrorDialogs', 'SendToRecycleBin')
# 目录：[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($path, 'OnlyErrorDialogs', 'SendToRecycleBin')
```

5. **优雅处理锁文件与权限**：遇到被进程占用或系统权限受限的文件，必须跳过并如实记录在结果报告中；**严禁**反复重试、强行结束未知系统进程或绕过系统权限控制。

---

## 4. 保护白名单（严禁触碰）

以下目录和文件类型默认列入保护白名单，任何清理操作均不得直接删除：

- **Windows 系统核心与组件**：`C:\Windows`（严禁手动删 `WinSxS`、`System32\DriverStore`、`Installer`）、`C:\ProgramData\Microsoft`、`C:\ProgramData\Package Cache`、`C:\Program Files\WindowsApps`、各盘 `WindowsApps`、`WpSystem`、`System Volume Information`、`Recovery`。
- **硬件驱动与 OEM 备份**：`C:\ProgramData\NVIDIA\NGX`、主板/笔记本厂商硬件控制服务目录、出厂驱动备份目录（如 `eSupport\eDriver`）及各类外设驱动控制中心。
- **虚拟内存与运行中服务**：所有盘符根目录的 `pagefile.sys`、`hiberfil.sys`、`swapfile.sys`，以及处于 `Running` 状态的数据库/容器/系统服务目录（如 `MSSQL*`、`MySQL`、`PostgreSQL`、WSL/Docker 虚拟磁盘）。
- **已安装程序本体**：`C:\Program Files`、`C:\Program Files (x86)`、正在运行的 `%LOCALAPPDATA%\Programs` 及第三方管家“软件搬家”符号链接目标本体（如需卸载须引导用户走“设置 → 应用”或游戏平台客户端）。
- **个人资产与开发工作区**：`Documents`（个人文档）、`Desktop`（桌面文件与活跃项目）、含 `.git` 的代码仓库（尤其是存在未提交改动的工作区）、微信/QQ 聊天记录及附件目录（`xwechat_files`、`Tencent Files`、`微信聊天文件`）、个人照片/视频/设计工程及软件配置文件。

---

## 5. 清理后输出格式

每次授权清理执行前，须将清理前的剩余空间保存为独立标量（`[double](Get-PSDrive <盘符>).Free`，避免 `PSDriveInfo` 对象引用更新导致差值为 `0`）。清理完成后，必须按以下结构汇报结果：

1. **核心摘要**：一句话给出本次净释放空间（GB）、目标盘符可用空间变化（`清理前 → 清理后`）以及异常/跳过提示。
2. **本次清理明细表**：

| 编号 / 清理项 | 清理前 | 清理后 | 释放大小 | 备注 |
| --- | --- | --- | --- | --- |
| `<路径或项目名>` | `X.XX GB` | `0.0 MB` | **`X.XX GB`** | 已清空 / 移入回收站 / 跳过 N 个占用中文件 |

3. **磁盘当前状态汇总表**（单盘或全盘）：

| 盘符 | 清理前可用 | 清理后可用 | 累计净释放 | 当前占用率 |
| --- | --- | --- | --- | --- |
| `<盘符>` | `XX.XX GB` | **`XX.XX GB`** | **`+XX.XX GB`** | `XX.X%` |
