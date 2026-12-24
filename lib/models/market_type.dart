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
  ),
  MarketType.oppo: MarketInfo(
    type: MarketType.oppo,
    displayName: 'OPPO 软件商店',
    supportsStatusQuery: true,
    supportsUploadOnly: true,
    fields: [
      CredentialFieldSpec(key: 'clientId', label: 'Client ID', required: true),
      CredentialFieldSpec(
          key: 'clientSecret', label: 'Client Secret', secret: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://open.oppomobile.com/',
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
      CredentialFieldSpec(key: 'appId', label: 'App ID', required: true),
    ],
    consoleUrlBuilder: (pkg) => 'https://developer.honor.com/cn/',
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
