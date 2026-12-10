import 'dart:typed_data';

import 'package:bilireader/core/network/interceptors/adaptive_version_interceptor.dart';
import 'package:bilireader/core/network/interceptors/version_interceptor.dart';
import 'package:bilireader/core/version/application/version_refresher.dart';
import 'package:bilireader/core/version/data/in_memory_app_version_store.dart';
import 'package:bilireader/core/version/domain/app_version.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_stores.dart';

/// 自適應版本攔截器：501 觸發刷新重試一次／只重試一次／同名稱不重試／
/// CDN 失敗用退路／60s 節流單飛。全用假資料源與假適配器，不連外。

/// 依預先排好的 (status, body) 腳本回應，並記錄每筆請求。
class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.script);

  /// 每筆請求依序消費一腳本；用盡後重複最後一筆。
  final List<({int status, String body})> script;
  final List<_Snapshot> requests = <_Snapshot>[];
  int _i = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    // 存 header 快照：重試沿用同一 RequestOptions 實例，直接存引用會被覆寫。
    requests.add(_Snapshot(options));
    final ({int status, String body}) step =
        script[_i < script.length ? _i : script.length - 1];
    _i++;
    return ResponseBody.fromString(
      step.body,
      step.status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Snapshot {
  _Snapshot(RequestOptions options)
    : headers = Map<String, dynamic>.from(options.headers),
      extra = Map<String, dynamic>.from(options.extra);
  final Map<String, dynamic> headers;
  final Map<String, dynamic> extra;
}

({Dio dio, InMemoryAppVersionStore store, VersionRefresher refresher})
_bootChain(_ScriptedAdapter adapter, FakeVersionSource cdn) {
  final InMemoryAppVersionStore store = InMemoryAppVersionStore();
  final VersionRefresher refresher = VersionRefresher(
    source: cdn,
    store: store,
  );
  final Dio dio = Dio();
  dio.httpClientAdapter = adapter;
  dio.interceptors.add(VersionInterceptor(store: store));
  dio.interceptors.add(
    AdaptiveVersionInterceptor(
      refresher: refresher,
      retryFetch: (RequestOptions options) => dio.fetch<dynamic>(options),
    ),
  );
  return (dio: dio, store: store, refresher: refresher);
}

const ({int status, String body}) _ok200 = (
  status: 200,
  body: '{"code":200,"message":"ok","data":{}}',
);
const ({int status, String body}) _body501 = (
  status: 200,
  body: '{"code":501,"message":"請更新"}',
);
const ({int status, String body}) _http501 = (
  status: 501,
  body: '{"code":501,"message":"請更新"}',
);

void main() {
  test('HTTP 501 → 刷新＋重試一次：以新版 header 成功取回', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_http501, _ok200]);
    final cdn = FakeVersionSource(name: '1.9.6');
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, cdn);
    final Dio dio = chain.dio;
    final InMemoryAppVersionStore store = chain.store;

    final Response<dynamic> resp = await dio.post<dynamic>('x/y');

    expect((resp.data as Map<String, dynamic>)['code'], 200);
    expect(adapter.requests.length, 2);
    expect(adapter.requests[0].headers['App-Version-Code'], '39');
    expect(adapter.requests[1].headers['App-Version-Code'], '79');
    expect(adapter.requests[1].headers['App-Version-Name'], '1.9.6');
    expect(store.current, const AppVersion(code: 79, name: '1.9.6'));
    expect(cdn.calls, 1);
  });

  test('HTTP 200 + body code 501 → 刷新＋重試一次', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_body501, _ok200]);
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, FakeVersionSource(name: '1.9.6'));
    final Dio dio = chain.dio;

    final Response<dynamic> resp = await dio.post<dynamic>('x/y');

    expect((resp.data as Map<String, dynamic>)['code'], 200);
    expect(adapter.requests.length, 2);
    expect(adapter.requests[1].headers['App-Version-Code'], '79');
  });

  test('重試後仍 501 → 只重試一次，錯誤交一般錯誤處理', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_http501]);
    final cdn = FakeVersionSource(name: '1.9.6');
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, cdn);
    final Dio dio = chain.dio;

    await expectLater(
      dio.post<dynamic>('x/y'),
      throwsA(
        isA<DioException>().having(
          (DioException e) => e.response?.statusCode,
          'statusCode',
          501,
        ),
      ),
    );
    expect(adapter.requests.length, 2); // 原請求＋一次重試，不再有第三次。
    expect(cdn.calls, 1); // 一次刷新。
  });

  test('body code 501 持續 → 不無限重試，最終回應仍是該 501', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_body501]);
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, FakeVersionSource(name: '1.9.6'));
    final Dio dio = chain.dio;

    final Response<dynamic> resp = await dio.post<dynamic>('x/y');

    expect((resp.data as Map<String, dynamic>)['code'], 501);
    expect(adapter.requests.length, 2);
  });

  test('抓到的名稱＝現值 → 不重試，原錯誤放行（擋下原因不是版本號）', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_http501]);
    final cdn = FakeVersionSource(name: '1.74.1'); // 等於現值名稱。
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, cdn);
    final Dio dio = chain.dio;

    await expectLater(dio.post<dynamic>('x/y'), throwsA(isA<DioException>()));
    expect(adapter.requests.length, 1); // 沒重試。
    expect(cdn.calls, 1); // 有去查過一次。
  });

  test('CDN 失敗 → 退路內建 79/1.9.6 重試；之後不再打 CDN', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([
      _http501,
      _ok200,
      _http501,
    ]);
    final cdn = FakeVersionSource(transportFailures: 9);
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, cdn);
    final Dio dio = chain.dio;
    final InMemoryAppVersionStore store = chain.store;

    final Response<dynamic> resp = await dio.post<dynamic>('x/y');
    expect((resp.data as Map<String, dynamic>)['code'], 200);
    expect(store.current, const AppVersion(code: 79, name: '1.9.6'));
    expect(adapter.requests[1].headers['App-Version-Code'], '79');

    // 下一筆請求又被 501：本 session 已放棄 CDN → 現值已是內建最新 →
    // 不刷新不重試，直接錯誤。
    await expectLater(dio.post<dynamic>('x/y'), throwsA(isA<DioException>()));
    expect(adapter.requests.length, 3); // 第二次請求沒有重試。
    expect(cdn.calls, 1); // 只有第一次刷新查過一次 CDN。
  });

  test('60s 節流：第二筆 501 請求不再打 CDN、不重試', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([
      _http501, // 請求 A：501
      _http501, // 請求 A 重試：仍 501 → 錯誤
      _http501, // 請求 B：501（節流窗內 → 不刷新不重試）
    ]);
    final cdn = FakeVersionSource(name: '1.9.6');
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, cdn);
    final Dio dio = chain.dio;

    await expectLater(dio.post<dynamic>('x/y'), throwsA(isA<DioException>()));
    await expectLater(dio.post<dynamic>('x/y'), throwsA(isA<DioException>()));

    expect(adapter.requests.length, 3); // A＋A 重試＋B（B 無重試）。
    expect(cdn.calls, 1); // 節流窗內只有 A 打了一次。
  });
}
