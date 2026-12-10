import 'dart:async';
import 'dart:typed_data';

import 'package:bilireader/core/di/infra_providers.dart';
import 'package:bilireader/core/network/app_error.dart';
import 'package:bilireader/core/network/dio_provider.dart';
import 'package:bilireader/core/router/auth_controller.dart';
import 'package:bilireader/core/text/chinese_converter.dart';
import 'package:bilireader/core/text/text_providers.dart';
import 'package:bilireader/core/version/data/in_memory_app_version_store.dart';
import 'package:bilireader/core/version/version_providers.dart';
import 'package:bilireader/core/ws/ws_providers.dart';
import 'package:bilireader/features/discover/presentation/novel_detail_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_stores.dart';

/// 站方替身：一律以 HTTP 200＋指定業務碼回應（實測：迴圈風暴期間
/// HTTP 皆 200、業務 401 系），並記錄每次送出的請求。
class _BizCodeAdapter implements HttpClientAdapter {
  _BizCodeAdapter({required this.bizCode});

  final int bizCode;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    // 不帶 message 欄位：ErrorMapper 回退內建可理解訊息（error_mapper.dart:12）。
    return ResponseBody.fromString(
      '{"code":$bizCode}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    '風暴重現：詳情頁業務 401 → 清除一次完成、狀態歸零、零重發、清除鏈無例外外漏',
    () async {
      // 測臺植登態：僅植入假 token、不植 uid。
      final FakeTokenStore ts = FakeTokenStore()..token = 'invalid-token';
      final FakeSessionStore ss = FakeSessionStore();
      final _BizCodeAdapter adapter = _BizCodeAdapter(bizCode: 401);
      final List<Object> zoneErrors = <Object>[];

      late final ProviderContainer container;
      Object? detailError;
      String? memoryToken;
      bool authLoggedIn = true;
      // 清除鏈例外在 dio_provider 的 unawaited 回呼裡落地（真 App 走 unhandled
      // exception，syslog 即為此）；用受保護 zone 收下，不中斷斷言。
      await runZonedGuarded(() async {
        container = ProviderContainer(
          overrides: [
            tokenStoreProvider.overrideWithValue(ts),
            sessionStoreProvider.overrideWithValue(ss),
            appVersionStoreProvider.overrideWithValue(InMemoryAppVersionStore()),
            chineseConverterProvider.overrideWithValue(
              ChineseConverter(loader: (String _) async => ''),
            ),
          ],
        );
        container.read(dioProvider).httpClientAdapter = adapter;
        // 前置：真 App 開動時 MainShell 即建立兩條 socket
        //（main_shell.dart:81-82 經 didChangeAppLifecycleState／啟動流程 read），
        // socket→manager 的 watch 邊因此存在，onCleared 反向 invalidate 才成環。
        container.read(noticeSocketProvider);
        container.read(chatSocketProvider);
        // 植登態：由已存 token 還原出 logged-in。
        await container.read(authControllerProvider.notifier).refresh();
        expect(container.read(authControllerProvider).isLoggedIn, isTrue);

        final sub = container.listen(novelDetailProvider(1), (_, _) {});
        await pumpEventQueue();
        // 覆蓋 riverpod 3 預設 autoRetry 首兩拍（200ms、600ms）：修正前風暴
        // 即由 error 態 autoRetry 反覆重發（實測每 2–7 秒一筆）。
        await Future<void>.delayed(const Duration(milliseconds: 800));
        await pumpEventQueue();

        memoryToken = container.read(authSessionManagerProvider).currentToken;
        authLoggedIn = container.read(authControllerProvider).isLoggedIn;
        detailError = container.read(novelDetailProvider(1)).error;
        sub.close();
        container.dispose();
        // 收尾再讓出事件迴圈：若有殘留排程例外會在受保護 zone 裡被收進 zoneErrors。
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }, (Object e, StackTrace _) => zoneErrors.add(e));

      // 1. 清除鏈不得有未捕獲例外（修正前：CircularDependencyError，
      //    infra_providers onCleared 在 manager 自身 ref invalidate 下游 socket）。
      expect(zoneErrors, isEmpty);
      // 2. 清除確實完成：token 落地刪除（且同一次失效只清一次）、記憶體歸零。
      expect(ts.deletes, 1);
      expect(ts.token, isNull);
      expect(ss.uid, isNull);
      expect(memoryToken, isNull);
      // 3. authController 收口 logged-out（修正前卡 logged-in → 詳情頁無限重發）。
      expect(authLoggedIn, isFalse);
      // 4. 風暴收斂：只有第一筆請求，autoRetry 不得在清除後重打同一請求。
      expect(adapter.requests.length, 1);
      // 5. 錯誤態保留給使用者（可理解 AppError，不是本地亂槍 throw）。
      expect(detailError, isA<AppError>());
      final AppError err = detailError! as AppError;
      expect(err.kind, AppErrorKind.unauthorized);
      expect(err.message, contains('請重新登入'));
    },
  );
}
