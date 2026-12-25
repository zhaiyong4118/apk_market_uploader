import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:apk_market_uploader/models/app_profile.dart';
import 'package:apk_market_uploader/models/market_credential.dart';
import 'package:apk_market_uploader/models/market_type.dart';
import 'package:apk_market_uploader/storage/profile_repository.dart';
import 'package:apk_market_uploader/storage/secret_store.dart';

void main() {
  late Directory dir;
  late ProfileRepository repo;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('apk_market_uploader_test');
    repo = ProfileRepository(SecretStore(baseDir: dir), baseDir: dir);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('敏感字段落独立文件,重载后凭证齐全', () async {
    final profile = AppProfile(
      packageName: 'com.bjtxts.skyward',
      displayName: '行者Adventure',
      markets: {
        MarketType.honor: const MarketCredential(
          type: MarketType.honor,
          fields: {'clientId': 'cid', 'clientSecret': 'sec'},
        ),
      },
    );

    await repo.saveAll([profile]);

    final plain = jsonDecode(
      File('${dir.path}/app_profiles.json').readAsStringSync(),
    ) as List;
    expect(
      (plain.single as Map)['markets']['honor']['fields'],
      {'clientId': 'cid'},
      reason: '明文配置不得包含 clientSecret',
    );
    final secrets = jsonDecode(
      File('${dir.path}/market_credentials.json').readAsStringSync(),
    ) as Map;
    expect(secrets['com.bjtxts.skyward::honor']['clientSecret'], 'sec');

    final reloaded = (await repo.loadAll()).single;
    final cred = reloaded.credential(MarketType.honor);
    expect(cred.fields['clientId'], 'cid');
    expect(cred.fields['clientSecret'], 'sec');
    expect(cred.isConfigured, isTrue);
    expect(cred.missingRequiredLabels, isEmpty);
  });

  test('启用但缺必填项时指出缺哪一项', () {
    final profile = AppProfile(
      packageName: 'com.demo.app',
      markets: {
        MarketType.honor: const MarketCredential(
          type: MarketType.honor,
          fields: {'clientId': 'cid'},
        ),
      },
    );
    final cred = profile.credential(MarketType.honor);
    expect(cred.isConfigured, isFalse);
    expect(cred.isIncomplete, isTrue);
    expect(cred.missingRequiredLabels, ['Client Secret']);
  });

  test('清空敏感字段后写回会删除旧值', () async {
    final withSecret = AppProfile(
      packageName: 'com.demo.app',
      markets: {
        MarketType.honor: const MarketCredential(
          type: MarketType.honor,
          fields: {'clientId': 'cid', 'clientSecret': 'sec'},
        ),
      },
    );
    await repo.saveAll([withSecret]);
    await repo.saveAll([
      withSecret.withCredential(
        MarketType.honor,
        const MarketCredential(
          type: MarketType.honor,
          fields: {'clientId': 'cid'},
        ),
      ),
    ]);
    final cred = (await repo.loadAll()).single.credential(MarketType.honor);
    expect(cred.fields.containsKey('clientSecret'), isFalse);
    expect(cred.isConfigured, isFalse);
  });

  test('upsertProfile 覆盖同名配置并清理被移除市场的敏感字段', () async {
    await repo.upsertProfile(AppProfile(
      packageName: 'com.demo.app',
      markets: {
        MarketType.huawei: const MarketCredential(
          type: MarketType.huawei,
          fields: {'clientId': 'cid', 'clientSecret': 'old', 'appId': 'app'},
        ),
        MarketType.honor: const MarketCredential(
          type: MarketType.honor,
          fields: {'clientId': 'hcid', 'clientSecret': 'hsec'},
        ),
      },
    ));
    await repo.upsertProfile(AppProfile(
      packageName: 'com.demo.app',
      displayName: '新名称',
      markets: {
        MarketType.huawei: const MarketCredential(
          type: MarketType.huawei,
          fields: {'clientId': 'cid2', 'clientSecret': 'new', 'appId': 'app'},
        ),
      },
    ));

    final all = await repo.loadAll();
    expect(all, hasLength(1));
    final p = all.single;
    expect(p.displayName, '新名称');
    expect(p.credential(MarketType.huawei).fields['clientSecret'], 'new');
    expect(p.markets.containsKey(MarketType.honor), isFalse);
    final secrets = jsonDecode(
      File('${dir.path}/market_credentials.json').readAsStringSync(),
    ) as Map;
    expect(secrets['com.demo.app::honor'], isNull,
        reason: '被移除市场的敏感字段应清理');
  });

  test('完全未填写凭证的市场既未配置也不算待完善', () {
    final cred = const MarketCredential(type: MarketType.huawei);
    expect(cred.isConfigured, isFalse);
    expect(cred.isIncomplete, isFalse);
  });
}
