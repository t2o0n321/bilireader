// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ws_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 通知通道（`wss://.../notice`）。keepAlive：整個 App 生命週期共用一條連線。

@ProviderFor(noticeSocket)
final noticeSocketProvider = NoticeSocketProvider._();

/// 通知通道（`wss://.../notice`）。keepAlive：整個 App 生命週期共用一條連線。

final class NoticeSocketProvider
    extends $FunctionalProvider<AppWebSocket, AppWebSocket, AppWebSocket>
    with $Provider<AppWebSocket> {
  /// 通知通道（`wss://.../notice`）。keepAlive：整個 App 生命週期共用一條連線。
  NoticeSocketProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'noticeSocketProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$noticeSocketHash();

  @$internal
  @override
  $ProviderElement<AppWebSocket> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppWebSocket create(Ref ref) {
    return noticeSocket(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppWebSocket value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppWebSocket>(value),
    );
  }
}

String _$noticeSocketHash() => r'5b960fb55b1ea347cba6af593c02aecd20f51e50';

/// 私訊通道（`wss://.../chat`）。keepAlive。登入態綁定見 [_watchLoginSwitch]。

@ProviderFor(chatSocket)
final chatSocketProvider = ChatSocketProvider._();

/// 私訊通道（`wss://.../chat`）。keepAlive。登入態綁定見 [_watchLoginSwitch]。

final class ChatSocketProvider
    extends $FunctionalProvider<AppWebSocket, AppWebSocket, AppWebSocket>
    with $Provider<AppWebSocket> {
  /// 私訊通道（`wss://.../chat`）。keepAlive。登入態綁定見 [_watchLoginSwitch]。
  ChatSocketProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'chatSocketProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$chatSocketHash();

  @$internal
  @override
  $ProviderElement<AppWebSocket> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppWebSocket create(Ref ref) {
    return chatSocket(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppWebSocket value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppWebSocket>(value),
    );
  }
}

String _$chatSocketHash() => r'a43cd1dcd07d8f22df0f81d7d71c2f80e8f622cc';
