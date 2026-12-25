/// 支持的安卓应用市场。
enum MarketType { huawei, xiaomi, oppo, vivo, honor }

/// 单个凭证字段的定义。
class CredentialFieldSpec {
  const CredentialFieldSpec({
    required this.key,
    required this.label,
    this.required = true,
    this.secret = false,
    this.multiline = false,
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

  final String? hint;
}

/// 各市场的元信息:展示名、凭证字段、能力开关、后台地址。
class MarketInfo {
  const MarketInfo({
    required this.type,
    required this.displayName,
    required this.fields,
    required this.supportsStatusQuery,
    required this.supportsUploadOnly,
    required this.consoleUrlBuilder,
    this.guideUrl = '',
    this.guideSteps = const [],
  });

  final MarketType type;
  final String displayName;
  final List<CredentialFieldSpec> fields;

  /// b: 是否支持 API 查询审核状态(小米 = false)。
  final bool supportsStatusQuery;

  /// d: 是否支持"只上传不提审"(小米 = false)。
  final bool supportsUploadOnly;

  /// e: 生成跳转后台的 URL(可带包名定位)。
  final String Function(String? packageName) consoleUrlBuilder;

  /// 凭证配置的官方文档链接。
  final String guideUrl;

  /// 凭证获取步骤(展示在配置指引弹窗)。
  final List<String> guideSteps;

  /// 全部字段是否填写完整(仅校验 required 字段)。
  bool isComplete(Map<String, String> values) {
    for (final f in fields) {
      if (f.required && (values[f.key]?.trim().isEmpty ?? true)) {
        return false;
      }
    }
    return true;
  }

  List<String> get secretKeys =>
      fields.where((f) => f.secret).map((f) => f.key).toList(growable: false);

  List<String> get plainKeys =>
      fields.where((f) => !f.secret).map((f) => f.key).toList(growable: false);
}

final Map<MarketType, MarketInfo> kMarkets = {
  MarketType.huawei: MarketInfo(
    type: MarketType.huawei,
    displayName: '华为应用市场',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(key: 'clientId', label: 'Client ID', required: true),
      CredentialFieldSpec(
          key: 'clientSecret', label: 'Client Secret', secret: true),
      CredentialFieldSpec(key: 'appId', label: 'App ID', required: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://developer.huawei.com/consumer/cn/service/josp/agc/index.html',
    guideUrl:
        'https://developer.huawei.com/consumer/cn/doc/appgallery-connect-guides/agcapi-getstarted-0000001111845114',
    guideSteps: [
      '登录 HarmonyOS 开发者中心 → 开发者管理 →「ID、证书和Profile → 凭证 → 开发者级凭证 → API客户端凭证 → 创建」。',
      '项目保持 N/A（团队级），角色选「管理员」或「APP管理员」；创建后列表中的「客户端ID/凭证ID」即 Client ID，「密钥」即 Client Secret。',
      '在「我的应用」中打开对应应用，于应用信息页查看并复制 APP ID。',
      '注意：使用「项目级凭证」、项目未保持 N/A、或仅选「开发」角色，调用接口会返回 403。',
    ],
  ),
  MarketType.xiaomi: MarketInfo(
    type: MarketType.xiaomi,
    displayName: '小米应用商店',
    supportsStatusQuery: false,
    supportsUploadOnly: false,
    fields: [
      CredentialFieldSpec(
          key: 'userName', label: '小米账号(邮箱)', required: true),
      CredentialFieldSpec(
          key: 'publicKey',
          label: '公钥',
          secret: true,
          multiline: true,
          hint: '从开放平台下载的公钥内容'),
      CredentialFieldSpec(
          key: 'privateKey',
          label: '私钥 / 访问密码',
          secret: true,
          multiline: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://dev.mi.com/',
    guideUrl:
        'https://dev.mi.com/xiaomihyperos/documentation/detail?pId=1134',
    guideSteps: [
      '登录小米开放平台（dev.mi.com）→ 右上角「管理中心」→ 左侧菜单「应用服务 → 自动发布接口」。',
      '获取公钥：在页面「版本状态 → 获取公钥」点击「下载公钥文件」，用文本编辑器打开 .cer 文件并复制全部内容填入「公钥」。',
      '获取私钥：在「获取私钥」处点击「重置私钥」生成私钥字符串填入「私钥」；未重置过私钥时也可填开发者的登录密码。',
      '「小米账号」填写登录小米开放平台的邮箱；重置私钥后旧私钥立即失效，且作用于名下所有应用。',
      '小米仅支持上传并提交审核，不支持状态查询与仅上传。',
    ],
  ),
  MarketType.oppo: MarketInfo(
    type: MarketType.oppo,
    displayName: 'OPPO 软件商店',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(
        key: 'clientId',
        label: 'Client ID',
        required: true,
        hint: '19位字符串（弹窗左下角「新建应用」创建 API 客户端后分配）',
      ),
      CredentialFieldSpec(
          key: 'clientSecret', label: 'Client Secret', secret: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://open.oppomobile.com/',
    guideUrl: 'https://open.oppomobile.com/new/developmentDoc/info?id=10998',
    guideSteps: [
      '用主账号（非子账号）登录 OPPO 开放平台 → 管理中心 → 顶部「产品」→「我的 API」。',
      '在「客户端应用」（部分账号显示为「API 服务」）弹出「选择应用」窗口，点左下角「新建应用」。',
      '这里新建的是 API 客户端（可关联已有应用），不是再建商店应用；列表中已有应用那一行的 id/密钥是应用 AppID/应用密钥，不是 API 凭证。',
      '创建成功后平台会分配 Client ID（19位字符串）与 Client Secret（64位），复制填入。',
    ],
  ),
  MarketType.vivo: MarketInfo(
    type: MarketType.vivo,
    displayName: 'vivo 应用商店',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(key: 'accessKey', label: 'Access Key', required: true),
      CredentialFieldSpec(
          key: 'accessSecret', label: 'Access Secret', secret: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://dev.vivo.com.cn/',
    guideUrl: 'https://dev.vivo.com.cn/documentCenter/doc/326',
    guideSteps: [
      '登录 vivo 开放平台，进入「管理中心 → 账号管理 → API 管理」。',
      '点击「立即开通」API 传包服务。',
      '复制平台分配的 access_key 与 access_secret。',
    ],
  ),
  MarketType.honor: MarketInfo(
    type: MarketType.honor,
    displayName: '荣耀应用市场',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(key: 'clientId', label: 'Client ID', required: true),
      CredentialFieldSpec(
          key: 'clientSecret', label: 'Client Secret', secret: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://developer.honor.com/cn/',
    guideUrl: 'https://developer.honor.com/cn/doc/guides/101359',
    guideSteps: [
      '登录荣耀开发者服务平台，进入「管理中心 → 开放能力 → 凭证」。',
      '点击「申请凭证」，获取 client_id 与密钥（Client Secret）。',
      '需先在平台创建安卓应用并绑定包名；仅能操作当前账号下的应用。',
    ],
  ),
};

extension MarketTypeX on MarketType {
  MarketInfo get info => kMarkets[this]!;
  String get displayName => info.displayName;

  /// 稳定的持久化 key。
  String get storageKey => name;
}

/// 所有市场的固定展示顺序。
const List<MarketType> kAllMarkets = [
  MarketType.huawei,
  MarketType.xiaomi,
  MarketType.oppo,
  MarketType.vivo,
  MarketType.honor,
];
