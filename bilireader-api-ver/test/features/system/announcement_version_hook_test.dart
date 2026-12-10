import 'package:bilireader/core/di/infra_providers.dart';
import 'package:bilireader/core/network/api_result.dart';
import 'package:bilireader/core/version/application/version_refresher.dart';
import 'package:bilireader/core/version/data/in_memory_app_version_store.dart';
import 'package:bilireader/core/version/domain/app_version.dart';
import 'package:bilireader/core/version/domain/app_version_store.dart';
import 'package:bilireader/core/version/version_providers.dart';
import 'package:bilireader/features/system/data/system_providers.dart';
import 'package:bilireader/features/system/domain/system_entities.dart';
import 'package:bilireader/features/system/domain/system_repository.dart';
import 'package:bilireader/features/system/presentation/system_controllers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_stores.dart';

/// 版本情報來源①（定案）：啟動公告回應的 latestVersionCode /
/// latestVersionName 非空就回寫版本 store（既有請求鏈、零新增請求）。
class _FakeSystemRepo implements SystemRepository {
  _FakeSystemRepo(this.announcement);

  final ApiResult<StartupAnnouncement?> announcement;

  @override
  Future<ApiResult<StartupAnnouncement?>> startupAnnouncement() async =>
      announcement;

  @override
  Future<ApiResult<SignInResult>> signIn() async =>
      const ApiSuccess<SignInResult>(SignInResult(points: 0, totalScore: 0));

  @override
  Future<ApiResult<List<VersionLog>>> changelog() async =>
      const ApiSuccess<List<VersionLog>>(<VersionLog>[]);

  @override
  Future<ApiResult<int>> submitFeedback({
    required dynamic sort,
    required dynamic type,
    required String title,
    required String content,
  }) async => const ApiSuccess<int>(0);
}

Future<ProviderContainer> _boot(
  SystemRepository repo,
  AppVersionStore store,
) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      systemRepositoryProvider.overrideWithValue(repo),
      appVersionStoreProvider.overrideWithValue(store),
    ],
  );
}

void main() {
  test('公告帶兩欄版本 → 原樣回寫 store（即使公告已看過仍回寫）', () async {
    final store = InMemoryAppVersionStore();
    final ProviderContainer container = await _boot(
      _FakeSystemRepo(
        const ApiSuccess<StartupAnnouncement?>(
          StartupAnnouncement(
            bid: 1,
            title: '公告',
            content: '內容',
            latestVersionName: '1.9.7',
            latestVersionCode: 80,
          ),
        ),
      ),
      store,
    );
    final StartupAnnouncement? shown = await container
        .read(systemStartupProvider.notifier)
        .announcementIfNew();
    expect(shown, isNotNull);
    expect(store.current, const AppVersion(code: 80, name: '1.9.7'));

    // 模擬公告彈窗已顯示並關閉（markAnnouncementSeen）後再讀：去重回 null，
    // 但版本欄仍回寫（來源①與彈窗與否無關）。
    await container
        .read(systemStartupProvider.notifier)
        .markAnnouncementSeen(shown!);
    expect(
      await container.read(systemStartupProvider.notifier).announcementIfNew(),
      isNull,
    );
    expect(store.current, const AppVersion(code: 80, name: '1.9.7'));
  });

  test('公告缺版本欄／失敗 → 不動現值（成功才更新、失敗不清快取）', () async {
    final store = InMemoryAppVersionStore(
      const AppVersion(code: 79, name: '1.9.6'),
    );
    var container = await _boot(
      _FakeSystemRepo(
        const ApiSuccess<StartupAnnouncement?>(
          StartupAnnouncement(bid: 1, title: 't', content: 'c'),
        ),
      ),
      store,
    );
    await container.read(systemStartupProvider.notifier).announcementIfNew();
    expect(store.current, const AppVersion(code: 79, name: '1.9.6'));

    container = await _boot(
      _FakeSystemRepo(const ApiSuccess<StartupAnnouncement?>(null)),
      store,
    );
    await container.read(systemStartupProvider.notifier).announcementIfNew();
    expect(store.current, const AppVersion(code: 79, name: '1.9.6'));
  });

  test('版本 store 回寫丟例外 → 公告流程不斷（照常回傳公告）', () async {
    final ThrowingApplyAppVersionStore store = ThrowingApplyAppVersionStore(
      const AppVersion(code: 79, name: '1.9.6'),
    );
    final ProviderContainer container = await _boot(
      _FakeSystemRepo(
        const ApiSuccess<StartupAnnouncement?>(
          StartupAnnouncement(
            bid: 1,
            title: '公告',
            content: '內容',
            latestVersionName: '1.9.7',
            latestVersionCode: 80,
          ),
        ),
      ),
      store,
    );
    final StartupAnnouncement? shown = await container
        .read(systemStartupProvider.notifier)
        .announcementIfNew()
        .timeout(const Duration(seconds: 1));
    expect(shown, isNotNull); // 回寫失敗被吞掉，公告照常顯示。
    expect(shown!.latestVersionCode, 80);
  });

  test('hook 層專屬——refresher 本身不可用（內部防呆外例外）→ 公告照常', () async {
    // 決策（二擇一，取「補 hook 層專屬測試」）：保留 hook 的 try/catch——
    // applyAnnouncementVersion 內部只防 store.apply 失敗，但
    // ref.read(versionRefresherProvider) 與 riverpod 3.5.0  disposal 語意
    //（ProviderDisposedException）落在其自保範圍外，hook 層
    // try/catch 是公告顯示鏈最後一道防線，非純重複；本測試即專屬覆蓋。
    final InMemoryAppVersionStore store = InMemoryAppVersionStore(
      const AppVersion(code: 79, name: '1.9.6'),
    );
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final ProviderContainer container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        systemRepositoryProvider.overrideWithValue(
          _FakeSystemRepo(
            const ApiSuccess<StartupAnnouncement?>(
              StartupAnnouncement(
                bid: 1,
                title: '公告',
                content: '內容',
                latestVersionName: '1.9.7',
                latestVersionCode: 80,
              ),
            ),
          ),
        ),
        appVersionStoreProvider.overrideWithValue(store),
        versionRefresherProvider.overrideWithValue(_HookThrowingRefresher()),
      ],
    );
    final StartupAnnouncement? shown = await container
        .read(systemStartupProvider.notifier)
        .announcementIfNew()
        .timeout(const Duration(seconds: 1));
    expect(shown, isNotNull); // 例外由 hook 層 try/catch 吞下，流程不斷。
    expect(store.current, const AppVersion(code: 79, name: '1.9.6')); // 未回寫。
  });
}

/// applyAnnouncementVersion 直接丟例外的刷新器（模擬 provider 組裝／disposal
/// 語意等 refresher **內部自保以外**的失敗（供 hook 層測試）。
class _HookThrowingRefresher extends VersionRefresher {
  _HookThrowingRefresher()
    : super(source: FakeVersionSource(), store: InMemoryAppVersionStore());

  @override
  Future<void> applyAnnouncementVersion({
    String? versionName,
    int? versionCode,
  }) {
    throw StateError('refresher unavailable (provider disposed)');
  }
}
