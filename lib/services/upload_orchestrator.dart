import '../markets/market_client.dart';
import '../markets/market_client_factory.dart';
import '../models/app_profile.dart';
import '../models/apk_info.dart';
import '../models/market_type.dart';
import '../models/upload_task.dart';
import 'apk_inspector.dart';
import 'app_logger.dart';

/// 上传编排:对勾选市场并发执行"上传 ->(可选)提审",逐市场回调进度。
class UploadOrchestrator {
  UploadOrchestrator(this._inspector);

  final ApkInspector _inspector;

  /// [onTask] 每市场状态变化时回调(用于驱动 UI)。
  Future<void> run({
    required AppProfile profile,
    required List<MarketType> markets,
    required ApkInfo apk,
    required UploadMode mode,
    String? updateDesc,
    required void Function(UploadTask task) onTask,
  }) async {
    if (markets.any((m) => !kApkMarkets.contains(m))) {
      throw ArgumentError('Google Play 必须使用独立 AAB 发布流程');
    }
    if (markets.any((m) => !m.info.supportsApi)) {
      throw ArgumentError('所选市场暂未开放 API，仅支持前往后台手动上传');
    }
    if (!apk.filePath.toLowerCase().endsWith('.apk')) {
      throw ArgumentError('国内市场仅支持 APK 文件');
    }
    // 计算摘要(若上层未预置),供各市场复用,避免重复读大包。
    final prepared = await _ensureHashes(apk);
    AppLogger.instance.log(
      'upload',
      '开始 ${mode.name}: ${apk.versionName ?? '-'}(${apk.versionCode ?? '-'}) '
          '-> ${markets.map((m) => m.displayName).join('、')}',
    );

    final futures = <Future<void>>[];
    for (final m in markets) {
      final cred = profile.credential(m);
      if (!cred.isConfigured) continue;
      final client = createMarketClient(cred, packageName: profile.packageName);
      futures.add(_runOne(client, m, prepared, mode, updateDesc, onTask));
    }
    await Future.wait(futures);
  }

  Future<void> _runOne(
    MarketClient client,
    MarketType market,
    ApkInfo apk,
    UploadMode mode,
    String? updateDesc,
    void Function(UploadTask) onTask,
  ) async {
    void emit(UploadState state, {String? message}) {
      AppLogger.instance.log(
        'upload',
        '${market.displayName} ${state.name}'
            '${message == null ? '' : ': $message'}',
      );
      onTask(UploadTask(market: market, state: state, message: message));
    }

    try {
      emit(UploadState.uploading, message: '上传中…');
      final upload = await client.uploadApk(apk, updateDesc: updateDesc);
      if (!upload.ok) {
        emit(UploadState.failed, message: upload.error ?? '上传失败');
        return;
      }

      final shouldSubmit = mode == UploadMode.uploadAndSubmit || !client.supportsUploadOnly; // 小米上传即提交
      if (!shouldSubmit) {
        emit(UploadState.success, message: '已上传(未提交审核)');
        return;
      }

      emit(UploadState.submitting, message: '提交审核中…');
      final submit = await client.submitReview(updateDesc: updateDesc, upload: upload);
      if (submit.ok) {
        emit(UploadState.success, message: '已提交审核');
      } else {
        emit(UploadState.failed, message: submit.error ?? '提交失败');
      }
    } catch (e) {
      emit(UploadState.failed, message: _friendly(e));
    }
  }

  Future<ApkInfo> _ensureHashes(ApkInfo apk) async {
    if (apk.md5 != null && apk.sha256 != null) return apk;
    return apk.copyWith(
      md5: apk.md5 ?? await _inspector.computeMd5(apk.filePath),
      sha256: apk.sha256 ?? await _inspector.computeSha256(apk.filePath),
    );
  }

  String _friendly(Object e) {
    final s = e.toString();
    if (s.contains('SocketException') || s.contains('Failed host')) {
      return '网络错误:无法连接市场接口(检查网络/代理)';
    }
    return s.replaceFirst('Exception: ', '');
  }
}
