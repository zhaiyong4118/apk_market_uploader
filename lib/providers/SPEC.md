---
id: apk-market-controller
type: module-design
title: 应用状态与用例协调
status: draft
parent: apk-market-architecture
---

# 应用状态与用例协调

按 `AppController` 与 `AppState` 提取，待人工审阅。依赖关系见父级 [apk-market-architecture](../../architecture.md)；用户交互与能力契约见 [apk-market-requirements](../../SPEC.md) §3、§8、§10。

## 职责

协调配置加载/增删改/导入、市场刷新、APK 检查和发布，把结果写成 `AppState` 快照。控制器不实现 HTTP 协议，不解析 APK 二进制，也不直接序列化凭证文件。Riverpod providers 组装依赖，启动代码必须覆盖首选项 provider。

`AppState.selectableMarkets` 根据当前配置与模式派生可选市场；`uploadableSelectedMarkets` 再与勾选集合相交。`canUpload` 是界面可用性判断，不等于控制器方法本身实现了完整的校验或防重入。

## 状态生命周期

加载优先恢复仍存在的上次包名，否则选首项。显式切换配置会清空 APK、查询结果、任务和市场选择；导入也重置这些发布上下文。保存配置只更新配置/当前包名并清空查询结果，不具有与切换相同的完整重置语义。更新说明为会话内状态，不持久化，也不会随切换自动清空。

选择 APK 完成检查后，按当前配置与模式重设默认市场选择，并清空上次任务。模式切到仅上传会移除不支持的市场；切回提审不会自动补回已移除市场。

刷新使用全局及逐市场时间戳；冷却和内部强制刷新规则遵循根需求。查询结束前的配置变更、并发与上传异常的限制集中见父级“故障与一致性边界”，本模块不提供更强保证。

## 验证边界

配置导入组件、市场状态卡片及入口组件有现存测试，但没有单独的控制器测试文件覆盖上述异步竞态。源码事实不代表这些路径已由本次测试验证。
