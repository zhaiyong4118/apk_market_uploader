# APK 应用市场上传工具 — SPEC

> 目标平台:**仅 macOS**(Flutter desktop)。
> 用途:把 Android APK 一键上传/提交审核到 **华为、小米、OPPO、vivo、荣耀** 五大应用市场,并按包名管理各市场凭证。

---

## 1. 范围与非目标

- **支持**:macOS 桌面应用;上述五个国内安卓市场。
- **不支持**:iOS / Google Play / 应用宝 / 魅族(架构预留扩展位即可)。
- **前置约束(重要)**:除 vivo 外,**四个市场都必须先在对应网页后台手动创建应用并录入包名**,本工具只负责"查询状态 / 传包 / 提审",不负责创建应用。首次使用某个包名前,用户需在各市场后台建好同名包名的应用。

---

## 2. 五大市场 API 能力矩阵

| 维度 | 华为 (Huawei AGC) | 小米 (Xiaomi) | OPPO | vivo | 荣耀 (Honor) |
|---|---|---|---|---|---|
| 官方文档 | AppGallery Connect Publishing API | 应用自动发布接口 | API传包能力接入 | API传包 | 荣耀开发者平台 API |
| 鉴权方式 | client_id + client_secret → OAuth2 token(`grant_type=client_credentials`);或 Service Account JWT | userName(邮箱)+ 私钥,RSA 生成 SIG 签名;需下载公钥 | client_id + client_secret → access_token(48h 有效) | access_key + access_secret,HMAC-SHA256 sign | client_id + client_secret → token |
| API 域名 | `https://connect-api.cloud.huawei.com/api` | `https://api.developer.xiaomi.com/devupload` | `https://oop-openapi-cn.heytapmobi.com` | `https://developer-api.vivo.com.cn/router/rest` | `https://developer.honor.com`(以文档为准) |
| 每包名所需凭证 | client_id, client_secret, app_id | 邮箱账号, 公钥, 私钥 | client_id, client_secret | access_key, access_secret | client_id, client_secret |
| 是否需提前建应用 | 是 | 是(push 可新增但建议先建) | 是(必须) | **否,支持 API 创建** | 是 |
| **状态查询(b)** | ✅ app-info(版本/审核状态/审核意见) | ❌ **官方未开放审核状态查询接口** | ✅ 查询应用最新详情 | ✅ 查询接口 | ✅ 查询接口 |
| **只上传不提审(d)** | ✅ 传包与 `app-submit` 分离 | ❌ `/dev/push` 调用即进入更新流程 | ✅ 文件上传与发布提交分离 | ✅ 文件上传返回流水号,后续再提交 | ✅ 上传与提审分离 |
| 更新说明字段 | app-language-info(更新描述) | appInfo.desc / 版本说明 | 发布提交参数 updateDesc | updateDesc(5~200 字符) | 提审参数(更新描述) |
| APK 大小限制 | 单包(见后台) | ≤ 2 GB | 见后台 | 见后台;传包 API ≤ 50 次/天 | 见后台 |
| 提审角色限制 | 需 **APP管理员/账号持有者/管理员** 角色,运营角色提审返回 403 | 主账号申请接口 | 管理员账号 | 主账号 | 主账号 |
| 网页后台跳转(e) | `https://developer.huawei.com/consumer/cn/service/josp/agc/index.html` | `https://dev.mi.com/` | `https://open.oppomobile.com/` | `https://dev.vivo.com.cn/` | `https://developer.honor.com/cn/` |

> 说明:凭证名称、接口路径以各市场官方最新文档为准,实现时以本表为骨架逐一核对参数细节。

### 2.1 关键流程摘要

- **华为**:`oauth2/v1/token` 取 token → `publish/v2/upload-url/for-obs`(带 fileName/contentLength/sha256)取上传地址 → `PUT` 上传(原样带回返回的 header)→ 更新应用文件信息(fileType=5 软件包)→ 查编译状态 → 更新语言信息(更新说明)→ `publish/v2(app-submit)` 或 v3 提交。传包与提交分两步,天然支持"只传不提审"。
- **小米**:`/dev/push`,`RequestData`(JSON,含 userName/appInfo/synchroType)+ `SIG`(各参数 MD5 组成数组,用私钥 RSA 签名)+ 附件(apk/icon/screenshot)。`synchroType`:0=新增,1=更新包,2=内容更新。**icon 必传**。查询/类别接口另有,但**无审核状态查询**。
- **OPPO**:`/developer/v1/token` 取 token → 查询应用详情 → `/resource/v1/upload/get-upload-url` 取上传地址+一次性 sign → `multipart` 上传 → 发布提交(带 api_sign)。
- **vivo**:公共参数 method/access_key/timestamp/v/sign_method/sign(HMAC-SHA256,参数按 ascii 排序拼串)。文件方式:`app.sync.update.app`(同步直传,取流水号)或 `app.update.app`(异步,传 apkUrl 由 vivo 下载)。`onlineType` 控制上架类型。支持 API 创建应用。
- **荣耀**:取 token → 获取上传地址(需预先计算并传入文件 sha256)→ `multipart` 上传(注意边界)→ 更新信息 → 提交审核。

---

## 3. 功能需求映射

### a. 配置式(按包名管理凭证)
- 以 **包名(packageName)** 为顶层维度,一个包名下挂载 5 个市场各自的凭证字段(appId/key/secret 等,见 §2 凭证列)。
- 凭证 **本地持久化**,按包名列表可切换当前配置。
- 各市场凭证独立启用/停用(未填全的市场在上传时置灰)。
- **安全**:secret 私钥属敏感信息。默认使用 macOS Keychain 存储(`flutter_keychain`/`keychain_swift` 类插件);若落盘加密文件,须说明风险并提供"仅内存/退出清除"选项。

### b. 读取展示(分市场最新状态)
- 对当前包名,并发查询各市场:版本号、更新日期、审核状态,分卡片展示。
- **小米限制**:无状态查询接口 → 该市场卡片显示"不支持 API 查询,请前往后台",并提供跳转按钮(e)。
- 其余四市场展示:当前在架/审核中版本、状态文案、最近更新时间、审核意见(若接口返回)。

### c. 上传并审核
- 拖拽 APK 文件到窗口指定文件(也支持点击选择)。
- 输入框填写"更新说明"(各市场有长度限制,UI 做校验与截断提示)。
- 勾选目标市场(仅勾选的市场执行),点击"上传并提交审核",并发/顺序按市场上传 + 提审。
- 展示每市场实时进度与结果(成功/失败+原因)。

### d. 只上传、不提交审核
- 增加"仅上传不提审"开关/按钮。
- 支持市场:华为、OPPO、vivo、荣耀(接口层面上传与提审分离)。
- **不支持市场:小米**(push 即进入更新流程)→ UI 上小米在"仅上传"模式下置灰并提示。
- 用途:一键把包装进各市场后台草稿,用户再手动补充资质/资料后自行提审。

### e. 每市场跳转 Web
- 每个市场卡片提供"打开后台"按钮,用 `url_launcher` 打开对应管理页面(见 §2 跳转列,尽量定位到该包名的应用详情/版本页)。

---

## 4. 数据模型

```
AppProfile {
  packageName: String        // 唯一键
  displayName: String        // 应用名(便于识别)
  markets: Map<MarketType, MarketCredential>
}

MarketCredential {
  enabled: bool
  // 各市场字段不同,统一用加密存储的 KV:
  //  华为: clientId, clientSecret, appId
  //  小米: userName, publicKey, privateKey
  //  OPPO: clientId, clientSecret
  //  vivo: accessKey, accessSecret
  //  荣耀: clientId, clientSecret
  fields: Map<String, String>   // 敏感值走 Keychain,非敏感值走配置文件
}

MarketType { huawei, xiaomi, oppo, vivo, honor }

// 运行时
ApkInfo { filePath, fileName, size, sha256, md5, versionCode, versionName, packageName }
UploadTask { market, state: idle|uploading|submitted|success|failed, message, progress }
```

---

## 5. 持久化方案

- **配置(非敏感)**:`path_provider` 定位 macOS Application Support 目录,存 JSON(`app_profiles.json`),记录包名列表与各市场非敏感字段。
- **敏感凭证(macOS Keychain)**:`flutter_keychain` 或 `keychain_access`,`genericPassword` 按 `packageName + market + fieldKey` 存 secret/privateKey/clientSecret。
- **最近选择**:记住上次选中的包名、上次勾选的市场、"仅上传"开关状态。

---

## 6. 技术栈与依赖(Flutter / Dart)

| 能力 | 依赖 |
|---|---|
| HTTP 请求 | `dio`(带拦截器,便于各市场签名/token 注入) |
| 文件拖放(桌面) | `desktop_drop`(macOS 拖拽 APK) |
| 文件选择 | `file_picker` |
| 打开网页 | `url_launcher` |
| 路径/配置存储 | `path_provider` + 手写 JSON |
| Keychain | `flutter_keychain` |
| 哈希(MD5/SHA256) | `crypto` |
| RSA 签名(小米) | `pointycastle`(RSA/NONE/PKCS1Padding) |
| 包格式 | 仅 APK(不支持 AAB) |
| APK 元信息解析 | **纯 Dart 自研**:`archive` 打开 APK → 解析二进制 `AndroidManifest.xml`(最小 AXML reader),详见 §6.1 |
| 状态管理 | `riverpod`(推荐)或 `provider` |
| 本地存储(可选替代 JSON) | `shared_preferences` 存轻量首选项 |

> UI 库:项目已引入 `material_ui`,可按需使用;不强制。

### 6.1 APK 解析方案(已定)

- **纯 Dart、零外部依赖**:不依赖 Android SDK / `aapt2` / `apkanalyzer`(内部 macOS 工具不应要求装 SDK)。
- 流程:`archive` 将 APK 当 zip 打开 → 读取 `AndroidManifest.xml`(二进制 AXML)→ 自研最小 AXML 解析器,只取 `<manifest>` 根节点三属性:
  - `package`(字符串池 index)
  - `android:versionCode`(`TYPE_INT_DEC` 内联 4 字节)
  - `android:versionName`(字符串池 index)
- 这三项均为 manifest 根标签内联值,**无需解析 `resources.arsc`**,实现有界可靠。
- 小工具:`services/axml_reader.dart`(StringPool + 头部 + 根节点属性遍历,注意小端字节序)。
- **兜底**:解析失败时,UI 允许用户手填 versionName/versionCode。
- 哈希(`crypto`):`md5`(小米/vivo 校验用)、`sha256`(华为/荣耀上传地址用),上传前对 APK 文件流式计算。

---

## 7. 架构与目录结构

```
lib/
  main.dart
  app.dart                     // MaterialApp / 主题 / 路由
  models/
    app_profile.dart
    market_credential.dart
    market_type.dart
    apk_info.dart
    upload_task.dart
  storage/
    profile_repository.dart    // JSON 持久化
    secret_store.dart          // Keychain 封装
  markets/
    market_client.dart         // 抽象接口:queryStatus / uploadApk / submitReview / buildWebUrl
    huawei_client.dart
    xiaomi_client.dart
    oppo_client.dart
    vivo_client.dart
    honor_client.dart
    signing/                   // 各市场签名算法(hmac/rsa/md5)
  services/
    apk_inspector.dart         // 解析包体(archive + 自研 AXML)
    axml_reader.dart           // 二进制 AndroidManifest.xml 最小解析
    upload_orchestrator.dart   // 编排:勾选市场 -> 上传 -> (可选)提审
  ui/
    pages/
      profile_page.dart        // 包名列表 + 切换
      config_page.dart         // 各市场凭证编辑
      home_page.dart           // 主:状态展示 + 拖拽上传
    widgets/
      market_status_card.dart
      market_checkbox_list.dart
      drop_target.dart
      update_desc_field.dart
providers/ ...                 // riverpod
```

### 7.1 MarketClient 抽象

```dart
abstract class MarketClient {
  MarketType get type;
  bool get supportsStatusQuery;      // 小米=false
  bool get supportsUploadOnly;       // 小米=false
  Future<ApkStatus> queryStatus();   // 版本/日期/审核状态
  Future<UploadResult> uploadApk(ApkInfo apk, {String? updateDesc});
  Future<SubmitResult> submitReview({String? updateDesc, String? remark});
  String buildWebConsoleUrl(String packageName); // 跳转后台
}
```

统一接口让"上传并审核 / 仅上传"两条路径复用同一批客户端,差异由 `supportsUploadOnly` 标记驱动 UI。

---

## 8. 核心交互流程

### 8.1 上传并审核
```
拖入 APK -> 解析(包名/version/sha256/md5)
  -> 校验包名与当前配置一致(不一致则告警)
  -> 勾选市场 + 填更新说明
  -> [仅上传=off] 对每个勾选市场: uploadApk -> submitReview
  -> 逐市场展示进度/结果
```
### 8.2 仅上传
```
同上,但对每个市场只执行 uploadApk,跳过 submitReview;
小米市场在此模式下禁用。
```

### 8.3 华为/荣耀上传注意
- 需先算 APK 的 sha256 再调"获取上传地址";PUT/multipart 上传时**原样携带接口返回的 header**;vivo 的 sign 计算对上传接口去除 file 参数。

---

## 9. UI 布局(macOS)

- **左侧**:包名(profile)列表 + "新增/编辑配置"。
- **右侧主区(顶部)**:5 个市场状态卡片,各显示 版本号 / 更新日期 / 审核状态 / "打开后台"按钮 / "刷新"。
- **右侧主区(中部)**:拖拽区(显示已选 APK:文件名、versionName、versionCode、大小)。
- **右侧主区(下部)**:更新说明输入框;市场多选框(仅启用且凭证完整的可选);两个主按钮:「上传并提交审核」「仅上传不提审」;进度/日志区。
- **配置页**:每个市场一个分组表单,字段随市场不同(见 §2 凭证列),敏感字段输入后掩码显示,保存进 Keychain。

---

## 10. 校验与错误处理

- 包名一致性:解析出的包名须等于当前 profile 包名,否则阻断上传。
- 凭证完整性:市场必填字段未填 → 上传选项置灰并提示。
- 更新说明长度:按各市场上限实时校验(vivo 5~200 等)。
- Token 失效:各市场 token 有有效期(如 OPPO 48h),拦截器自动重取。
- 角色/权限错误(如华为提审 403):明确提示"该 API 客户端缺少 APP 管理员角色"。
- 网络代理:华为/荣耀接口可能被公司代理拦截(仅返回 Forbidden),需支持直连提示。

---

## 11. 已知限制与待确认

1. **小米无法查询审核状态** → b 功能小米卡片只能跳转后台。
2. **小米无"只上传不提审"** → d 功能小米禁用。
3. **除 vivo 外均需先在网页后台建应用** → 工具首次接入某包名要有引导提示。
4. 各市场接口路径/字段会随平台迭代变化,实现前逐一对照官方最新文档。
5. ~~APK 解析选型~~ **已定**:纯 Dart 自研最小 AXML 解析(见 §6.1),失败时手填兜底。
6. ~~是否支持 AAB~~ **已定**:不支持,仅 APK。
7. 多语言更新说明、定时上架(onlineType)等高级字段 v1 是否纳入。

---

## 12. 里程碑建议

- M1:项目骨架 + profile 配置持久化(Keychain)+ 包名切换。
- M2:抽象 MarketClient + 华为/vivo 打通"查询状态"。
- M3:上传能力(先华为 + OPPO),拖拽 + 更新说明 + 勾选上传。
- M4:补齐小米(RSA 签名)、荣耀;"仅上传不提审"开关。
- M5:跳转后台、错误处理、UI 打磨、打包 macOS。
