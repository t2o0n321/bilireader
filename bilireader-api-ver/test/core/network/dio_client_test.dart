import 'dart:typed_data';

import 'package:bilireader/core/auth/auth_session_manager.dart';
import 'package:bilireader/core/network/dio_client.dart';
import 'package:bilireader/core/version/application/version_refresher.dart';
import 'package:bilireader/core/version/data/in_memory_app_version_store.dart';
import 'package:bilireader/core/version/domain/app_version.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_stores.dart';

/// 攔截住送出的請求並回傳固定 body，供攔截器鏈整合測試。
class _CaptureAdapter implements HttpClientAdapter {
  _CaptureAdapter({this.body = '{"code":200,"message":"ok","data":{}}'});

  final String body;
  RequestOptions? captured;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    captured = options;
    return ResponseBody.fromString(
      body,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<AuthSessionManager> _session({String? token}) async {
  final FakeTokenStore ts = FakeTokenStore()..token = token;
  final AuthSessionManager m = AuthSessionManager(
    tokenStore: ts,
    sessionStore: FakeSessionStore(),
  );
  await m.load();
  return m;
}

void main() {
  test('攔截器鏈：版本 header + Authorization + BNUP2 簽章（受保護路徑）', () async {
    final AuthSessionManager session = await _session(token: 'mytoken');
    final Dio dio = buildDioClient(
      session: session,
      versionStore: InMemoryAppVersionStore(),
      onAuthFailure: (_) {},
    );
    final _CaptureAdapter adapter = _CaptureAdapter();
    dio.httpClientAdapter = adapter;

    await dio.post<dynamic>('client/bilinovel/circle/publish');

    final Map<String, dynamic> h = adapter.captured!.headers;
    expect(h['App-Version-Code'], '39');
    expect(h['App-Version-Name'], '1.74.1');
    expect(h.containsKey('Accept-Language'), isFalse);
    expect(h['Authorization'], 'mytoken');
    expect(h.containsKey('X-App-Upload-Nonce'), isTrue);
    expect((h['X-App-Upload-Signature'] as String).length, 64);
  });

  test('非受保護路徑不加 BNUP2 簽章', () async {
    final AuthSessionManager session = await _session(token: 'mytoken');
    final Dio dio = buildDioClient(
      session: session,
      versionStore: InMemoryAppVersionStore(),
      onAuthFailure: (_) {},
    );
    final _CaptureAdapter adapter = _CaptureAdapter();
    dio.httpClientAdapter = adapter;

    await dio.post<dynamic>('client/bilinovel/user/login');

    expect(
      adapter.captured!.headers.containsKey('X-App-Upload-Signature'),
      isFalse,
    );
  });

  test('未登入時不加 Authorization', () async {
    final AuthSessionManager session = await _session();
    final Dio dio = buildDioClient(
      session: session,
      versionStore: InMemoryAppVersionStore(),
      onAuthFailure: (_) {},
    );
    final _CaptureAdapter adapter = _CaptureAdapter();
    dio.httpClientAdapter = adapter;

    await dio.post<dynamic>('client/bilinovel/user/login');

    expect(adapter.captured!.headers.containsKey('Authorization'), isFalse);
  });

  test('回應業務碼 401 觸發 onAuthFailure（集中處理）', () async {
    final AuthSessionManager session = await _session(token: 'mytoken');
    int? failedCode;
    final Dio dio = buildDioClient(
      session: session,
      versionStore: InMemoryAppVersionStore(),
      onAuthFailure: (int code) => failedCode = code,
    );
    dio.httpClientAdapter = _CaptureAdapter(
      body: '{"code":401,"message":"失效"}',
    );

    await dio.post<dynamic>('client/bilinovel/user/getuserInfo');

    expect(failedCode, 401);
  });

  test('回應業務碼 501 不再阻擋 App：回應原樣交回（由一般錯誤處理）', () async {
    final AuthSessionManager session = await _session(token: 'mytoken');
    final Dio dio = buildDioClient(
      session: session,
      versionStore: InMemoryAppVersionStore(),
      onAuthFailure: (_) {},
    );
    dio.httpClientAdapter = _CaptureAdapter(
      body: '{"code":501,"message":"請更新"}',
    );

    final Response<dynamic> resp = await dio.post<dynamic>(
      'client/bilinovel/system/version',
    );

    // 強制升級擋路已移除（定案）：501 不觸發任何阻斷，呼叫端照常拿到回應。
    expect((resp.data as Map<String, dynamic>)['code'], 501);
  });

  test('自適應鏈：501 → 刷新版本 → 以映射後新版 header 重試一次（鏈級整合）', () async {
    final AuthSessionManager session = await _session(token: 'mytoken');
    final InMemoryAppVersionStore store = InMemoryAppVersionStore();
    final _SequencedAdapter adapter = _SequencedAdapter(<String>[
      '{"code":501,"message":"請更新"}',
      '{"code":200,"message":"ok","data":{}}',
    ]);
    final Dio dio = buildDioClient(
      session: session,
      versionStore: store,
      onAuthFailure: (_) {},
      versionRefresher: VersionRefresher(
        source: FakeVersionSource(name: '1.9.6'),
        store: store,
      ),
    );
    dio.httpClientAdapter = adapter;

    final Response<dynamic> resp = await dio.post<dynamic>(
      'client/bilinovel/user/getuserInfo',
    );

    expect((resp.data as Map<String, dynamic>)['code'], 200);
    expect(adapter.requests.length, 2);
    // 第一次送預設 39/1.74.1；刷新後重試改送映射的 79/1.9.6。
    expect(adapter.requests[0]['App-Version-Code'], '39');
    expect(adapter.requests[0]['App-Version-Name'], '1.74.1');
    expect(adapter.requests[1]['App-Version-Code'], '79');
    expect(adapter.requests[1]['App-Version-Name'], '1.9.6');
    expect(store.current, const AppVersion(code: 79, name: '1.9.6'));
  });
}

/// 依序回傳預先排好的 body（用盡後重複最後一筆），並記錄每筆送出的請求
///（header 存快照，避免重試共用同一 RequestOptions 實例導致覆寫）。
class _SequencedAdapter implements HttpClientAdapter {
  _SequencedAdapter(this.bodies);

  final List<String> bodies;
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];
  int _i = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(Map<String, dynamic>.from(options.headers));
    final String body = bodies[_i < bodies.length ? _i : bodies.length - 1];
    _i++;
    return ResponseBody.fromString(
      body,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
