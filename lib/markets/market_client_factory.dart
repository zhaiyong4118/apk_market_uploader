import '../models/market_credential.dart';
import '../models/market_type.dart';
import 'honor_client.dart';
import 'huawei_client.dart';
import 'market_client.dart';
import 'oppo_client.dart';
import 'vivo_client.dart';
import 'xiaomi_client.dart';

/// 根据市场类型构建对应客户端。
MarketClient createMarketClient(
  MarketCredential credential, {
  required String packageName,
}) {
  switch (credential.type) {
    case MarketType.huawei:
      return HuaweiClient(credential, packageName: packageName);
    case MarketType.xiaomi:
      return XiaomiClient(credential, packageName: packageName);
    case MarketType.oppo:
      return OppoClient(credential, packageName: packageName);
    case MarketType.vivo:
      return VivoClient(credential, packageName: packageName);
    case MarketType.honor:
      return HonorClient(credential, packageName: packageName);
    case MarketType.tencent:
      throw UnsupportedError('应用宝暂未开放 API，请前往后台手动上传');
    case MarketType.googlePlay:
      throw UnsupportedError('Google Play 使用独立的 AAB 发布流程');
  }
}
