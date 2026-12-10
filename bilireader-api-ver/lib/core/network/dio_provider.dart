import 'dart:async';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../di/infra_providers.dart';
import '../router/auth_controller.dart';
import 'dio_client.dart';

part 'dio_provider.g.dart';

/// 全域 Dio（規範 §7.1）。掛上 session 與 401/666 集中處理的回呼。
/// 501 不再阻擋 App（強制升級擋路已移除，定案）。
@Riverpod(keepAlive: true)
Dio dio(Ref ref) {
  return buildDioClient(
    session: ref.watch(authSessionManagerProvider),
    onAuthFailure: (int code) => unawaited(
      ref.read(authControllerProvider.notifier).onAuthFailure(code),
    ),
  );
}
