import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/auth_session_manager.dart';
import '../storage/database/database_providers.dart';
import '../storage/session_store.dart';
import '../storage/token_store.dart';
import '../utils/best_effort.dart';

part 'infra_providers.g.dart';

/// 於 `main()` 以 `overrideWithValue` 注入（SharedPreferences 為非同步初始化）。
@Riverpod(keepAlive: true)
SharedPreferences sharedPreferences(Ref ref) =>
    throw UnimplementedError('sharedPreferencesProvider 必須於 main() override');

@Riverpod(keepAlive: true)
FlutterSecureStorage flutterSecureStorage(Ref ref) =>
    const FlutterSecureStorage();

@Riverpod(keepAlive: true)
TokenStore tokenStore(Ref ref) =>
    SecureTokenStore(ref.watch(flutterSecureStorageProvider));

@Riverpod(keepAlive: true)
SessionStore sessionStore(Ref ref) =>
    PrefsSessionStore(ref.watch(sharedPreferencesProvider));

@Riverpod(keepAlive: true)
AuthSessionManager authSessionManager(Ref ref) => AuthSessionManager(
  tokenStore: ref.watch(tokenStoreProvider),
  sessionStore: ref.watch(sessionStoreProvider),
  // lazy：僅在 clear()（登出/401/666）時才讀 DAO 清該 uid 的所有 owner-scoped 本機快取——
  // 私訊 + 書籤 + 閱讀進度。避免登出後（或換帳號）殘留上一帳號的本機資料（使用者要求）。
  // 逐 DAO 最佳努力：單個 DAO 失敗不阻斷其餘、不外抛打斷
  // 登出收口（失敗記 log）。
  clearOwnerCache: (int uid) async {
    await runBestEffort(
      'clearOwner.privateMessage',
      () => ref.read(privateMessageDaoProvider).clearOwner(uid),
    );
    await runBestEffort(
      'clearOwner.bookmark',
      () => ref.read(bookmarkDaoProvider).clearOwner(uid),
    );
    await runBestEffort(
      'clearOwner.readingProgress',
      () => ref.read(readingProgressDaoProvider).clearOwner(uid),
    );
  },
  // 即時通訊 WS 的斷線不再於此 invalidate：ws_providers 改依賴宣告式（watch
  // 登入態，登出即重建 socket、舊連線 dispose 斷線）。舊寫法在 manager 自身的
  // ref 上 invalidate 下游 socket，而 socket watch 本 manager → 循環依賴拋
  // CircularDependencyError，打斷登出/失效鏈（移除）。
);
