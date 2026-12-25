import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/app_state.dart';
import 'package:apk_market_uploader/models/apk_info.dart';
import 'package:apk_market_uploader/models/app_profile.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';

void main() {
  group('MarketInfo.isComplete', () {
    test('必填字段齐全才算完成(secret 字段也必填)', () {
      final huawei = MarketType.huawei.info;
      expect(
        huawei.isComplete({
          'clientId': 'a',
          'appId': 'b',
          'clientSecret': 'c',
        }),
        isTrue,
      );
      expect(huawei.isComplete({'clientId': 'a', 'appId': 'b'}), isFalse,
          reason: '缺少 clientSecret');
    });
  });

  group('AppState 上传判定', () {
    AppProfile profile() => AppProfile(
          packageName: 'com.demo.app',
          markets: {
            MarketType.huawei: MarketCredential(
              type: MarketType.huawei,
              fields: const {
                'clientId': 'a',
                'appId': 'b',
                'clientSecret': 'c',
              },
            ),
            MarketType.xiaomi: MarketCredential(
              type: MarketType.xiaomi,
              fields: const {
                'userName': 'u',
                'publicKey': 'p',
                'privateKey': 's',
              },
            ),
          },
        );

    test('未选 APK 不可上传', () {
      final state = AppState(
        profiles: [profile()],
        selectedPackageName: 'com.demo.app',
        selectedMarkets: {MarketType.huawei},
      );
      expect(state.canUpload, isFalse);
    });

    test('仅上传模式过滤掉不支持的市场(小米)', () {
      final state = AppState(
        profiles: [profile()],
        selectedPackageName: 'com.demo.app',
        apk: const ApkInfo(
          filePath: '/tmp/x.apk',
          fileName: 'x.apk',
          size: 1024,
        ),
        uploadOnly: true,
        selectedMarkets: {MarketType.huawei, MarketType.xiaomi},
      );
      expect(state.uploadableSelectedMarkets, [MarketType.huawei]);
    });

    test('可勾选市场只含已配置且符合模式的市场', () {
      final state = AppState(
        profiles: [profile()],
        selectedPackageName: 'com.demo.app',
        uploadOnly: true,
      );
      expect(state.selectableMarkets, {MarketType.huawei});
    });
  });
}
