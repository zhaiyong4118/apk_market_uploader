import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:googleapis/androidpublisher/v3.dart' as play;
import 'package:googleapis_auth/auth_io.dart' as auth;
import 'package:http/http.dart' as http;

import '../models/google_play_release.dart';

export '../models/google_play_release.dart';

typedef GooglePlayAuthClientFactory = Future<http.Client> Function(
  auth.ServiceAccountCredentials credentials,
  List<String> scopes,
);

/// Standalone AAB publisher; deliberately not a MarketClient (APK pipeline).
/// Every operation owns and closes the client returned by its auth factory.
class GooglePlayPublisher {
  GooglePlayPublisher({GooglePlayAuthClientFactory? authClientFactory}) : _authClientFactory = authClientFactory ?? _authenticate;

  final GooglePlayAuthClientFactory _authClientFactory;
  final Map<String, Future<void>> _pendingEdits = {};

  // Creating an edit invalidates another edit for the same user/application.
  Future<T> _withEditLock<T>(String packageName, Future<T> Function() action) async {
    final previous = _pendingEdits[packageName] ?? Future<void>.value();
    final released = Completer<void>();
    _pendingEdits[packageName] = released.future;
    await previous;
    try {
      return await action();
    } finally {
      released.complete();
      if (identical(_pendingEdits[packageName], released.future)) {
        _pendingEdits.remove(packageName);
      }
    }
  }

  static Future<http.Client> _authenticate(
    auth.ServiceAccountCredentials credentials,
    List<String> scopes,
  ) => auth.clientViaServiceAccount(credentials, scopes);

  /// Validates locally without contacting Google. Untrusted JSON endpoint and
  /// universe overrides are never passed through to the authentication library.
  static auth.ServiceAccountCredentials validateServiceAccountJson(String json) {
    try {
      final value = jsonDecode(json);
      if (value is! Map<String, dynamic> ||
          value['type'] != 'service_account' ||
          value['client_email'] is! String ||
          !(value['client_email'] as String).contains('@') ||
          value['private_key'] is! String ||
          (value['private_key'] as String).trim().isEmpty ||
          (value.containsKey('token_uri') && value['token_uri'] != 'https://oauth2.googleapis.com/token') ||
          (value.containsKey('universe_domain') && value['universe_domain'] != 'googleapis.com') ||
          (value.containsKey('client_id') && value['client_id'] is! String)) {
        throw const FormatException();
      }
      return auth.ServiceAccountCredentials.fromJson({
        'type': 'service_account',
        'client_id': value['client_id'] ?? '',
        'client_email': value['client_email'],
        'private_key': value['private_key'],
      });
    } catch (_) {
      throw const GooglePlayPublisherException(
        '服务账号 JSON 无效：请使用 Google 导出的 service_account 凭据、有效邮箱和私钥，且勿修改授权地址。',
      );
    }
  }

  Future<GooglePlayTrackStatus> queryTrack({
    required String packageName,
    required String serviceAccountJson,
    GooglePlayReleaseOptions options = const GooglePlayReleaseOptions(),
  }) => _withEditLock(
    packageName,
    () => _queryTrack(
      packageName: packageName,
      serviceAccountJson: serviceAccountJson,
      options: options,
    ),
  );

  Future<GooglePlayTrackStatus> _queryTrack({
    required String packageName,
    required String serviceAccountJson,
    GooglePlayReleaseOptions options = const GooglePlayReleaseOptions(),
  }) async {
    _validateTarget(packageName, options);
    final credentials = validateServiceAccountJson(serviceAccountJson);
    http.Client? client;
    play.AndroidPublisherApi? api;
    String? editId;
    try {
      client = await _authClientFactory(credentials, [play.AndroidPublisherApi.androidpublisherScope]);
      api = play.AndroidPublisherApi(client);
      editId = _editId(await api.edits.insert(play.AppEdit(), packageName));
      final track = await api.edits.tracks.get(packageName, editId, options.track);
      return GooglePlayTrackStatus(
        track: options.track,
        releases: List.unmodifiable((track.releases ?? []).map(_release)),
      );
    } on play.DetailedApiRequestError catch (error) {
      if (error.status == 404) {
        return GooglePlayTrackStatus(track: options.track, found: false);
      }
      throw _safeFailure(error);
    } catch (error) {
      throw _safeFailure(error);
    } finally {
      await _deleteEdit(api, packageName, editId);
      client?.close();
    }
  }

  Future<GooglePlayPublishResult> publish({
    required String packageName,
    required String serviceAccountJson,
    required String aabPath,
    String releaseNotes = '',
    GooglePlayReleaseOptions options = const GooglePlayReleaseOptions(),
    bool uploadOnly = false,
  }) => _withEditLock(
    packageName,
    () => _publish(
      packageName: packageName,
      serviceAccountJson: serviceAccountJson,
      aabPath: aabPath,
      releaseNotes: releaseNotes,
      options: options,
      uploadOnly: uploadOnly,
    ),
  );

  Future<GooglePlayPublishResult> _publish({
    required String packageName,
    required String serviceAccountJson,
    required String aabPath,
    String releaseNotes = '',
    GooglePlayReleaseOptions options = const GooglePlayReleaseOptions(),
    bool uploadOnly = false,
  }) async {
    _validateTarget(packageName, options);
    final credentials = validateServiceAccountJson(serviceAccountJson);
    final file = await _validateAab(aabPath);
    http.Client? client;
    play.AndroidPublisherApi? api;
    String? editId;
    var committed = false;
    var committing = false;
    try {
      client = await _authClientFactory(credentials, [play.AndroidPublisherApi.androidpublisherScope]);
      api = play.AndroidPublisherApi(client);
      editId = _editId(await api.edits.insert(play.AppEdit(), packageName));
      play.Track? existing;
      try {
        existing = await api.edits.tracks.get(packageName, editId, options.track);
      } on play.DetailedApiRequestError catch (error) {
        if (error.status != 404) rethrow;
      }
      if ((existing?.releases ?? []).any(
        (release) => const {'draft', 'inProgress', 'halted'}.contains(release.status),
      )) {
        throw const GooglePlayPublisherException('目标轨道已有草稿、进行中或已暂停的发布，请先在 Play Console 处理，避免覆盖。');
      }
      final bundle = await api.edits.bundles.upload(
        packageName,
        editId,
        uploadMedia: play.Media(file.openRead(), await file.length(), contentType: 'application/octet-stream'),
      );
      final versionCode = bundle.versionCode;
      if (versionCode == null || versionCode <= 0) {
        throw const GooglePlayPublisherException('Google Play 未返回有效的 AAB versionCode，未提交发布。');
      }
      final status = uploadOnly || options.draft
          ? 'draft'
          : options.rolloutFraction != null
          ? 'inProgress'
          : 'completed';
      await api.edits.tracks.update(
        play.Track(
          track: options.track,
          releases: [
            play.TrackRelease(
              status: status,
              versionCodes: ['$versionCode'],
              userFraction: status == 'inProgress' ? options.rolloutFraction : null,
              releaseNotes: releaseNotes.isEmpty ? null : [play.LocalizedText(language: options.language, text: releaseNotes)],
            ),
          ],
        ),
        packageName,
        editId,
        options.track,
      );
      committing = true;
      // Preserve an existing review instead of silently cancelling/resubmitting it.
      await api.edits.commit(packageName, editId, changesInReviewBehavior: 'ERROR_IF_IN_REVIEW');
      committed = true;
      return GooglePlayPublishResult(track: options.track, versionCode: versionCode, status: status);
    } catch (error) {
      if (committing && (error is! play.DetailedApiRequestError || error.status == null || error.status == 408 || error.status! >= 500)) {
        throw const GooglePlayPublisherException(
          '提交结果不明，可能已成功。请先在 Play Console 核实，勿直接重试发布。',
          commitMayHaveSucceeded: true,
        );
      }
      throw _safeFailure(error);
    } finally {
      if (!committed) await _deleteEdit(api, packageName, editId);
      client?.close();
    }
  }

  static void _validateTarget(String packageName, GooglePlayReleaseOptions options) {
    options.validate();
    if (packageName.trim().isEmpty) {
      throw const GooglePlayPublisherException('请填写 Google Play 应用包名。');
    }
  }

  static Future<File> _validateAab(String path) async {
    if (!path.toLowerCase().endsWith('.aab')) {
      throw const GooglePlayPublisherException('Google Play 仅支持 AAB 文件。');
    }
    InputFileStream? input;
    try {
      final file = File(path);
      input = InputFileStream(path);
      final archive = ZipDecoder().decodeBuffer(input);
      final manifest = archive.findFile('base/manifest/AndroidManifest.xml');
      if (manifest == null || !manifest.isFile || manifest.size == 0) {
        throw const FormatException();
      }
      return file;
    } catch (_) {
      throw const GooglePlayPublisherException('无法读取有效 AAB：ZIP 中必须包含 base/manifest/AndroidManifest.xml。');
    } finally {
      try {
        await input?.close();
      } catch (_) {
        // Do not expose local paths or replace the validation error.
      }
    }
  }

  static String _editId(play.AppEdit edit) {
    if (edit.id == null || edit.id!.isEmpty) {
      throw const GooglePlayPublisherException('Google Play 未返回有效的编辑会话。');
    }
    return edit.id!;
  }

  static GooglePlayRelease _release(play.TrackRelease release) => GooglePlayRelease(
    status: release.status,
    name: release.name,
    versionCodes: List.unmodifiable(release.versionCodes ?? []),
    userFraction: release.userFraction,
    notes: List.unmodifiable((release.releaseNotes ?? []).map((note) => GooglePlayReleaseNote(language: note.language, text: note.text))),
  );

  static Future<void> _deleteEdit(play.AndroidPublisherApi? api, String packageName, String? editId) async {
    if (api == null || editId == null) return;
    try {
      await api.edits.delete(packageName, editId);
    } catch (_) {
      // Best effort: never replace the original error or retry a commit.
    }
  }

  static GooglePlayPublisherException _safeFailure(Object error) {
    if (error is GooglePlayPublisherException) return error;
    if (error is play.DetailedApiRequestError) {
      final message = switch (error.status) {
        400 => 'Google Play 拒绝请求，请检查 AAB、轨道和应用资料，并在 Play Console 核实发布要求。',
        401 => 'Google Play 授权失败，请检查服务账号凭据。',
        403 => 'Google Play 权限不足，请检查 Android Publisher API 和 Play Console 服务账号权限。',
        404 => 'Google Play 未找到应用或目标轨道，请先在 Play Console 创建应用并核对包名和轨道。',
        409 => 'Google Play 编辑冲突，请先在 Play Console 核实当前发布。',
        429 => 'Google Play 请求过于频繁，请稍后核实状态再操作。',
        _ => 'Google Play 服务请求失败，请在 Play Console 核实状态后再操作。',
      };
      return GooglePlayPublisherException(message);
    }
    return const GooglePlayPublisherException('Google Play 授权、网络或文件操作失败，请检查凭据、网络和文件后重试。');
  }
}
