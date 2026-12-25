import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apk_market_uploader/markets/google_play_publisher.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/androidpublisher/v3.dart' as play;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Client extends MockClient {
  _Client(super.handler);
  bool closed = false;
  @override
  void close() {
    closed = true;
    super.close();
  }
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

class _Server {
  final requests = <http.Request>[];
  List<Map<String, Object?>> releases = [];
  int? failStatus;
  String? failStep;
  String failMessage = 'SECRET_SERVER_DETAIL';
  bool loseCommitResponse = false;
  int? versionCode = 765;
  Map<String, dynamic>? updated;
  late final client = _Client((request) async {
    requests.add(request);
    final step = request.method == 'DELETE'
        ? 'delete'
        : request.url.path.endsWith(':commit')
        ? 'commit'
        : request.url.path.endsWith('/bundles')
        ? 'upload'
        : request.url.path.contains('/tracks/')
        ? request.method == 'GET'
              ? 'get'
              : 'update'
        : 'insert';
    if (step == 'commit' && loseCommitResponse) {
      throw http.ClientException('SECRET_TRANSPORT_DETAIL');
    }
    if (step == failStep) {
      return _json({
        'error': {'code': failStatus ?? 500, 'message': failMessage},
      }, failStatus ?? 500);
    }
    switch (step) {
      case 'insert':
        return _json({'id': 'edit-1'});
      case 'get':
        return _json({'track': 'internal', 'releases': releases});
      case 'upload':
        expect(request.bodyBytes, isNotEmpty);
        expect(request.url.path, startsWith('/upload/'));
        return _json({'versionCode': versionCode});
      case 'update':
        updated = jsonDecode(request.body) as Map<String, dynamic>;
        return _json(updated!);
      case 'commit':
        expect(request.url.queryParameters, isNot(contains('changesNotSentForReview')));
        expect(request.url.queryParameters['changesInReviewBehavior'], 'ERROR_IF_IN_REVIEW');
        return _json({'id': 'edit-1'});
      case 'delete':
        return http.Response('', 204);
      default:
        throw StateError('Unexpected request');
    }
  });

  GooglePlayPublisher publisher() => GooglePlayPublisher(
    authClientFactory: (credentials, scopes) async {
      expect(credentials.email, 'test@example.iam.gserviceaccount.com');
      expect(scopes, [play.AndroidPublisherApi.androidpublisherScope]);
      return client;
    },
  );

  List<String> get methods => requests.map((r) => r.method).toList();
}

void main() {
  late String credentials;
  const fixtureDirectory = '.thinkrail/context/_google_play_tests';
  const aabPath = '$fixtureDirectory/bundle.aab';
  const invalidAabPath = '$fixtureDirectory/not_bundle.aab';

  setUpAll(() async {
    credentials = jsonEncode({
      'type': 'service_account',
      'client_email': 'test@example.iam.gserviceaccount.com',
      'private_key': await File('test/fixtures/priv.pem').readAsString(),
      'token_uri': 'https://oauth2.googleapis.com/token',
    });
    await Directory(fixtureDirectory).create(recursive: true);
    final archive = Archive()..addFile(ArchiveFile('base/manifest/AndroidManifest.xml', 3, [1, 2, 3]));
    await File(aabPath).writeAsBytes(ZipEncoder().encode(archive)!);
    final apk = Archive()..addFile(ArchiveFile('AndroidManifest.xml', 3, [1, 2, 3]));
    await File(invalidAabPath).writeAsBytes(ZipEncoder().encode(apk)!);
  });

  Future<GooglePlayPublishResult> publish(
    _Server server, {
    GooglePlayReleaseOptions options = const GooglePlayReleaseOptions(),
    bool uploadOnly = false,
    String path = aabPath,
  }) => server.publisher().publish(
    packageName: 'com.example.app',
    serviceAccountJson: credentials,
    aabPath: path,
    releaseNotes: '修复问题',
    options: options,
    uploadOnly: uploadOnly,
  );

  Future<GooglePlayTrackStatus> query(_Server server) => server.publisher().queryTrack(
    packageName: 'com.example.app',
    serviceAccountJson: credentials,
  );

  test('query preserves all raw states, names, codes and notes and deletes edit', () async {
    final server = _Server()
      ..releases = [
        for (final state in ['draft', 'completed', 'inProgress', 'halted', 'futureState'])
          {
            'status': state,
            'name': 'Version',
            'versionCodes': ['12', '13'],
            'releaseNotes': [
              {'language': 'zh-CN', 'text': '说明'},
            ],
          },
      ];
    final status = await query(server);
    expect(status.found, isTrue);
    expect(status.track, 'production');
    expect(status.releases.map((r) => r.status), ['draft', 'completed', 'inProgress', 'halted', 'futureState']);
    expect(status.releases.first.name, 'Version');
    expect(status.releases.first.versionCodes, ['12', '13']);
    expect(status.releases.first.notes.single.text, '说明');
    expect(status.releases.first.notes.single.language, 'zh-CN');
    expect(server.methods, ['POST', 'GET', 'DELETE']);
    expect(server.client.closed, isTrue);
  });

  for (final step in ['insert', 'get']) {
    test('query $step 404 is not found, not a review state', () async {
      final server = _Server()
        ..failStep = step
        ..failStatus = 404;
      final result = await query(server);
      expect(result.found, isFalse);
      expect(result.releases, isEmpty);
      expect(server.methods, step == 'get' ? ['POST', 'GET', 'DELETE'] : ['POST']);
      expect(server.client.closed, isTrue);
    });
  }

  for (final draft in [true, false]) {
    test('publish commits ${draft ? 'draft' : 'completed'} with returned version code', () async {
      final server = _Server()
        ..releases = [
          {
            'status': 'completed',
            'versionCodes': ['1'],
          },
        ];
      final result = await publish(server, uploadOnly: draft);
      expect(result.status, draft ? 'draft' : 'completed');
      expect(result.versionCode, 765);
      expect(result.track, 'production');
      expect(server.methods, ['POST', 'GET', 'POST', 'PUT', 'POST']);
      final release = (server.updated!['releases'] as List).single as Map;
      expect(release['status'], result.status);
      expect(release['name'], '765');
      expect(release['versionCodes'], ['765']);
      expect(release, isNot(contains('userFraction')));
      expect(release['releaseNotes'], [
        {'language': 'zh-CN', 'text': '修复问题'},
      ]);
      expect(server.client.closed, isTrue);
    });
  }

  test('explicit draft option commits draft and omits rollout fraction', () async {
    final server = _Server();
    final result = await publish(server, options: const GooglePlayReleaseOptions(track: 'production', draft: true, rolloutFraction: 0.2));
    expect(result.status, 'draft');
    expect((server.updated!['releases'] as List).single, isNot(contains('userFraction')));
  });

  test('release name uses provided version name', () async {
    final server = _Server();
    await publish(server, options: const GooglePlayReleaseOptions(releaseName: '1.1.33'));
    final release = (server.updated!['releases'] as List).single as Map;
    expect(release['name'], '1.1.33');
  });

  test('production staged release sends inProgress and fraction', () async {
    final server = _Server();
    final result = await publish(
      server,
      options: const GooglePlayReleaseOptions(track: 'production', language: 'en-US', rolloutFraction: 0.15),
    );
    expect(result.status, 'inProgress');
    expect(server.updated!['track'], 'production');
    final release = (server.updated!['releases'] as List).single as Map;
    expect(release['userFraction'], 0.15);
    expect((release['releaseNotes'] as List).single['language'], 'en-US');
  });

  test('custom track with no releases can publish', () async {
    final server = _Server()
      ..failStep = 'get'
      ..failStatus = 404;
    final result = await publish(server, options: const GooglePlayReleaseOptions(track: 'closed-team'));
    expect(result.track, 'closed-team');
    expect(server.updated!['track'], 'closed-team');
  });

  for (final state in ['inProgress', 'halted']) {
    test('refuses existing $state before uploading and cleans up', () async {
      final server = _Server()
        ..releases = [
          {'status': 'completed'},
          {'status': state},
        ];
      await expectLater(publish(server), throwsA(isA<GooglePlayPublisherException>()));
      expect(server.methods, ['POST', 'GET', 'DELETE']);
      expect(server.client.closed, isTrue);
    });
  }

  test('existing draft is replaced by new upload', () async {
    final server = _Server()
      ..releases = [
        {'status': 'completed', 'versionCodes': ['1']},
        {'status': 'draft', 'versionCodes': ['2']},
      ];
    final result = await publish(server, uploadOnly: true);
    expect(result.status, 'draft');
    expect(server.methods, ['POST', 'GET', 'POST', 'PUT', 'POST']);
    final releases = server.updated!['releases'] as List;
    expect(releases, hasLength(1));
    expect((releases.single as Map)['status'], 'draft');
    expect((releases.single as Map)['versionCodes'], ['765']);
  });

  for (final step in ['insert', 'get', 'upload', 'update', 'commit']) {
    test('$step API failure is safe, not retried, and edit cleaned up', () async {
      final server = _Server()
        ..failStep = step
        ..failStatus = 403;
      await expectLater(publish(server), throwsA(isA<GooglePlayPublisherException>().having((e) => e.message, 'safe message', isNot(contains('SECRET')))));
      expect(server.requests.where((r) => r.url.path.endsWith(':commit')).length, step == 'commit' ? 1 : 0);
      expect(server.methods.where((m) => m == 'DELETE').length, step == 'insert' ? 0 : 1);
      expect(server.client.closed, isTrue);
    });
  }

  test('lost commit response is explicitly ambiguous, not retried', () async {
    final server = _Server()..loseCommitResponse = true;
    await expectLater(
      publish(server),
      throwsA(isA<GooglePlayPublisherException>().having((e) => e.commitMayHaveSucceeded, 'ambiguous', isTrue).having((e) => e.message, 'safe', isNot(contains('SECRET')))),
    );
    expect(server.methods, ['POST', 'GET', 'POST', 'PUT', 'POST', 'DELETE']);
    expect(server.client.closed, isTrue);
  });

  test('commit server failure is also ambiguous and never retried', () async {
    final server = _Server()
      ..failStep = 'commit'
      ..failStatus = 503;
    await expectLater(publish(server), throwsA(isA<GooglePlayPublisherException>().having((e) => e.commitMayHaveSucceeded, 'ambiguous', isTrue)));
    expect(server.methods, ['POST', 'GET', 'POST', 'PUT', 'POST', 'DELETE']);
    expect(server.client.closed, isTrue);
  });

  test('query permission error cleans edit and closes client', () async {
    final server = _Server()
      ..failStep = 'get'
      ..failStatus = 403;
    await expectLater(query(server), throwsA(isA<GooglePlayPublisherException>().having((e) => e.message, 'safe permission hint', contains('权限'))));
    expect(server.methods, ['POST', 'GET', 'DELETE']);
    expect(server.client.closed, isTrue);
  });

  test('403 server detail selects targeted hint without leaking raw detail', () async {
    final unlinked = _Server()
      ..failStep = 'get'
      ..failStatus = 403
      ..failMessage = 'The project id used to call the Google Play Developer API has not been linked in the Google Play Developer console.';
    await expectLater(query(unlinked), throwsA(isA<GooglePlayPublisherException>().having((e) => e.message, 'unlinked hint', contains('项目未关联'))));
    final denied = _Server()
      ..failStep = 'get'
      ..failStatus = 403
      ..failMessage = 'The caller does not have permission';
    await expectLater(query(denied), throwsA(isA<GooglePlayPublisherException>().having((e) => e.message, 'denied hint', contains('client_email'))));
    final noApp = _Server()
      ..failStep = 'get'
      ..failStatus = 403
      ..failMessage = 'This user does not have access to the app';
    await expectLater(query(noApp), throwsA(isA<GooglePlayPublisherException>().having((e) => e.message, 'app hint', contains('未授权该应用'))));
  });

  test('missing upload version code aborts before track update', () async {
    final server = _Server()..versionCode = null;
    await expectLater(publish(server), throwsA(isA<GooglePlayPublisherException>()));
    expect(server.methods, ['POST', 'GET', 'POST', 'DELETE']);
  });

  test('cleanup failure does not replace query result', () async {
    final server = _Server()..failStep = 'delete';
    expect((await query(server)).found, isTrue);
    expect(server.client.closed, isTrue);
  });

  test('cleanup failure does not replace original release conflict', () async {
    final server = _Server()
      ..failStep = 'delete'
      ..releases = [
        {'status': 'inProgress'},
      ];
    await expectLater(publish(server), throwsA(isA<GooglePlayPublisherException>().having((e) => e.message, 'conflict retained', contains('已有'))));
    expect(server.client.closed, isTrue);
  });

  test('APK extension and APK zip structure rejected before auth', () async {
    for (final path in ['not.apk', invalidAabPath, '$fixtureDirectory/missing.aab']) {
      final server = _Server();
      await expectLater(publish(server, path: path), throwsA(isA<GooglePlayPublisherException>()));
      expect(server.requests, isEmpty);
    }
  });

  test('options validate track, language, finite strict fraction and production only', () {
    const GooglePlayReleaseOptions().validate();
    for (final options in [
      const GooglePlayReleaseOptions(track: ' '),
      const GooglePlayReleaseOptions(language: 'zh_CN'),
      const GooglePlayReleaseOptions(language: ''),
      const GooglePlayReleaseOptions(track: 'internal', rolloutFraction: 0.1),
      for (final value in [0.0, 1.0, -0.1, double.nan, double.infinity]) GooglePlayReleaseOptions(track: 'production', rolloutFraction: value),
    ]) {
      expect(options.validate, throwsA(isA<GooglePlayPublisherException>()));
    }
  });

  test('credentials require service_account/email/key and forbid custom token endpoints', () {
    final valid = jsonDecode(credentials) as Map<String, dynamic>;
    for (final json in [
      'not json',
      '[]',
      for (final changes in [
        {'type': 'authorized_user'},
        {'client_email': 123},
        {'private_key': ''},
        {'private_key': 'SECRET_INVALID_KEY'},
        {'token_uri': 'https://attacker.example/token'},
        {'token_uri': 'https://oauth2.googleapis.com/token?override=1'},
        {'token_uri': null},
        {'universe_domain': 'attacker.example'},
      ])
        jsonEncode({...valid, ...changes}),
    ]) {
      expect(() => GooglePlayPublisher.validateServiceAccountJson(json), throwsA(isA<GooglePlayPublisherException>().having((e) => e.message, 'safe', isNot(contains('SECRET')))));
    }
    final withoutUri = {...valid}..remove('token_uri');
    expect(GooglePlayPublisher.validateServiceAccountJson(jsonEncode(withoutUri)).email, 'test@example.iam.gserviceaccount.com');
  });

  test('queries for the same app serialize edit lifetimes', () async {
    final firstReachedTrack = Completer<void>();
    final releaseFirst = Completer<void>();
    var authentications = 0;
    final events = <String>[];
    final publisher = GooglePlayPublisher(
      authClientFactory: (_, _) async {
        final number = ++authentications;
        return MockClient((request) async {
          if (request.method == 'DELETE') {
            events.add('delete-$number');
            return http.Response('', 204);
          }
          if (request.url.path.contains('/tracks/')) {
            if (number == 1) {
              firstReachedTrack.complete();
              await releaseFirst.future;
            }
            return _json({'track': 'internal', 'releases': []});
          }
          events.add('insert-$number');
          return _json({'id': 'edit-$number'});
        });
      },
    );
    Future<GooglePlayTrackStatus> run() => publisher.queryTrack(
      packageName: 'com.example.app',
      serviceAccountJson: credentials,
    );
    final first = run();
    await firstReachedTrack.future;
    final second = run();
    await Future<void>.delayed(Duration.zero);
    expect(authentications, 1);
    releaseFirst.complete();
    await Future.wait([first, second]);
    expect(events, ['insert-1', 'delete-1', 'insert-2', 'delete-2']);
  });

  test('failed operation releases its edit lock', () async {
    var attempts = 0;
    final publisher = GooglePlayPublisher(
      authClientFactory: (_, _) async {
        if (++attempts == 1) throw StateError('auth failed');
        return MockClient((request) async {
          if (request.method == 'DELETE') return http.Response('', 204);
          if (request.url.path.contains('/tracks/')) return _json({'releases': []});
          return _json({'id': 'edit-2'});
        });
      },
    );
    Future<GooglePlayTrackStatus> run() => publisher.queryTrack(
      packageName: 'com.example.app',
      serviceAccountJson: credentials,
    );
    await expectLater(run(), throwsA(isA<GooglePlayPublisherException>()));
    expect((await run()).releases, isEmpty);
  });

  test('auth factory failure is sanitized', () async {
    final publisher = GooglePlayPublisher(authClientFactory: (_, _) async => throw StateError('SECRET_AUTH_DETAIL'));
    await expectLater(
      publisher.queryTrack(packageName: 'com.example.app', serviceAccountJson: credentials),
      throwsA(isA<GooglePlayPublisherException>().having((e) => e.message, 'safe', isNot(contains('SECRET')))),
    );
  });
}
