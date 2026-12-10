import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../di/infra_providers.dart';
import '../router/auth_controller.dart';
import '../version/version_providers.dart';
import 'dio_client.dart';

part 'dio_provider.g.dart';

/// 全域 Dio（規範 §7.1）。掛上 session、自適應版本刷新與 401/666 集中處理的回呼。
/// 501 不再阻擋 App，改為「刷新版本情報＋重試一次」（定案）。
@Riverpod(keepAlive: true)
Dio dio(Ref ref) {
  return buildDioClient(
    session: ref.watch(authSessionManagerProvider),
    versionStore: ref.watch(appVersionStoreProvider),
    versionRefresher: ref.watch(versionRefresherProvider),
    onAuthFailure: (int code) => unawaited(
      ref.read(authControllerProvider.notifier).onAuthFailure(code),
    ),
  );
}
