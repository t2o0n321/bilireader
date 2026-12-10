// select 擴充（ProviderListenableSelect）來自 flutter_riverpod 匯出的執行期。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../auth/auth_session_manager.dart';
import '../constants/api_constants.dart';
import '../di/infra_providers.dart';
import '../router/auth_controller.dart';
import '../version/domain/app_version_store.dart';
import '../version/version_providers.dart';
import 'app_web_socket.dart';

part 'ws_providers.g.dart';

/// WS 連線送出的版本 header（與 REST VersionInterceptor 同源：讀版本 store 現值，
/// 刷新後的新連線即用新值；doc 08 另列裝置 header，但認證僅靠 raw Authorization，
/// 裝置 header 於 REST 亦未送，故對齊 REST 只送版本）。
Map<String, String> Function() _versionHeaders(AppVersionStore store) =>
    () => store.current.headers;

/// 以依賴宣告式綁定登入態（比照
/// features/reader/reading_progress_providers.dart 的 currentOwnerUid 模式）：
/// 登入／登出／401·666 失效一律令本 socket provider 重建，舊 socket 由
/// ref.onDispose(dispose) 自然斷線——不再由 AuthSessionManager.onCleared 在
/// manager 自身的 ref 上 invalidate 下游 provider（socket watch manager →
/// manager invalidate socket 構成循環，riverpod 拋 CircularDependencyError
/// 打斷登出鏈）。只 watch isLoggedIn 開關，groupId 等變動不致斷線重連。
/// 未登入時不建連線：AppWebSocket._open() 對空 token 不連線（既有行為）。
void _watchLoginSwitch(Ref ref) {
  ref.watch(authControllerProvider.select((AuthSnapshot s) => s.isLoggedIn));
}

/// 通知通道（`wss://.../notice`）。keepAlive：整個 App 生命週期共用一條連線。
@Riverpod(keepAlive: true)
AppWebSocket noticeSocket(Ref ref) {
  _watchLoginSwitch(ref);
  final AuthSessionManager session = ref.watch(authSessionManagerProvider);
  final Map<String, String> Function() versionHeaders = _versionHeaders(
    ref.watch(appVersionStoreProvider),
  );
  final AppWebSocket socket = AppWebSocket(
    url: ApiConstants.noticeWsUrl,
    tokenProvider: () => session.currentToken,
    extraHeaders: versionHeaders,
  );
  ref.onDispose(socket.dispose);
  return socket;
}

/// 私訊通道（`wss://.../chat`）。keepAlive。登入態綁定見 [_watchLoginSwitch]。
@Riverpod(keepAlive: true)
AppWebSocket chatSocket(Ref ref) {
  _watchLoginSwitch(ref);
  final AuthSessionManager session = ref.watch(authSessionManagerProvider);
  final Map<String, String> Function() versionHeaders = _versionHeaders(
    ref.watch(appVersionStoreProvider),
  );
  final AppWebSocket socket = AppWebSocket(
    url: ApiConstants.chatWsUrl,
    tokenProvider: () => session.currentToken,
    extraHeaders: versionHeaders,
  );
  ref.onDispose(socket.dispose);
  return socket;
}
