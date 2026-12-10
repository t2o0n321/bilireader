import 'dart:async';

import 'package:bilireader/core/version/application/version_refresher.dart';
import 'package:bilireader/core/version/data/in_memory_app_version_store.dart';
import 'package:bilireader/core/version/domain/app_version.dart';
import 'package:bilireader/core/version/domain/version_source.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_stores.dart';

/// 版本刷新控制器：來源①公告回寫、來源②映射、來源③內建退路、節流/單一飛躍。
/// 全用假資料源，不連外。
void main() {
  late DateTime now;
  DateTime clock() => now;

  setUp(() => now = DateTime(2026, 12, 10, 12));

  (VersionRefresher, InMemoryAppVersionStore) build(
    VersionSource source, {
    AppVersion? initial,
  }) {
    final InMemoryAppVersionStore store = InMemoryAppVersionStore(
      initial ?? AppVersion.defaultVersion,
    );
    return (VersionRefresher(source: source, store: store, now: clock), store);
  }

  group('來源①：啟動公告 latestVersion* 回寫', () {
    test('兩欄都非空 → 原樣寫入現值', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(),
      );
      await r.applyAnnouncementVersion(versionName: '1.9.7', versionCode: 80);
      expect(store.current, const AppVersion(code: 80, name: '1.9.7'));
    });

    test('缺名稱或缺碼 → 不覆寫（成功才更新、失敗不清快取）', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(),
        initial: const AppVersion(code: 79, name: '1.9.6'),
      );
      await r.applyAnnouncementVersion(versionName: '  ', versionCode: 80);
      await r.applyAnnouncementVersion(versionName: '1.9.7', versionCode: null);
      await r.applyAnnouncementVersion(versionName: '1.9.7', versionCode: 0);
      expect(store.current, const AppVersion(code: 79, name: '1.9.6'));
    });

    test('公告碼低於現值 → 以碼防降級，不覆寫', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(),
        initial: const AppVersion(code: 79, name: '1.9.6'),
      );
      await r.applyAnnouncementVersion(versionName: '1.9.5', versionCode: 75);
      await r.applyAnnouncementVersion(versionName: '1.9.6', versionCode: 70);
      expect(store.current, const AppVersion(code: 79, name: '1.9.6'));
    });

    test('同名稱但碼更高 → 以碼為準採用', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(),
        initial: const AppVersion(code: 79, name: '1.9.6'),
      );
      await r.applyAnnouncementVersion(versionName: '1.9.6', versionCode: 80);
      expect(store.current, const AppVersion(code: 80, name: '1.9.6'));
    });

    test('store.apply 丟例外 → 回寫失敗不外拋（不中斷公告流程）', () async {
      final ThrowingApplyAppVersionStore store = ThrowingApplyAppVersionStore();
      final VersionRefresher r = VersionRefresher(
        source: FakeVersionSource(),
        store: store,
      );
      await r.applyAnnouncementVersion(versionName: '1.9.7', versionCode: 80);
      // 到這裡沒丟例外即通過（比照 PrefsAppVersionStore：記憶體現值先改、
      // 持久化失敗由呼叫端決定補償，公告流程不受影響）。
    });
  });

  group('來源②③：501 觸發刷新', () {
    test('CDN 名稱在映射表 → 套映射碼並更新現值', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(name: '1.9.6'),
      );
      final AppVersion? next = await r.refreshFromCdnOrFallback();
      expect(next, const AppVersion(code: 79, name: '1.9.6'));
      expect(store.current, next);
    });

    test('名稱不在映射表 → 用內建最新版（1.9.6）的碼 79', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(name: '1.9.7'),
      );
      expect(
        await r.refreshFromCdnOrFallback(),
        const AppVersion(code: 79, name: '1.9.7'),
      );
      expect(store.current.name, '1.9.7');
    });

    test('抓到的名稱等於現值 → null 不重試、現值不動', () async {
      final FakeVersionSource source = FakeVersionSource(name: '1.74.1');
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(source);
      expect(await r.refreshFromCdnOrFallback(), isNull);
      expect(store.current, AppVersion.defaultVersion);
    });

    test('抓到的名稱舊於現值（公告已回寫新版）→ 不降級', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(name: '1.74.1'),
        initial: const AppVersion(code: 80, name: '1.9.7'),
      );
      expect(await r.refreshFromCdnOrFallback(), isNull);
      expect(store.current, const AppVersion(code: 80, name: '1.9.7'));
    });

    test('CDN 失敗 → 退路內建最新 79/1.9.6；本 session 之後不再打 CDN', () async {
      final FakeVersionSource source = FakeVersionSource(transportFailures: 9);
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(source);
      final AppVersion? next = await r.refreshFromCdnOrFallback();
      expect(next, const AppVersion(code: 79, name: '1.9.6'));
      expect(store.current, next);
      final int callsAfterFirst = source.calls;

      now = now.add(const Duration(minutes: 10)); // 已過節流窗也不重打。
      expect(await r.refreshFromCdnOrFallback(), isNull);
      expect(source.calls, callsAfterFirst);
    });

    test('CDN 失敗但現值已是內建最新 → null（擋下原因不是版本號）', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(transportFailures: 9),
        initial: AppVersion.builtInLatest,
      );
      expect(await r.refreshFromCdnOrFallback(), isNull);
      expect(store.current, AppVersion.builtInLatest);
    });

    test('60s 節流：窗內不重打 CDN，窗過才可再打', () async {
      final FakeVersionSource source = FakeVersionSource(name: '1.74.1');
      final (VersionRefresher r, _) = build(source);
      expect(await r.refreshFromCdnOrFallback(), isNull); // 同名稱。
      expect(source.calls, 1);

      now = now.add(const Duration(seconds: 59));
      expect(await r.refreshFromCdnOrFallback(), isNull); // 節流中。
      expect(source.calls, 1);

      now = now.add(const Duration(seconds: 2)); // 距上次 61s > 60s。
      expect(await r.refreshFromCdnOrFallback(), isNull);
      expect(source.calls, 2);
    });

    test('單一飛躍：併發 501 只打一次 CDN、共用同一結果', () async {
      final DeferredVersionSource source = DeferredVersionSource();
      final (VersionRefresher r, _) = build(source);
      final Future<AppVersion?> a = r.refreshFromCdnOrFallback();
      final Future<AppVersion?> b = r.refreshFromCdnOrFallback();
      source.release('1.9.6');
      expect(await a, const AppVersion(code: 79, name: '1.9.6'));
      expect(await b, await a);
      expect(source.fetchEntered, 1); // 兩次刷新只打一次 CDN。
    });

    test('新映射組：CDN 名稱查表套碼（1.9.4→76）', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(name: '1.9.4'),
      );
      expect(
        await r.refreshFromCdnOrFallback(),
        const AppVersion(code: 76, name: '1.9.4'),
      );
      expect(store.current, const AppVersion(code: 76, name: '1.9.4'));
    });

    test('現值已 79/1.9.6、CDN 回映射內舊名 1.9.4 → 擋降級（不再被退路碼 79 誤採用）', () async {
      final (VersionRefresher r, InMemoryAppVersionStore store) = build(
        FakeVersionSource(name: '1.9.4'),
        initial: const AppVersion(code: 79, name: '1.9.6'),
      );
      expect(await r.refreshFromCdnOrFallback(), isNull);
      expect(store.current, const AppVersion(code: 79, name: '1.9.6'));
    });

    test('store.apply 丟例外 → refreshFromCdnOrFallback 回 null 不外拋', () async {
      final ThrowingApplyAppVersionStore store = ThrowingApplyAppVersionStore();
      final VersionRefresher r = VersionRefresher(
        source: FakeVersionSource(name: '1.9.6'),
        store: store,
      );
      expect(await r.refreshFromCdnOrFallback(), isNull);
    });
  });
}

/// 可控制完成時機的假 VersionSource（驗證單一飛躍）：所有呼叫共用同一 Future。
class DeferredVersionSource implements VersionSource {
  int fetchEntered = 0;
  Completer<String?>? _completer;

  @override
  Future<String?> fetchLatestVersionName() {
    fetchEntered++;
    final Completer<String?> completer = _completer ??= Completer<String?>();
    return completer.future;
  }

  void release(String name) {
    if (!_completer!.isCompleted) {
      _completer!.complete(name);
    }
  }
}
