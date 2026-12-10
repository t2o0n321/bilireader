import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../auth/auth_session_manager.dart';
import '../constants/api_constants.dart';
import '../di/infra_providers.dart';
import '../version/domain/app_version_store.dart';
import '../version/version_providers.dart';
import 'app_web_socket.dart';

part 'ws_providers.g.dart';

/// WS 連線送出的版本 header（與 REST VersionInterceptor 同源：讀版本 store 現值，
/// 刷新後的新連線即用新值；doc 08 另列裝置 header，但認證僅靠 raw Authorization，
/// 裝置 header 於 REST 亦未送，故對齊 REST 只送版本）。
Map<String, String> Function() _versionHeaders(AppVersionStore store) =>
    () => store.current.headers;

/// 通知通道（`wss://.../notice`）。keepAlive：整個 App 生命週期共用一條連線。
@Riverpod(keepAlive: true)
AppWebSocket noticeSocket(Ref ref) {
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

/// 私訊通道（`wss://.../chat`）。keepAlive。
@Riverpod(keepAlive: true)
AppWebSocket chatSocket(Ref ref) {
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
