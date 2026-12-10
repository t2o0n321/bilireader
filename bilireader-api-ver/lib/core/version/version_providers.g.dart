// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'version_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 版本 header 現值狀態（持久化：重新啟動沿用上次成功刷新的版本）。

@ProviderFor(appVersionStore)
final appVersionStoreProvider = AppVersionStoreProvider._();

/// 版本 header 現值狀態（持久化：重新啟動沿用上次成功刷新的版本）。

final class AppVersionStoreProvider
    extends
        $FunctionalProvider<AppVersionStore, AppVersionStore, AppVersionStore>
    with $Provider<AppVersionStore> {
  /// 版本 header 現值狀態（持久化：重新啟動沿用上次成功刷新的版本）。
  AppVersionStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appVersionStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appVersionStoreHash();

  @$internal
  @override
  $ProviderElement<AppVersionStore> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppVersionStore create(Ref ref) {
    return appVersionStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppVersionStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppVersionStore>(value),
    );
  }
}

String _$appVersionStoreHash() => r'631d667cf4af24b75354cc9afa441385e6bd83fa';

/// 來源優先序第二：官方 CDN 下載頁版本情報源。

@ProviderFor(versionSource)
final versionSourceProvider = VersionSourceProvider._();

/// 來源優先序第二：官方 CDN 下載頁版本情報源。

final class VersionSourceProvider
    extends $FunctionalProvider<VersionSource, VersionSource, VersionSource>
    with $Provider<VersionSource> {
  /// 來源優先序第二：官方 CDN 下載頁版本情報源。
  VersionSourceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'versionSourceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$versionSourceHash();

  @$internal
  @override
  $ProviderElement<VersionSource> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  VersionSource create(Ref ref) {
    return versionSource(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VersionSource value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VersionSource>(value),
    );
  }
}

String _$versionSourceHash() => r'8a8a92ae9f43c6cd52ffd03d9770c3c153c6cc40';

/// 版本刷新控制器（來源①回寫入口 + 501 觸發的 ②③ 刷新）。

@ProviderFor(versionRefresher)
final versionRefresherProvider = VersionRefresherProvider._();

/// 版本刷新控制器（來源①回寫入口 + 501 觸發的 ②③ 刷新）。

final class VersionRefresherProvider
    extends
        $FunctionalProvider<
          VersionRefresher,
          VersionRefresher,
          VersionRefresher
        >
    with $Provider<VersionRefresher> {
  /// 版本刷新控制器（來源①回寫入口 + 501 觸發的 ②③ 刷新）。
  VersionRefresherProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'versionRefresherProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$versionRefresherHash();

  @$internal
  @override
  $ProviderElement<VersionRefresher> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  VersionRefresher create(Ref ref) {
    return versionRefresher(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(VersionRefresher value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<VersionRefresher>(value),
    );
  }
}

String _$versionRefresherHash() => r'78b6a94aad43a8038be2c343f5e95d5c8c81d0c4';
