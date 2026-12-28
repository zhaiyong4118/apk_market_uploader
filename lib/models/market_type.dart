/// 支持的安卓应用市场。
enum MarketType { huawei, xiaomi, oppo, vivo, honor, tencent, googlePlay }

/// 单个凭证字段的定义。
class CredentialFieldSpec {
  const CredentialFieldSpec({
    required this.key,
    required this.label,
    this.required = true,
    this.secret = false,
    this.multiline = false,
    this.fileDrop = false,
    this.email = false,
    this.hint,
  });

  /// 存储用的稳定 key。
  final String key;

  /// UI 展示名。
  final String label;

  /// 是否必填(必填项齐全才允许上传)。
  final bool required;

  /// 是否为敏感字段(true -> Keychain,false -> JSON)。
  final bool secret;

  /// 是否多行输入(公钥/私钥等)。
  final bool multiline;

  /// 是否支持拖入本地文件自动解析写入(如小米公钥 .cer)。
  final bool fileDrop;

  /// 是否要求邮箱格式(如小米账号)。
  final bool email;

  final String? hint;
}

/// 各市场的元信息:展示名、凭证字段、能力开关、后台地址。
class MarketInfo {
  const MarketInfo({
    required this.type,
    required this.displayName,
    required this.shortName,
    required this.fields,
    required this.supportsStatusQuery,
    required this.supportsUploadOnly,
    required this.consoleUrlBuilder,
    this.supportsApi = true,
    this.apiNotice = '',
    this.guideUrl = '',
    this.guideSteps = const [],
    this.guidePitfalls = const [],
  });

  final MarketType type;
  final String displayName;

  /// 精简展示名(用于紧凑的市场选择项)。
  final String shortName;
  final List<CredentialFieldSpec> fields;

  /// 是否已开放 API 对接。
  ///
  /// false 表示官方暂无可用 API,仅作为后台入口:不配置凭证、不查询状态、
  /// 不可在发布市场勾选,保留后用于将来接入 API。
  final bool supportsApi;

  /// 无 API 市场的说明文案(展示在配置弹窗与状态卡片中)。
  final String apiNotice;

  /// b: 是否支持 API 查询审核状态(小米 = false)。
  final bool supportsStatusQuery;

  /// d: 是否支持"只上传不提审"(小米 = false)。
  final bool supportsUploadOnly;

  /// e: 生成跳转后台的 URL(可带包名定位)。
  final String Function(String? packageName) consoleUrlBuilder;

  /// 凭证配置的官方文档链接。
  final String guideUrl;

  /// 凭证获取步骤(展示在配置弹窗内)。
  final List<String> guideSteps;

  /// 配置避坑提示(展示在配置弹窗内)。
  final List<String> guidePitfalls;

  /// 全部字段是否填写完整(仅校验 required 字段);无 API 市场恒为未配置。
  bool isComplete(Map<String, String> values) {
    if (!supportsApi) return false;
    for (final f in fields) {
      if (f.required && (values[f.key]?.trim().isEmpty ?? true)) {
        return false;
      }
    }
    return true;
  }

  List<String> get secretKeys => fields.where((f) => f.secret).map((f) => f.key).toList(growable: false);

  List<String> get plainKeys => fields.where((f) => !f.secret).map((f) => f.key).toList(growable: false);
}

final Map<MarketType, MarketInfo> kMarkets = {
  MarketType.googlePlay: MarketInfo(
    type: MarketType.googlePlay,
    displayName: 'Google Play',
    shortName: 'Google Play',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: const [
      CredentialFieldSpec(
        key: 'serviceAccountJson',
        label: '服务账号 JSON',
        secret: true,
        multiline: true,
        hint: '点击上方「导入服务账号 JSON」选择下载的 JSON 文件，或粘贴完整 JSON 内容',
      ),
    ],
    consoleUrlBuilder: (_) => 'https://play.google.com/console/',
    guideUrl: 'https://developers.google.com/android-publisher/getting_started',
    guideSteps: const [
      '启用 API：打开 Google Cloud Console（console.cloud.google.com），左上角选中项目，进入「API 和服务 → 库」，搜索并启用「Google Play Android Developer API」（即 Android Publisher API）。',
      '创建服务账号：左侧「IAM 和管理 → 服务账号」→「创建服务账号」，名称随意（如 play-publisher），点「创建并继续」，角色可留空，直接点「完成」。',
      '下载 JSON 密钥：在服务账号列表点进刚创建的账号 →「密钥」页签 →「添加密钥 → 创建新密钥」，类型选「JSON」后点「创建」，浏览器下载的 .json 文件就是服务账号密钥（只能下载一次，妥善保存）。',
      '关联 Cloud 项目：打开 Play Console →「设置 → API 访问权限」，确认已关联第 1 步启用 API 的同一个 Google Cloud 项目；未关联时按页面提示链接。',
      '授权服务账号：Play Console →「用户和权限 → 邀请新用户」，邮箱填写 JSON 中的 client_email；在「应用权限」选择目标应用（或所有应用），勾选「查看应用信息」及「管理测试轨道/管理生产轨道/管理应用」等发布权限，保存邀请。',
      '回到本工具点击「导入服务账号 JSON」选择下载的 JSON，保存后即可刷新正式版状态并在右侧 Google Play 栏上传 AAB。',
    ],
    guidePitfalls: const [
      '在 Google Cloud Console「API 和服务 → 库」中要搜并启用的是「Google Play Android Developer API」（即 Android Publisher API，服务名 androidpublisher.googleapis.com），名称不是 Android Publisher API；启用后可在「已启用的 API 和服务」中核对，并在左上角确认选中了正确的项目。搜错名称、启用错项目或未启用都会导致 403。',
      '报「Google Play 权限不足」时依次检查：① JSON 中的 client_email 是否已在 Play Console「用户和权限」被邀请并授权对应应用；② 第 1 步启用 API 的 Google Cloud 项目是否就是 Play Console「API 访问权限」里关联的项目；③ 是否授予了该应用的测试/生产轨道或应用管理权限。服务账号无需在 Google Cloud IAM 里分配角色。',
      '只启用了 API 但没有在 Play Console 邀请服务账号、或邀请时未勾选目标应用权限，都会返回 403；邀请后权限生效可能有几分钟延迟。',
      '先在 Play Console 创建应用并完成必要的应用资料与首次发布准备，否则上传会因应用未就绪被拒绝。',
      '换用其它 Google Cloud 项目或重新创建服务账号后，需重新下载对应的 JSON 并在 Play Console 授权新邮箱，不要混用旧项目密钥。',
      '本工具 Google Play 栏仅接收 AAB 并固定发布到正式版（production），与国内市场 APK 发布相互独立；轨道状态不等于审核结果，审核、托管发布和实际可用情况以 Play Console 为准。',
      '密钥当前未加密存储，导出的应用配置包含密钥，请妥善保管。不要导入不可信的 JSON。',
    ],
  ),
  MarketType.huawei: MarketInfo(
    type: MarketType.huawei,
    displayName: '华为应用市场',
    shortName: '华为',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(key: 'clientId', label: 'Client ID', required: true),
      CredentialFieldSpec(key: 'clientSecret', label: 'Client Secret', secret: true),
      CredentialFieldSpec(key: 'appId', label: 'App ID', required: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://developer.huawei.com/consumer/cn/service/josp/agc/index.html',
    guideUrl: 'https://developer.huawei.com/consumer/cn/doc/appgallery-connect-guides/agcapi-getstarted-0000001111845114',
    guideSteps: [
      '登录 HarmonyOS 开发者中心 → 开发者管理 →「ID、证书和Profile → 凭证 → 开发者级凭证 → API客户端凭证 → 创建」。',
      '项目保持 N/A（团队级），角色选「管理员」或「APP管理员」；创建后列表中的「客户端ID/凭证ID」即 Client ID，「密钥」即 Client Secret。',
      '在「我的应用」中打开对应应用，于应用信息页查看并复制 APP ID。',
    ],
    guidePitfalls: [
      '凭证类型选「开发者级凭证」：不要用「项目级凭证」——项目级凭证创建时项目只能选「云测试」、无法关联到 APP 对应项目，调用接口会报 HTTP 403。',
      '角色仅选「开发」也会 403，必须选「管理员」或「APP管理员」。',
      'Client ID 填凭证列表里的「客户端ID/凭证ID」，不是 APP ID；APP ID 在「我的应用」应用信息页单独获取。',
    ],
  ),
  MarketType.xiaomi: MarketInfo(
    type: MarketType.xiaomi,
    displayName: '小米应用商店',
    shortName: '小米',
    supportsStatusQuery: true,
    supportsUploadOnly: false,
    fields: [
      CredentialFieldSpec(key: 'userName', label: '小米账号(邮箱)', required: true, email: true, hint: '登录小米开发者站的邮箱（非手机号）'),
      CredentialFieldSpec(key: 'publicKey', label: '公钥', secret: true, multiline: true, fileDrop: true, hint: '拖入公钥 .cer 文件自动解析，或粘贴 PEM 公钥内容'),
      CredentialFieldSpec(key: 'privateKey', label: '私钥 / 访问密码', secret: true, multiline: true, hint: '重置私钥后填最新私钥整串；未重置过才填登录密码'),
    ],
    consoleUrlBuilder: (pkg) => 'https://dev.mi.com/',
    guideUrl: 'https://dev.mi.com/xiaomihyperos/documentation/detail?pId=1134',
    guideSteps: [
      '登录小米开放平台（dev.mi.com）→ 右上角「管理中心」→ 左侧菜单「应用服务 → 自动发布接口」。',
      '获取公钥：在页面「版本状态 → 获取公钥」点击「下载公钥文件」，将 .cer 文件直接拖入配置弹窗的「公钥」输入框即可自动解析；也可用文本编辑器打开复制内容粘贴。',
      '获取私钥：在「获取私钥」处点击「重置私钥」生成私钥字符串填入「私钥」；未重置过私钥时也可填开发者的登录密码。',
      '「小米账号」填写登录小米开发者站的邮箱（不是手机号/昵称）。',
    ],
    guidePitfalls: [
      '「自动发布接口」在管理中心左侧「应用服务」菜单下，不在应用管理或推送页。',
      '公钥不要手动改写：直接把下载的 .cer 文件拖入输入框即可；若手动复制，注意保留完整的 PEM 标记，标记缺空格或与内容粘连会导致解析失败。',
      '重置私钥后旧私钥立即失效，且作用于名下所有应用。',
      '报 -20014 密码错误时依次排查：①「小米账号」填的是否为开发者站登录邮箱（不要填手机号）；②「私钥」是否为最近一次「重置私钥」生成的整串（重置后旧私钥和登录密码都会失效）；③粘贴内容不要带空格、换行或引号。',
      '小米上传即提交审核，不支持仅上传；状态查询只能拿到线上最新版本，官方未开放审核中版本/审核状态接口。',
    ],
  ),
  MarketType.oppo: MarketInfo(
    type: MarketType.oppo,
    displayName: 'OPPO 软件商店',
    shortName: 'OPPO',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(
        key: 'clientId',
        label: 'Client ID',
        required: true,
        hint: '19位字符串（服务端应用分配，不是移动应用那行的8位id）',
      ),
      CredentialFieldSpec(key: 'clientSecret', label: 'Client Secret', secret: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://open.oppomobile.com/',
    guideUrl: 'https://open.oppomobile.com/new/developmentDoc/info?id=10998',
    guideSteps: [
      '用主账号（非子账号）登录 OPPO 开放平台 → 管理中心 → 顶部「产品」→「我的 API」。',
      '进入「客户端应用」（部分账号显示为「API 服务」），弹出「选择应用」窗口后切到「服务端应用」页签，点左下角「新建应用」并关联已有应用。',
      '复制服务端应用分配的 Client ID（19位）与 Client Secret（64位）。',
    ],
    guidePitfalls: [
      '必须用主账号/团队管理员登录，子账号可能没有入口或权限不足。',
      '「移动应用」页签那行的 id（如 8 位数字）是应用 AppID，ac 开头的是应用密钥，都不是 API 凭证；填了会报「Client Id应该包含19个字符」。',
      'Client ID 为19位字符串、Client Secret 为64位；同一套服务端应用凭证可关联多个应用复用。',
    ],
  ),
  MarketType.vivo: MarketInfo(
    type: MarketType.vivo,
    displayName: 'vivo 应用商店',
    shortName: 'VIVO',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(key: 'accessKey', label: 'Access Key', required: true),
      CredentialFieldSpec(key: 'accessSecret', label: 'Access Secret', secret: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://dev.vivo.com.cn/',
    guideUrl: 'https://dev.vivo.com.cn/documentCenter/doc/326',
    guideSteps: [
      '登录 vivo 开放平台，进入「管理中心 → 账号管理 → API 管理」。',
      '点击「立即开通」API 传包服务。',
      '复制平台分配的 access_key 与 access_secret。',
    ],
    guidePitfalls: [
      '需先点「立即开通」API 传包服务，未开通时没有凭证。',
      'Access Key / Access Secret 用 API 管理页分配的这组，不是开发者账号或应用 ID。',
      '查询接口有频率限制（约每分钟不超过 3 次），频繁刷新可能报错。',
    ],
  ),
  MarketType.honor: MarketInfo(
    type: MarketType.honor,
    displayName: '荣耀应用市场',
    shortName: '荣耀',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(key: 'clientId', label: 'Client ID', required: true),
      CredentialFieldSpec(key: 'clientSecret', label: 'Client Secret', secret: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://developer.honor.com/cn/',
    guideUrl: 'https://developer.honor.com/cn/doc/guides/101359',
    guideSteps: [
      '登录荣耀开发者服务平台，进入「管理中心 → 开放能力 → 凭证」。',
      '点击「申请凭证」，获取 client_id 与密钥（Client Secret）。',
      '需先在平台创建安卓应用并绑定包名；仅能操作当前账号下的应用。',
    ],
    guidePitfalls: [
      '荣耀不需要 App ID，只需 Client ID 与 Client Secret。',
      '未在平台创建应用并绑定包名时，无法上传或查询。',
    ],
  ),
  MarketType.tencent: MarketInfo(
    type: MarketType.tencent,
    displayName: '腾讯应用宝',
    shortName: '应用宝',
    supportsApi: false,
    supportsStatusQuery: false,
    supportsUploadOnly: false,
    fields: const [],
    consoleUrlBuilder: (_) => 'https://app.open.qq.com/',
    apiNotice:
        '应用宝暂未开放上传与状态查询 API，本工具暂不支持自动发布该市场。'
        '可点击「后台」在浏览器打开应用宝开发者后台，手动上传 APK 并查看审核状态；'
        '后续官方开放 API 后再接入自动发布。',
  ),
};

extension MarketTypeX on MarketType {
  MarketInfo get info => kMarkets[this]!;
  String get displayName => info.displayName;
  String get shortName => info.shortName;

  /// 稳定的持久化 key。
  String get storageKey => name;
}

/// 所有市场的固定展示顺序。
const List<MarketType> kApkMarkets = [
  MarketType.huawei,
  MarketType.xiaomi,
  MarketType.oppo,
  MarketType.vivo,
  MarketType.honor,
  MarketType.tencent,
];

const List<MarketType> kAllMarkets = [...kApkMarkets, MarketType.googlePlay];
