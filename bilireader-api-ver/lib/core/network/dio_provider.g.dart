// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'dio_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 全域 Dio（規範 §7.1）。掛上 session、自適應版本刷新與 401/666 集中處理的回呼。
/// 501 不再阻擋 App，改為「刷新版本情報＋重試一次」（定案）。

@ProviderFor(dio)
final dioProvider = DioProvider._();

/// 全域 Dio（規範 §7.1）。掛上 session、自適應版本刷新與 401/666 集中處理的回呼。
/// 501 不再阻擋 App，改為「刷新版本情報＋重試一次」（定案）。

final class DioProvider extends $FunctionalProvider<Dio, Dio, Dio>
    with $Provider<Dio> {
  /// 全域 Dio（規範 §7.1）。掛上 session、自適應版本刷新與 401/666 集中處理的回呼。
  /// 501 不再阻擋 App，改為「刷新版本情報＋重試一次」（定案）。
  DioProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'dioProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$dioHash();

  @$internal
  @override
  $ProviderElement<Dio> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Dio create(Ref ref) {
    return dio(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Dio value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Dio>(value),
    );
  }
}

String _$dioHash() => r'c6d1512a26bc47f78a75a0fe63c316558b4366d0';
