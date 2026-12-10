import 'dart:typed_data';

import 'package:bilireader/core/auth/auth_session_manager.dart';
import 'package:bilireader/core/constants/api_constants.dart';
import 'package:bilireader/core/network/dio_client.dart';
import 'package:bilireader/core/network/interceptors/package_name_interceptor.dart';
import 'package:bilireader/core/version/data/in_memory_app_version_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_stores.dart';

/// 裝名頭攔截器：白名單命中補送 X-App-Package-Name，
/// 比對規則與白名單逐條對照官方 1.9.6 AppPackageInterceptor.java
///（22/:28-29/:38-46/:48-52/:83-96）。全部走假適配器，不連外。

/// 記錄每筆請求標頭的假適配器。
class _RecordingAdapter implements HttpClientAdapter {
  final List<({String path, Map<String, dynamic> headers})> requests =
      <({String path, Map<String, dynamic> headers})>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add((
      path: options.uri.toString(),
      headers: Map<String, dynamic>.from(options.headers),
    ));
    return ResponseBody.fromString(
      '{"code":200,"message":"ok","data":{}}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 以正式 buildDioClient 起鏈（與生產同順序），只換假適配器與記憶體 store。
Future<({Dio dio, _RecordingAdapter adapter})> _boot() async {
  final AuthSessionManager session = AuthSessionManager(
    tokenStore: FakeTokenStore(),
    sessionStore: FakeSessionStore(),
  );
  await session.load();
  final _RecordingAdapter adapter = _RecordingAdapter();
  final Dio dio = buildDioClient(
    session: session,
    versionStore: InMemoryAppVersionStore(),
    onAuthFailure: (int code) {},
  );
  dio.httpClientAdapter = adapter;
  return (dio: dio, adapter: adapter);
}

void main() {
  group('normalizePath（官方 :38-46）', () {
    test('第一個 /client/ 起截（前面有 /phone/api/ 前綴）', () {
      expect(
        PackageNameInterceptor.normalizePath(
          '/phone/api/client/bilinovel/novel/getchapter',
        ),
        '/client/bilinovel/novel/getchapter',
      );
    });

    test('錨點重複出現以第一個為準', () {
      expect(
        PackageNameInterceptor.normalizePath('/client/x/client/y'),
        '/client/x/client/y',
      );
    });

    test('無 /client/ 錨點 → 原樣回傳（對白名單自然不命中）', () {
      expect(PackageNameInterceptor.normalizePath('/other/path'), '/other/path');
    });
  });

  group('requiresPackageName（官方 :48-52＝READING ∪ REWARD）', () {
    test('白名單四路徑全命中', () {
      for (final String p in ApiConstants.packageNamePaths) {
        expect(
          PackageNameInterceptor.requiresPackageName('/phone/api$p'),
          isTrue,
          reason: p,
        );
      }
    });

    test('白名單外不命中（含相近字串與大小寫變體）', () {
      for (final String p in <String>[
        '/client/bilinovel/novel/searchNovel',
        '/client/bilinovel/novel/getchapterx',
        '/client/bilinovel/novel/getChapter', // 官方比對為精確大小寫
        '/client/bilinovel/ads/reward/other',
      ]) {
        expect(
          PackageNameInterceptor.requiresPackageName(p),
          isFalse,
          reason: p,
        );
      }
    });
  });

  group('鏈上行為（buildDioClient 正式順序）', () {
    test('getchapter → 送裝名頭（實證路徑）', () async {
      final ({Dio dio, _RecordingAdapter adapter}) chain = await _boot();
      await chain.dio.post<dynamic>(ApiPaths.novelInfo); // 先一筆非白名單
      await chain.dio.post<dynamic>(
        'client/bilinovel/novel/getchapter',
        data: <String, dynamic>{'articleid': 1},
      );
      expect(chain.adapter.requests[0].headers['X-App-Package-Name'], isNull);
      expect(
        chain.adapter.requests[1].headers['X-App-Package-Name'],
        'com.linovelib.bilinovel',
      );
    });

    test('getNovelText 帶 query 參數仍命中（官方比對 query 已剝除）', () async {
      final ({Dio dio, _RecordingAdapter adapter}) chain = await _boot();
      await chain.dio.get<dynamic>(
        ApiPaths.novelText,
        queryParameters: <String, dynamic>{'articleid': 1, 'chapterid': 2},
      );
      expect(chain.adapter.requests.single.path, contains('?articleid=1'));
      expect(
        chain.adapter.requests.single.headers['X-App-Package-Name'],
        'com.linovelib.bilinovel',
      );
    });

    test('reward 兩路徑送裝名頭；X-App-Install-Id 本輪不送', () async {
      final ({Dio dio, _RecordingAdapter adapter}) chain = await _boot();
      await chain.dio.post<dynamic>('client/bilinovel/ads/reward/session');
      await chain.dio.post<dynamic>('client/bilinovel/ads/reward/entitlement');
      for (final r in chain.adapter.requests) {
        expect(r.headers['X-App-Package-Name'], 'com.linovelib.bilinovel');
        expect(r.headers.containsKey('X-App-Install-Id'), isFalse);
      }
    });

    test('白名單外路徑不送（searchNovel／login／公告）', () async {
      final ({Dio dio, _RecordingAdapter adapter}) chain = await _boot();
      await chain.dio.post<dynamic>(ApiPaths.searchNovel);
      await chain.dio.post<dynamic>(ApiPaths.login);
      await chain.dio.get<dynamic>(ApiPaths.startupAnnouncement);
      for (final r in chain.adapter.requests) {
        expect(r.headers.containsKey('X-App-Package-Name'), isFalse, reason: r.path);
      }
    });
  });
}
