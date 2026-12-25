---
id: apk-market-clients
type: module-design
title: 应用市场协议适配
status: draft
parent: apk-market-architecture
---

# 应用市场协议适配

覆盖国内五市场客户端及独立 Google Play AAB 适配，文档状态仍待人工审阅。依赖关系见 [apk-market-architecture](../../architecture.md)。市场凭证、API 流程、能力差异、接口签名及已知平台限制仍由 [apk-market-requirements](../../SPEC.md) §2、§7.1、§8.3 管理，本文不复制协议清单。

## 适配边界

对上提供 `MarketClient` 查询、上传、提审及后台 URL；对下处理市场鉴权、请求编码、文件上传/绑定、语言资料更新及状态映射。客户端以配置包名作为目标，APK 自身包名不替代这个目标。

客户端不能假设调用方已做完所有校验，但当前也没有统一强制凭证完整性或仅上传资格的入口校验；用户可选目标由上层控制。工厂按市场枚举创建新实例，没有全局缓存或连接用例级的依赖注入入口；各具体客户端构造器允许注入 Dio 便于测试。

## Google Play 独立会话

Google Play 使用官方 Dart Android Publisher SDK 与服务账号授权，不实现 `MarketClient`；原工厂明确拒绝为其创建 APK 客户端。凭证结构校验后只向认证库传递邮箱、私钥与必要标识，不接受 JSON 覆盖 OAuth 地址或 universe，避免导入凭证把签名断言发送到不可信服务。

查询创建临时 edit、读取目标轨道并在 finally 删除；发布创建 edit、检查已有发布、流式上传 AAB、更新目标轨道并 commit。上传得到的 versionCode 是后续轨道引用的唯一权威来源。仅上传也 commit `draft`，不能把会过期的未提交 edit 当作已保存草稿。

同一实例对同包名的 edit 串行执行，因为创建新 edit 会使同用户旧 edit 失效；它不保证跨实例或 Console 并发安全。禁止覆盖的发布状态和界面行为见 [apk-market-requirements](../../SPEC.md) §2.2。commit 使用 `ERROR_IF_IN_REVIEW`，不自动取消原审核，不重试 commit，也不回退 `changesNotSentForReview`。超时、传输异常或服务器错误发生在 commit 时，结果视为不确定，而非确认失败；调用方必须提示人工核实。失败 edit 尽力删除，清理异常不掩盖原结果。每次操作关闭其认证 HTTP 客户端。

## 结果与会话

上传返回引用及附加信息，交给同一用例的提审阶段；引用可能是 objectId、URL 或流水号，不能跨市场复用。小米上传即进入更新流程，独立 `submitReview` 只是成功空操作，不能据此认为它有真正的两阶段发布。

token/appId 缓存属于客户端实例，不持久化。OPPO 按服务端过期时间提前刷新；其他缓存行为不代表统一的有效期自动恢复机制。荣耀详情补充失败不影响主状态查询，详情缺失时不保证能写入更新说明后再提审。

## 日志和错误

国内客户端默认 Dio 配置及载荷脱敏规则见根需求 §3.f、§6；注入 Dio 不自动附加默认拦截器。市场业务失败和抛出异常均可能出现，不存在所有错误统一转成网络提示的保证。HTTP 成功与业务成功并非等价；现有上传/资料更新分支未统一校验业务返回码，不能从请求返回就推断服务器已完成预期操作。

Google Play 不记录原始 SDK 请求/响应或鉴权异常内容，仅返回应用自有的安全错误提示，界面和日志不暴露服务账号 JSON、私钥、token 或断言。HTTP 状态对应操作性提示，不展示可能含秘密的原始服务端/认证异常。

## 验证边界

五个 `test/*_client_test.dart` 主要通过注入响应验证查询映射、错误和部分详情回退，不是线上联调，也不是上传/提审全链路证明。Google Play 的模拟 HTTP 测试覆盖查询清理、草稿/正式/分阶段提交、会话串行与失败保护；不构成真实凭证或上架验证。
