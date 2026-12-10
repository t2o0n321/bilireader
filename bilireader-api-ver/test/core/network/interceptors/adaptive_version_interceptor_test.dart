import 'dart:async';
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

/// 卡住第一筆回應的腳本適配器（模擬併發請求「先送後回」：C 的舊版頭回應
/// 晚於另一請求完成刷新之後才抵達）。
class _GatedAdapter implements HttpClientAdapter {
  _GatedAdapter(this.script);

  final List<({int status, String body})> script;
  final List<_Snapshot> requests = <_Snapshot>[];
  final Completer<void> holdFirst = Completer<void>();
  int _i = 0;
  bool _held = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(_Snapshot(options));
    final ({int status, String body}) step =
        script[_i < script.length ? _i : script.length - 1];
    _i++;
    if (!_held) {
      _held = true;
      await holdFirst.future; // 第一筆（C）的回應先扣住。
    }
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

({Dio dio, InMemoryAppVersionStore store, VersionRefresher refresher})
_bootChain(HttpClientAdapter adapter, FakeVersionSource cdn) {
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
const ({int status, String body}) _body403 = (
  status: 200,
  body: '{"code":403,"msg":"无效的版本信息"}',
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

  // ── 加固：不懸掛、舊版頭請求照樣重試 ──

  test('刷新丟非 DioException → 1 秒內以原 501 錯誤完成，不懸掛', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_http501]);
    final Dio dio = Dio();
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(VersionInterceptor(store: InMemoryAppVersionStore()));
    dio.interceptors.add(
      AdaptiveVersionInterceptor(
        refresher: ThrowingRefreshAppVersionRefresher(),
        retryFetch: (RequestOptions options) => dio.fetch<dynamic>(options),
      ),
    );

    await expectLater(
      dio.post<dynamic>('x/y').timeout(const Duration(seconds: 1)),
      throwsA(
        isA<DioException>().having(
          (DioException e) => e.response?.statusCode,
          'statusCode',
          501,
        ),
      ),
    );
    expect(adapter.requests.length, 1); // 沒重試，原錯誤放行。
  });

  test('body 501 時刷新丟例外 → 原回應原樣放行，不懸掛', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_body501]);
    final Dio dio = Dio();
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(VersionInterceptor(store: InMemoryAppVersionStore()));
    dio.interceptors.add(
      AdaptiveVersionInterceptor(
        refresher: ThrowingRefreshAppVersionRefresher(),
        retryFetch: (RequestOptions options) => dio.fetch<dynamic>(options),
      ),
    );

    final Response<dynamic> resp = await dio
        .post<dynamic>('x/y')
        .timeout(const Duration(seconds: 1));
    expect((resp.data as Map<String, dynamic>)['code'], 501);
    expect(adapter.requests.length, 1);
  });

  test('重試丟非 DioException → 以原 501 錯誤放行，不懸掛', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_http501]);
    final InMemoryAppVersionStore store = InMemoryAppVersionStore();
    final Dio dio = Dio();
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(VersionInterceptor(store: store));
    dio.interceptors.add(
      AdaptiveVersionInterceptor(
        refresher: VersionRefresher(
          source: FakeVersionSource(name: '1.9.6'),
          store: store,
        ),
        retryFetch: (RequestOptions options) => throw StateError('fetch boom'),
      ),
    );

    await expectLater(
      dio.post<dynamic>('x/y').timeout(const Duration(seconds: 1)),
      throwsA(
        isA<DioException>().having(
          (DioException e) => e.response?.statusCode,
          'statusCode',
          501,
        ),
      ),
    );
    expect(store.current, const AppVersion(code: 79, name: '1.9.6'));
  });

  test('store.apply 丟例外 → 刷新回 null、請求以原 501 完成不懸掛', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_http501]);
    final ThrowingApplyAppVersionStore store = ThrowingApplyAppVersionStore();
    final Dio dio = Dio();
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(VersionInterceptor(store: store));
    dio.interceptors.add(
      AdaptiveVersionInterceptor(
        refresher: VersionRefresher(
          source: FakeVersionSource(name: '1.9.6'),
          store: store,
        ),
        retryFetch: (RequestOptions options) => dio.fetch<dynamic>(options),
      ),
    );

    await expectLater(
      dio.post<dynamic>('x/y').timeout(const Duration(seconds: 1)),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requests.length, 1); // apply 失敗視同刷新失敗 → 不重試。
  });

  test('store 已新版、請求以舊版頭送出吃 501 → 直接重試（不問刷新）', () async {
    final _ScriptedAdapter adapter = _ScriptedAdapter([_http501, _ok200]);
    final NullRefreshAppVersionRefresher refresher =
        NullRefreshAppVersionRefresher(const AppVersion(code: 79, name: '1.9.6'));
    final Dio dio = Dio();
    dio.httpClientAdapter = adapter;
    // 不掛 VersionInterceptor：以固定舊版頭送出來模擬「刷新前就出發」的請求。
    dio.interceptors.add(
      AdaptiveVersionInterceptor(
        refresher: refresher,
        retryFetch: (RequestOptions options) => dio.fetch<dynamic>(options),
      ),
    );

    final Response<dynamic> resp = await dio
        .post<dynamic>(
          'x/y',
          options: Options(
            headers: <String, dynamic>{
              'App-Version-Code': '39',
              'App-Version-Name': '1.74.1',
            },
          ),
        )
        .timeout(const Duration(seconds: 1));

    expect((resp.data as Map<String, dynamic>)['code'], 200);
    expect(adapter.requests.length, 2); // 有重試，非放行 501。
    expect(refresher.calls, 0); // 完全沒走刷新路徑 → 不受節流／放棄影響。
  });

  test('A/C 併發——A 刷新成功後 C 的舊頭 501 才回 → C 以新頭重試成功、CDN 只打一次', () async {
    final _GatedAdapter adapter = _GatedAdapter([
      _http501, // C 先送出（舊頭 39），回應先扣住。
      _http501, // A：501 → 刷新。
      _ok200, // A 重試：新版頭成功。
      _ok200, // C 重試：以現值 79 成功。
    ]);
    final cdn = FakeVersionSource(name: '1.9.6');
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, cdn);
    final Dio dio = chain.dio;

    final Future<Response<dynamic>> c = dio.post<dynamic>('c');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final Response<dynamic> a = await dio.post<dynamic>('a');
    expect((a.data as Map<String, dynamic>)['code'], 200);

    adapter.holdFirst.complete(); // C 的舊 501 此刻才抵達（store 已 79、節流窗內）。
    final Response<dynamic> resp = await c.timeout(const Duration(seconds: 1));
    expect((resp.data as Map<String, dynamic>)['code'], 200);
    expect(cdn.calls, 1); // 全程只有 A 打過 CDN。
    expect(
      adapter.requests
          .map((_Snapshot s) => s.headers['App-Version-Code'])
          .toList(),
      <String>['39', '39', '79', '79'], // C、A、A 重試、C 重試。
    );
  });

  test('CDN 失敗退路刷新後，舊頭請求仍重試成功（不受放棄影響）', () async {
    final _GatedAdapter adapter = _GatedAdapter([
      _http501, // C 先送出（舊頭 39），回應先扣住。
      _http501, // 請求 1：501 → CDN 失敗 → 內建 79 退路。
      _ok200, // 請求 1 重試成功。
      _ok200, // C 重試成功。
    ]);
    final cdn = FakeVersionSource(transportFailures: 9);
    final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
    chain = _bootChain(adapter, cdn);
    final Dio dio = chain.dio;

    final Future<Response<dynamic>> c = dio.post<dynamic>('c');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final Response<dynamic> first = await dio.post<dynamic>('a');
    expect((first.data as Map<String, dynamic>)['code'], 200);
    expect(chain.store.current, const AppVersion(code: 79, name: '1.9.6'));

    adapter.holdFirst.complete();
    final Response<dynamic> resp = await c.timeout(const Duration(seconds: 1));
    expect((resp.data as Map<String, dynamic>)['code'], 200);
    expect(cdn.calls, 1); // 本 session 只打過一次 CDN，之後 _cdnAbandoned。
  });

  // ── 業務 403 比照 501 通道／取值段兜底／重試例外補測 ──

  group('業務 403「无效的版本信息」比照 501 刷新通道', () {
    test('HTTP200＋code403＋特徵 msg → 刷新＋全鏈重試一次成功', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter([_body403, _ok200]);
      final cdn = FakeVersionSource(name: '1.9.6');
      final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
      chain = _bootChain(adapter, cdn);

      final Response<dynamic> resp = await chain.dio.post<dynamic>('x/y');

      expect((resp.data as Map<String, dynamic>)['code'], 200);
      expect(adapter.requests.length, 2); // 原請求＋一次重試。
      expect(adapter.requests[1].headers['App-Version-Code'], '79');
      expect(adapter.requests[1].headers['App-Version-Name'], '1.9.6');
      expect(cdn.calls, 1);
    });

    test('code403 但 msg 特徵不符 → 不接管：原回應放行、零刷新零重試', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter([
        (status: 200, body: '{"code":403,"msg":"無权限访问"}'),
      ]);
      final cdn = FakeVersionSource(name: '1.9.6');
      final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
      chain = _bootChain(adapter, cdn);

      final Response<dynamic> resp = await chain.dio.post<dynamic>('x/y');

      expect((resp.data as Map<String, dynamic>)['code'], 403);
      expect(adapter.requests.length, 1);
      expect(cdn.calls, 0);
    });

    test('重試後仍 403 → 只重試一次（共用 retriedKey 防迴圈）', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter([_body403]);
      final cdn = FakeVersionSource(name: '1.9.6');
      final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
      chain = _bootChain(adapter, cdn);

      final Response<dynamic> resp = await chain.dio.post<dynamic>('x/y');

      expect((resp.data as Map<String, dynamic>)['code'], 403);
      expect(adapter.requests.length, 2); // 不再有第三次。
      expect(cdn.calls, 1); // 共用節流＋單飛。
    });

    test('401／666 業務碼完全不動（msg 同形也不接管）', () async {
      for (final int code in <int>[401, 666]) {
        final _ScriptedAdapter adapter = _ScriptedAdapter([
          (status: 200, body: '{"code":$code,"msg":"无效的版本信息"}'),
        ]);
        final cdn = FakeVersionSource(name: '1.9.6');
        final ({Dio dio, VersionRefresher refresher, InMemoryAppVersionStore store})
        chain = _bootChain(adapter, cdn);

        final Response<dynamic> resp = await chain.dio.post<dynamic>('x/y');

        expect((resp.data as Map<String, dynamic>)['code'], code, reason: '$code');
        expect(adapter.requests.length, 1, reason: '$code');
        expect(cdn.calls, 0, reason: '$code');
      }
    });
  });

  group('現值取值段拋例外 → 自身兜底、原始語意放行', () {
    test('onError 路徑：current 拋 → 以原始 501 badResponse 收尾（非 unknown）', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter([_http501]);
      final Dio dio = Dio();
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(VersionInterceptor(store: InMemoryAppVersionStore()));
      dio.interceptors.add(
        AdaptiveVersionInterceptor(
          refresher: ThrowingCurrentAppVersionRefresher(),
          retryFetch: (RequestOptions options) => dio.fetch<dynamic>(options),
        ),
      );

      await expectLater(
        dio.post<dynamic>('x/y').timeout(const Duration(seconds: 1)),
        throwsA(
          isA<DioException>()
              .having(
                (DioException e) => e.type,
                'type',
                DioExceptionType.badResponse, // 修正前＝unknown（dio zone 兜底改寫）。
              )
              .having(
                (DioException e) => e.response?.statusCode,
                'statusCode',
                501,
              ),
        ),
      );
      expect(adapter.requests.length, 1); // 沒重試。
    });

    test('onResponse 路徑：current 拋 → 原 body-501 回應原樣放行（不轉例外）', () async {
      final _ScriptedAdapter adapter = _ScriptedAdapter([_body501]);
      final Dio dio = Dio();
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(VersionInterceptor(store: InMemoryAppVersionStore()));
      dio.interceptors.add(
        AdaptiveVersionInterceptor(
          refresher: ThrowingCurrentAppVersionRefresher(),
          retryFetch: (RequestOptions options) => dio.fetch<dynamic>(options),
        ),
      );

      // 修正前：例外逃出 unawaited → dio zone 代為 reject(unknown)，此 await 會拋。
      final Response<dynamic> resp = await dio
          .post<dynamic>('x/y')
          .timeout(const Duration(seconds: 1));
      expect((resp.data as Map<String, dynamic>)['code'], 501);
      expect(adapter.requests.length, 1);
    });
  });

  test('onResponse 路徑重試丟非 Dio 例外 → 原 body-501 回應放行，不懸掛', () async {
    // 既有測試只蓋 onError 路徑（HTTP 501）；本筆補 onResponse 路徑
    //（HTTP 200＋body code 501）的對應行為。
    final _ScriptedAdapter adapter = _ScriptedAdapter([_body501]);
    final InMemoryAppVersionStore store = InMemoryAppVersionStore();
    final Dio dio = Dio();
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(VersionInterceptor(store: store));
    dio.interceptors.add(
      AdaptiveVersionInterceptor(
        refresher: VersionRefresher(
          source: FakeVersionSource(name: '1.9.6'),
          store: store,
        ),
        retryFetch: (RequestOptions options) => throw StateError('fetch boom'),
      ),
    );

    final Response<dynamic> resp = await dio
        .post<dynamic>('x/y')
        .timeout(const Duration(seconds: 1));
    expect((resp.data as Map<String, dynamic>)['code'], 501); // 原回應放行。
    expect(adapter.requests.length, 1); // 重試沒送出去。
    expect(store.current, const AppVersion(code: 79, name: '1.9.6')); // 刷新已生效。
  });
}
