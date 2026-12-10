import 'dart:async';
import 'dart:typed_data';

import 'package:bilireader/core/di/infra_providers.dart';
import 'package:bilireader/core/network/app_error.dart';
import 'package:bilireader/core/network/dio_provider.dart';
import 'package:bilireader/core/router/auth_controller.dart';
import 'package:bilireader/core/storage/database/app_database.dart';
import 'package:bilireader/core/storage/database/database_providers.dart';
import 'package:bilireader/core/text/chinese_converter.dart';
import 'package:bilireader/core/text/text_providers.dart';
import 'package:bilireader/core/version/data/in_memory_app_version_store.dart';
import 'package:bilireader/core/version/version_providers.dart';
import 'package:bilireader/features/discover/domain/novel_catalog.dart';
import 'package:bilireader/features/discover/domain/novel_summary.dart';
import 'package:bilireader/features/discover/presentation/novel_detail_providers.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_stores.dart';

/// 站方替身（訪客態實測：詳情／目錄／推薦匿名回
/// 業務 200）：依路徑回預設 body 並逐路徑計次。
class _GuestSiteAdapter implements HttpClientAdapter {
  _GuestSiteAdapter({this.bizCode = 200});

  /// 詳情端點回的业务碼（訪客實測 200；401 情境注入 401）。
  final int bizCode;
  final Map<String, int> callsByPath = <String, int>{};
  final List<RequestOptions> requests = <RequestOptions>[];

  int callsFor(String pathFragment) =>
      callsByPath.entries.where((e) => e.key.contains(pathFragment)).fold(
            0,
            (int sum, MapEntry<String, int> e) => sum + e.value,
          );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    callsByPath[options.path] = (callsByPath[options.path] ?? 0) + 1;
    final String body = switch (options.path) {
      // 401 不帶 message 欄位：ErrorMapper 回退內建可理解訊息。
      _ when options.path.contains('getNovelInfo') && bizCode != 200 =>
        '{"code":$bizCode}',
      _ when options.path.contains('getNovelInfo') =>
        '{"code":$bizCode,"message":"ok","data":'
            '{"articleid":1,"articlename":"測試書","author":"作者A"}}',
      _ when options.path.contains('alsoReading') =>
        '{"code":200,"message":"ok","data":'
            '[{"articleid":2,"articlename":"也在看"}]}',
      _ when options.path.contains('getchapter') =>
        '{"code":200,"message":"ok","data":{"articleid":1,'
            '"articlename":"測試書","chapters":[{"chapterid":11,'
            '"chaptername":"第一章","chaptertype":0,"words":100}]}}',
      _ => '{"code":200,"message":"ok","data":{}}',
    };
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

ProviderContainer _guestContainer({
  required FakeTokenStore ts,
  required FakeSessionStore ss,
  required _GuestSiteAdapter adapter,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(ts),
      sessionStoreProvider.overrideWithValue(ss),
      appVersionStoreProvider.overrideWithValue(InMemoryAppVersionStore()),
      chineseConverterProvider.overrideWithValue(
        ChineseConverter(loader: (String _) async => ''),
      ),
      // 目錄倉走永久快取（drift）：比照 dao 測試改掛記憶體 DB。
      appDatabaseProvider.overrideWith((ref) {
        final AppDatabase db = AppDatabase(NativeDatabase.memory());
        ref.onDispose(db.close);
        return db;
      }),
    ],
  );
  container.read(dioProvider).httpClientAdapter = adapter;
  return container;
}

/// 等首波請求與 autoRetry 前幾拍（200/600/1400ms 累計）都過完。
Future<void> _settleBeyondAutoRetry() async {
  await pumpEventQueue();
  await Future<void>.delayed(const Duration(milliseconds: 1600));
  await pumpEventQueue();
}

void main() {
  test('訪客看詳情＋目錄＋推薦：實際發請求（不帶 Authorization）、正常顯示', () async {
    final FakeTokenStore ts = FakeTokenStore();
    final FakeSessionStore ss = FakeSessionStore();
    final _GuestSiteAdapter adapter = _GuestSiteAdapter();
    final ProviderContainer container =
        _guestContainer(ts: ts, ss: ss, adapter: adapter);
    addTearDown(container.dispose);

    final detailSub = container.listen(novelDetailProvider(1), (_, _) {});
    final alsoSub = container.listen(alsoReadingProvider(1), (_, _) {});
    final catalogSub = container.listen(novelCatalogProvider(1), (_, _) {});
    await pumpEventQueue();

    // 修正前：_requireLogin 本地閘擋死 → 零請求＋直接 unauthorized（實測）。
    expect(adapter.callsFor('getNovelInfo'), 1);
    expect(adapter.callsFor('alsoReading'), 1);
    expect(adapter.callsFor('getchapter'), 1);
    expect(
      adapter.requests.every(
        (RequestOptions r) => !r.headers.containsKey('Authorization'),
      ),
      isTrue,
    ); // 訪客不帶 Authorization（站方匿名放行 curl 實測）

    final AsyncValue<NovelSummary> detail =
        container.read(novelDetailProvider(1));
    expect(detail.value?.title, '測試書');
    expect(detail.hasError, isFalse);
    final AsyncValue<List<NovelSummary>> also =
        container.read(alsoReadingProvider(1));
    expect(also.value!.single.title, '也在看');
    final AsyncValue<NovelCatalog> catalog =
        container.read(novelCatalogProvider(1));
    expect(catalog.value?.volumes.single.chapters.single.chapterId, 11);

    detailSub.close();
    alsoSub.close();
    catalogSub.close();
  });

  test('訪客吃業務 401：只發一次、顯示可理解提示、autoRetry 不重發（防迴圈鎖）', () async {
    final FakeTokenStore ts = FakeTokenStore();
    final FakeSessionStore ss = FakeSessionStore();
    final _GuestSiteAdapter adapter = _GuestSiteAdapter(bizCode: 401);
    final List<Object> zoneErrors = <Object>[];

    late final ProviderContainer container;
    Object? detailError;
    bool authLoggedIn = true;
    await runZonedGuarded(() async {
      container = _guestContainer(ts: ts, ss: ss, adapter: adapter);
      final sub = container.listen(novelDetailProvider(1), (_, _) {});
      await _settleBeyondAutoRetry(); // 覆蓋 riverpod 預設 autoRetry 前幾拍
      detailError = container.read(novelDetailProvider(1)).error;
      authLoggedIn = container.read(authControllerProvider).isLoggedIn;
      sub.close();
      container.dispose();
    }, (Object e, StackTrace _) => zoneErrors.add(e));

    expect(zoneErrors, isEmpty);
    expect(adapter.callsFor('getNovelInfo'), 1); // 修正後只發一次；修正前訪客零發
    expect(detailError, isA<AppError>());
    final AppError err = detailError! as AppError;
    expect(err.kind, AppErrorKind.unauthorized);
    expect(err.message, contains('請重新登入')); // ErrorMapper 可理解訊息
    expect(authLoggedIn, isFalse);
  });

  test('詳情 provider 不再 watch 登入態：載入成功後登入不觸發重發', () async {
    final FakeTokenStore ts = FakeTokenStore();
    final FakeSessionStore ss = FakeSessionStore();
    final _GuestSiteAdapter adapter = _GuestSiteAdapter();
    final ProviderContainer container =
        _guestContainer(ts: ts, ss: ss, adapter: adapter);
    addTearDown(container.dispose);

    final sub = container.listen(novelDetailProvider(1), (_, _) {});
    await pumpEventQueue();
    expect(adapter.callsFor('getNovelInfo'), 1);

    await container
        .read(authControllerProvider.notifier)
        .markLoggedIn(token: 't9', uid: 9, groupId: 6);
    await pumpEventQueue();
    expect(adapter.callsFor('getNovelInfo'), 1); // 狀態變動不得觸發重發
    sub.close();
  });
}
