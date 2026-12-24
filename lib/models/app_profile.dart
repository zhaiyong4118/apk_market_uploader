import 'market_credential.dart';
import 'market_type.dart';

/// 以包名为维度的应用配置,聚合各市场凭证。
class AppProfile {
  const AppProfile({
    required this.packageName,
    this.displayName = '',
    Map<MarketType, MarketCredential> markets = const {},
  }) : _markets = markets;

  /// 唯一键。
  final String packageName;

  /// 便于识别的应用名。
  final String displayName;

  final Map<MarketType, MarketCredential> _markets;

  Map<MarketType, MarketCredential> get markets => Map.unmodifiable(_markets);

  MarketCredential credential(MarketType type) =>
      _markets[type] ?? MarketCredential.empty(type);

  /// 已配置(启用+凭证齐全)的市场。
  List<MarketType> get configuredMarkets => kAllMarkets
      .where((m) => credential(m).isConfigured)
      .toList(growable: false);

  AppProfile copyWith({
    String? packageName,
    String? displayName,
    Map<MarketType, MarketCredential>? markets,
  }) {
    return AppProfile(
      packageName: packageName ?? this.packageName,
      displayName: displayName ?? this.displayName,
      markets: markets ?? _markets,
    );
  }

  AppProfile withCredential(MarketType type, MarketCredential credential) {
    final next = Map<MarketType, MarketCredential>.from(_markets);
    next[type] = credential;
    return copyWith(markets: next);
  }

  Map<String, dynamic> toPlainJson() => {
        'packageName': packageName,
        'displayName': displayName,
        'markets': {
          for (final e in _markets.entries) e.key.storageKey: e.value.toPlainJson(),
        },
      };
}
