# 示例排查与清理报告（脱敏演示版）

> 本示例使用完全虚构的用户路径 `C:\Users\DemoUser\...` 与模拟数据，完整演示 `disk-cleanup` Skill 从**只读扫描 → 三类风险分级 → 人工授权 → 清理验收**的标准输出格式。

---

## 第一阶段：只读排查报告（未删除任何文件）

### 磁盘空间总览

| 盘符 | 总容量 | 已使用 | 可用空间 | 当前占用率 | 建议策略 |
| --- | --- | --- | --- | --- | --- |
| **C 盘（系统盘）** | 120.00 GB | 103.80 GB | 16.20 GB | **86.5%** | 空间告急，执行 `DeepUser` 深度排查 |
| **D 盘（数据/游戏盘）** | 500.00 GB | 412.50 GB | 87.50 GB | **82.5%** | 空间偏紧，执行 `Installers` 排查 |
| **E 盘（归档盘）** | 300.00 GB | 118.40 GB | 181.60 GB | 39.5% | 空间充裕，可作为无损迁移目标盘 |

---

### 一、低风险：明显可清理的（合计约 81.55 GB）

均为旧安装包残留、中断的游戏下载缓存、系统临时文件或纯应用缓存，清理不会影响已安装软件与个人数据：

| 编号 | 路径 | 占用大小 | 最后活跃 | 风险说明 |
| --- | --- | --- | --- | --- |
| **L1** | `C:\ProgramData\NVIDIA Corporation\NVIDIA App\UpdateFramework\ota-artifacts` | **4.85 GB** | 2026-08-19 | 显卡驱动与客户端历史 OTA 安装包及解压残留，非正在运行的驱动本体 |
| **L2** | `C:\Users\DemoUser\AppData\Local\Temp` | **1.42 GB** | 2026-12-10 | 用户临时文件与软件自动更新安装包残留 |
| **L3** | `C:\Users\DemoUser\AppData\Local\uv\cache` | **1.15 GB** | 2026-11-28 | Python `uv` 包下载缓存，不影响已创建的 `.venv` |
| **L4** | `C:\Users\DemoUser\AppData\Local\Microsoft\Edge\User Data\Default\Cache` + `Code Cache` | **0.48 GB** | 2026-12-15 | Edge 网页与脚本缓存 |
| **L5** | `C:\Users\DemoUser\AppData\Local\NVIDIA\DXCache` + `AppData\Roaming\Code\Crashpad` | **0.45 GB** | 2026-12-12 | NVIDIA 着色器缓存（游戏自动重建）与 VS Code 崩溃日志 |
| **L6** | `D:\WeGameApps\downloading\2000001` | **48.60 GB** | 2026-06-14 | **大头**：半年前中断的游戏下载临时包（经跨盘核查，游戏本体已完整安装于其他目录，删除不影响启动） |
| **L7** | `D:\SteamLibrary\steamapps\downloading` | **21.40 GB** | 2026-10-03 | Steam 未完成更新的临时缓存与 `.patch` 文件（`steamapps` 中已无对应清单） |
| **L8** | `D:\$WINDOWS.~TMP` | **3.20 GB** | 2026-09-20 | Windows 功能更新遗留的 ESD/CAB 暂存包 |

> *权限降级提示*：`C:\Windows\SoftwareDistribution\Download`（约 0.60 GB）因非管理员终端权限受限已跳过，建议后续在 **Windows 设置 → 系统 → 存储 → 临时文件** 中勾选清理。

---

### 二、中风险：需人工确认，AI 可安全移入回收站（`M` 编号，默认 `SendToRecycleBin`）

确认不再使用后，由 `safe-clean.ps1 -Action Recycle` 安全移入回收站，留足一键反悔余地：

| 编号 | 路径 | 占用大小 | 最后活跃 | 核查结论与建议 |
| --- | --- | --- | --- | --- |
| **M1** | `C:\Users\DemoUser\AppData\Roaming\Kingsoft\wps\addons\pool` | **1.08 GB** | 2023-05-11 | 3 年未动的 WPS 历史插件池缓存；清理后按需重载，默认移入回收站 |
| **M2** | `D:\Installers\Adobe_PS_2025_Setup.zip` + 同目录解压文件夹 | **9.40 GB** | 2025-11-02 | 双份安装包（压缩包 4.70 GB + 已解压安装目录 4.70 GB），软件已装妥，建议移入回收站 |

---

### 三、软件内置清理 / 无损迁移指引（`G` 编号，严禁 AI 直接删目录）

与 `M` 编号严格隔离，防止批量授权时误删个人聊天记录或活跃项目：

| 编号 | 路径 | 占用大小 | 最后活跃 | 推荐安全操作方式 |
| --- | --- | --- | --- | --- |
| **G1** | `C:\Users\DemoUser\AppData\Roaming\Tencent\xwechat` | **1.65 GB** | 2026-12-16 | 微信内：`设置 → 通用设置 → 存储空间 → 清理缓存` |
| **G2** | `C:\Users\DemoUser\Documents\Tencent Files` | **2.40 GB** | 2026-12-16 | QQ 内：`设置 → 存储管理 → 更改路径` 无损迁至空闲 181 GB 的 E 盘 |
| **G3** | `C:\Users\DemoUser\Desktop\demo-web-app` | **0.85 GB** | 2026-12-15 | 含 `.git` 的工作项目（已被 `safe-clean.ps1` 代码层自动保护），建议保留或手动归档 |
| **G4** | `D:\SteamLibrary\steamapps\common\DemoActionGame` | **68.50 GB** | 2026-07-08 | Steam 右键 → `属性 → 已安装文件 → 移动安装文件夹` 无损迁至 E 盘，或在 Steam 内卸载 |

---

### 四、高风险：白名单严禁触碰（`H`，`safe-clean.ps1` 代码层硬编码拦截）

| 路径 | 占用大小 | 不可删除原因 |
| --- | --- | --- |
| `C:\Windows`（含 `WinSxS` 9.8 GB、`DriverStore` 6.4 GB、`Installer` 1.5 GB） | **29.40 GB** | Windows 系统核心、硬件驱动库与软件修复/卸载数据库 |
| `C:\Program Files` & `C:\Program Files (x86)` | **14.20 GB** | 已安装程序本体，卸载请走“设置 → 应用” |
| `D:\pagefile.sys` | **16.00 GB** | 当前活跃的系统虚拟内存页面文件 |
| `C:\ProgramData\NVIDIA\NGX` & `C:\ProgramData\Package Cache` | **1.75 GB** | 显卡 DLSS/AI 组件与运行库维护缓存 |
| `D:\SoftwareMoved`（第三方管家软件搬家目标目录） | **18.30 GB** | 检测到存在 C 盘符号链接（`ReparsePoint`）指向此处，严禁直接删除 |
| `D:\MSSQL16.MSSQLSERVER` | **0.55 GB** | `VerifyRefs` 检测到 `MSSQLSERVER` 服务处于 `Running` 状态 |

---

> **等待用户授权**：请回复需要处理的编号（例如：“清理低风险 L1~L8，并将 M1、M2 移入回收站”）。`G` 类仅走软件内置界面，在您确认前不会修改任何文件。

---

## 第二阶段：授权执行后的验收报告

> 假设用户回复：`清理低风险 L1~L8，M1 和 M2 移入回收站，其余先不动。`

已通过 `scripts\safe-clean.ps1` 完成授权任务：**立即释放物理空间 81.53 GB**，另有 **10.48 GB 已安全移入回收站**（确认无误后清空回收站可收回全部 **92.01 GB** 物理空间）。

### 本次清理明细

| 编号 / 清理项 | 处理方式 | 清理前 | 清理后 | 移出/释放大小 | 备注 |
| --- | --- | --- | --- | --- | --- |
| **L1** `NVIDIA App\...\ota-artifacts` | 彻底清空 | 4.85 GB | 0.0 MB | **4.85 GB** | 已清空（保留父目录） |
| **L2** `AppData\Local\Temp` | 彻底清空 | 1.42 GB | 18.4 MB | **1.40 GB** | `-KeepParent` 跳过 11 个占用中锁文件 |
| **L3** `AppData\Local\uv\cache` | 彻底清空 | 1.15 GB | 0.0 MB | **1.15 GB** | 已清空 |
| **L4** `Edge Cache + Code Cache` | 彻底清空 | 0.48 GB | 0.0 MB | **0.48 GB** | 已清空 |
| **L5** `NVIDIA DXCache + Code Crashpad` | 彻底清空 | 0.45 GB | 4.2 MB | **0.45 GB** | 跳过 6 个显卡驱动占用中的着色器文件 |
| **L6** `D:\WeGameApps\downloading\2000001` | 彻底删除 | 48.60 GB | 0.0 MB | **48.60 GB** | 预检无嵌套 `ReparsePoint`，已删除 |
| **L7** `D:\SteamLibrary\steamapps\downloading` | 彻底清空 | 21.40 GB | 0.0 MB | **21.40 GB** | 已清空 |
| **L8** `D:\$WINDOWS.~TMP` | 彻底删除 | 3.20 GB | 0.0 MB | **3.20 GB** | 已删除 |
| **M1** `wps\addons\pool` | **移入回收站** | 1.08 GB | 0.0 MB | **1.08 GB** | `safe-clean.ps1 -Action Recycle`（可一键恢复） |
| **M2** `D:\Installers\Adobe_PS_2025*` | **移入回收站** | 9.40 GB | 0.0 MB | **9.40 GB** | `safe-clean.ps1 -Action Recycle`（清空回收站后释放物理块） |

### 磁盘当前状态汇总

| 盘符 | 清理前可用 | 清理后立即可用 | 立即释放物理空间 | 已移入回收站（清空后可再释放） | 占用率变化（清空回收站后） |
| --- | --- | --- | --- | --- | --- |
| **C 盘** | 16.20 GB | **24.53 GB** | **+8.33 GB** | 1.08 GB | 86.5% → **79.6%**（78.7%） |
| **D 盘** | 87.50 GB | **160.70 GB** | **+73.20 GB** | 9.40 GB | 82.5% → **67.9%**（65.9%） |
| **E 盘** | 181.60 GB | **181.60 GB** | +0.00 GB | 0.00 GB | 39.5% → **39.5%** |
| **全盘合计** | 285.30 GB | **366.83 GB** | **+81.53 GB** | **10.48 GB** | 总计可释放 **92.01 GB** |
