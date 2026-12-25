import 'market_type.dart';

/// 单个市场的凭证:所属市场 + 字段值。
///
/// 敏感字段实际存独立文件,非敏感字段存 JSON,加载时合并到 [fields]。
class MarketCredential {
  const MarketCredential({
    required this.type,
    this.fields = const {},
  });

  final MarketType type;

  /// key 见 [MarketInfo.fields];值为字符串(明文 + 已合并的敏感值)。
  final Map<String, String> fields;

  MarketInfo get info => type.info;

  /// 必填字段齐全即可用(无启用开关,填完即生效)。
  bool get isConfigured => info.isComplete(fields);

  /// 缺少的必填字段 key(空表示齐全)。
  List<String> get missingRequiredKeys => info.fields
      .where((f) => f.required && (fields[f.key]?.trim().isEmpty ?? true))
      .map((f) => f.key)
      .toList(growable: false);

  /// 缺少的必填字段展示名(用于提示用户具体缺哪一项)。
  List<String> get missingRequiredLabels => info.fields
      .where((f) => f.required && (fields[f.key]?.trim().isEmpty ?? true))
      .map((f) => f.label)
      .toList(growable: false);

  /// 是否填写过任意内容(用于区分"未配置"与"待完善")。
  bool get hasAnyValue =>
      fields.values.any((v) => v.trim().isNotEmpty);

  /// 已填写部分内容但必填不全。
  bool get isIncomplete => !isConfigured && hasAnyValue;

  String? value(String key) => fields[key];

  MarketCredential copyWith({
    Map<String, String>? fields,
  }) {
    return MarketCredential(
      type: type,
      fields: fields ?? this.fields,
    );
  }

  factory MarketCredential.empty(MarketType type) =>
      MarketCredential(type: type);

  /// 仅序列化非敏感字段(敏感值走独立文件,不落 JSON)。
  Map<String, dynamic> toPlainJson() => {
        'fields': {
          for (final k in info.plainKeys)
            if (fields[k] != null) k: fields[k],
        },
      };
}
