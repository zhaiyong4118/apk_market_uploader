---
id: apk-market-services
type: module-design
title: APK 检查、发布编排与日志服务
status: draft
parent: apk-market-architecture
---

# APK 检查、发布编排与日志服务

按现有服务实现提取，待人工审阅。这里是服务入口说明，不表示三个职责共享状态或必须同时修改；各自依赖方向见 [apk-market-architecture](../../architecture.md)。具体格式与产品行为见 [apk-market-requirements](../../SPEC.md) §3、§6.1、§6.2、§8。

## APK 检查

`ApkInspector` 从本地 APK 提取基础信息及图标。AXML reader、资源表解析器及图标提取器只负责其二进制/资源解释，不依赖界面、配置或市场 API。不要求 Android SDK 或外部解析命令。

检查阶段不计算摘要；编排器上传前补齐缺失的 MD5/SHA256，并将同一份准备结果交给各市场复用。Manifest 解析失败转为 `parseFailed`；图标失败单独吞掉，不应使基础元信息变成失败。但文件 stat 等前置 I/O 仍可抛错，不能把 inspect 视为绝不抛异常的方法。没有可用图标时由 UI 提供占位。

## AAB 检查

`AabInspector` 从本地 AAB 提取同样的基础信息及图标。AAB 的 manifest / 资源 XML 是 protobuf `XmlNode`，资源表是 `base/resources.pb`，由 `aab_manifest_reader` / `aab_resource_table` 独立解析，不复用 APK 的 AXML / arsc 解析器；图标选择规则与 APK 共用提取工具函数。解析失败转为 `parseFailed`，图标失败单独吞掉；文件读取等前置 I/O 仍可抛错。本地 versionCode 仅供核对，Google Play 轨道使用上传返回的 versionCode。

## 发布编排

编排器接收配置、市场列表、APK、模式、更新说明及任务回调；入口拒绝 Google Play 或非 `.apk` 路径，Google Play 使用独立 AAB 用例；只处理凭证齐全的目标，不修改凭证或应用状态。每市场按上传结果决定是否提审，失败停在当前市场，其他市场继续；支持仅上传的市场才可真正跳过提审。

回调描述阶段变化而非字节级进度；当前依次发出 uploading、submitting（需要时）、success/failed，不代表 `UploadState` 每个枚举值都会被发出。调用者负责把回调合并到界面快照，编排器本身不负责刷新状态查询。

没有取消、重试、事务或回滚，也不独立阻止重复调用。上传前准备与单市场错误隔离的差异及其控制器影响见父级“故障与一致性边界”。

## 日志文件

`AppLogger` 接收调用者提供的 tag 和文本，按单实例队列串行追加文件，记录失败静默。它不负责 HTTP 载荷脱敏；市场基类在调用它之前处理载荷，其他调用者不能假设 logger 会过滤秘密。

导出先等待当前队列落盘，再将已有日志文件打成 zip；无文件返回 null。没有自动清理/保留期限。日志文件格式和位置仍由根需求管理。

## 验证边界

`test/apk_icon_extractor_test.dart` 验证资源解析与图标兜底，`test/aab_inspector_test.dart` 验证 AAB 元信息与图标解析，`test/app_logger_test.dart` 验证日志追加/导出；它们不构成任意 APK/AAB、并发发布或端到端市场操作的证明。Google Play 上传不使用此处的 APK 解析或摘要编排。
