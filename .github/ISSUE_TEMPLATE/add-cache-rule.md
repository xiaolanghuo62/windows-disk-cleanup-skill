---
name: Add Cache Rule / Protection Whitelist (补充缓存规则或避坑白名单)
about: Submit a common Windows software cache path or a must-protect directory to improve disk-cleanup
title: "[Rule] "
labels: enhancement, cache-rule
assignees: ""
---

## 规则类型 / Rule Type

- [ ] 🟢 低风险：明显可清理的缓存 / 旧安装包（Low Risk: Safe-to-clean cache or leftover installer）
- [ ] 🟡 中风险：需人工确认 / 建议软件内置清理或迁移（Medium Risk: Confirm / in-app cleanup or migrate）
- [ ] 🔴 高风险：千万不能删除的白名单 / 避坑路径（High Risk: Must-protect whitelist / pitfall）

## 软件名称 / Software Name

<!-- 例如：WeChat / NVIDIA App / Docker Desktop / 剪映 -->

## 路径规则 / Path Pattern

> ⚠️ **隐私提醒 / Privacy Note**：提交前请务必用 `%USERPROFILE%`、`%LOCALAPPDATA%`、`%APPDATA%` 或 `*` 替换你的真实用户名和个人目录名。

```text
例如：%LOCALAPPDATA%\ExampleApp\Cache
```

## 风险说明与实测依据 / Why It Is Safe or Dangerous

<!-- 说明：清理后是否会自动重建？是否存在符号链接（ReparsePoint）、后台常驻进程或配置文件混装风险？ -->

## 补充建议 / Additional Notes (Optional)

<!-- 例如：推荐在软件内哪个菜单路径清理，或需要配合什么命令/注册表核验 -->
