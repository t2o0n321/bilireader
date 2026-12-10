import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../di/infra_providers.dart';
import 'application/version_refresher.dart';
import 'data/cdn_version_source.dart';
import 'data/prefs_app_version_store.dart';
import 'domain/app_version_store.dart';
import 'domain/version_source.dart';

part 'version_providers.g.dart';

/// 版本 header 現值狀態（持久化：重新啟動沿用上次成功刷新的版本）。
@Riverpod(keepAlive: true)
AppVersionStore appVersionStore(Ref ref) =>
    PrefsAppVersionStore(ref.watch(sharedPreferencesProvider));

/// 來源優先序第二：官方 CDN 下載頁版本情報源。
@Riverpod(keepAlive: true)
VersionSource versionSource(Ref ref) => CdnVersionSource();

/// 版本刷新控制器（來源①回寫入口 + 501 觸發的 ②③ 刷新）。
@Riverpod(keepAlive: true)
VersionRefresher versionRefresher(Ref ref) => VersionRefresher(
  source: ref.watch(versionSourceProvider),
  store: ref.watch(appVersionStoreProvider),
);
