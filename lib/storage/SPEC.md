---
id: apk-market-storage
type: module-design
title: 配置持久化与迁移
status: draft
parent: apk-market-architecture
---

# 配置持久化与迁移

按 `ProfileRepository`、`SecretStore`、`ProfileTransfer` 提取，待人工审阅。依赖边界见 [apk-market-architecture](../../architecture.md)。文件位置、安全取舍、导入导出格式及覆盖确认由 [apk-market-requirements](../../SPEC.md) §3.a、§5 管理。

## 职责与数据所有权

仓库把非敏感配置与独立的敏感字段存储聚合为 `AppProfile`。字段是否敏感取自市场元信息，而不是由调用者自行维护另一份清单。Google Play 的完整 `serviceAccountJson` 属于敏感字段，按既有规则独立落盘和导出，不因 JSON 内含邮箱而拆到明文配置；旧配置缺少该市场时仍可加载，不自动启用。加载时只为配置文件中存在的市场合并敏感字段，秘密文件本身不能重建配置。

`SecretStore` 按 `packageName::market` 分桶，实例内缓存加载结果；字段写入前去空白，空值删除对应字段。不观察外部文件修改。

## 保存与删除语义

`saveAll` 拆分并保存给定配置，但不清理列表中已消失的配置/市场的旧秘密；不能把它视为“全量替换并清理所有遗留凭证”。`upsertProfile` 清理被覆盖配置中缺席市场的秘密，`removeProfile` 清理整个包名。调用方必须使用对应语义，而非认为这些写入口可互换。

两个文件直接顺序覆盖，不具备跨文件原子性、锁或回滚。读文件/JSON 失败当前按空集合处理；这会掩盖损坏，不应被解释为可靠的数据恢复机制。本次不改变兼容行为。

## 迁移格式边界

编码与解码均只保留已知市场和字段；解码校验包名并清理字符串，但不执行凭证完整性校验。导出写 `version: 1`，当前解码器不检查版本值，不能声称拒绝其他版本。覆盖提示由界面负责，仓库的 upsert 本身不会询问。

## 验证依据

`test/profile_repository_test.dart` 涉及拆分保存/重载、清空秘密、覆盖清理；`test/profile_transfer_test.dart` 涉及往返迁移、未知字段过滤、非法输入和覆盖确认。当前没有据此宣称损坏恢复、原子保存或并发写入已获保障。
