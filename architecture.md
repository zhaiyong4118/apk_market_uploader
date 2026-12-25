---
id: apk-market-architecture
type: architecture-design
title: APK 发布台架构与模块边界
status: draft
parent: apk-market-requirements
references:
  - apk-market-controller
  - apk-market-storage
  - apk-market-clients
  - apk-market-services
---

# APK 发布台架构与模块边界

本文按现有源码提取，待人工审阅；不改变产品能力或对市场线上行为作新承诺。产品范围、用户交互、字段模型、市场 API 细节统一由 [apk-market-requirements](SPEC.md) 管理，避免复制后漂移。

## 运行边界

macOS Flutter 桌面进程直接访问五个市场 API，没有自建服务端。启动时加载 SharedPreferences 并注入 Riverpod；Material 界面消费 `AppState`，由 `AppController` 协调配置、查询、APK 选择和发布。市场权限与审核最终由各市场决定，本地任务成功不代表审核通过或已上架。

## 模块职责与依赖

- [apk-market-controller](lib/providers/SPEC.md) 拥有应用状态和用例入口，依赖配置仓库、市场工厂、APK 检查器和上传编排器。
- [apk-market-storage](lib/storage/SPEC.md) 拥有配置落盘和单包 JSON 迁移；不调用市场 API，也不依赖界面或控制器。
- [apk-market-clients](lib/markets/SPEC.md) 拥有各市场的鉴权、协议差异、响应映射和 HTTP 日志入口；依赖共享模型及日志服务，不依赖配置仓库或控制器。
- [apk-market-services](lib/services/SPEC.md) 内含三个独立职责：APK 本地检查、发布编排、日志文件。编排器调用市场工厂和 APK 检查器；检查器不访问市场；日志器不依赖市场客户端。`markets → app_logger` 与 `upload_orchestrator → markets` 是文件级依赖，不是两个目录整体互相依赖。
- `lib/models` 承载共享值对象及市场字段/能力元信息，不承担网络或持久化副作用。界面主要经控制器执行用例，但文件选择、JSON 导入解码、日志导出、外部链接和公钥规范化等仍有直接调用；并非严格的单向整洁架构。

以上是源码观察到的边界，尚未确认是否应作为长期强制依赖规则；本次不增加架构约束或拆包。

## 跨模块契约

`MarketType.info` 是凭证字段及市场能力的公共定义，UI 可选状态与执行目标都基于它；市场特定请求和错误映射留在客户端。`UploadResult.refId/extra` 把上传得到的引用传给同一客户端的提审阶段，不能把不同市场的引用互换。

状态查询与上传分别创建客户端，不共享持久会话或全局 token 缓存。查询并发聚合为状态快照；发布在单市场内按上传、可选提审顺序执行，市场之间并发且无跨市场事务或回滚。

## 故障与一致性边界

控制器在查询完成后按包名检查当前配置，丢弃已切换包名的结果；没有请求取消或同包名请求代际编号，不能保证同包名并发刷新时最新请求获胜。上传回调也没有包名/批次隔离。界面禁用部分运行中操作不等于服务层具备防重入能力。

上传前摘要准备发生在单市场异常捕获之外；摘要读取失败会使整个运行抛错，控制器没有 `finally` 保证复位 `uploading`。这些是当前限制，不是认可的产品要求。本次仅记录，不顺带修复。

凭证文件不是安全存储；日志脱敏也不是完备安全边界。相关事实由需求文档 §3.a、§3.f 及配置模块管理。所有新增文档保持 `draft`，由人工审阅后决定是否激活。
