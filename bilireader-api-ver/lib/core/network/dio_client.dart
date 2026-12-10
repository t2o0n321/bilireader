import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../auth/auth_session_manager.dart';
import '../constants/api_constants.dart';
import '../version/domain/app_version_refresher.dart';
import '../version/domain/app_version_store.dart';
import 'interceptors/adaptive_version_interceptor.dart';
import 'interceptors/auth_failure_interceptor.dart';
import 'interceptors/authorization_interceptor.dart';
import 'interceptors/logging_interceptor.dart';
import 'interceptors/package_name_interceptor.dart';
import 'interceptors/upload_signature_interceptor.dart';
import 'interceptors/version_interceptor.dart';

/// 建立 App 的 Dio client（規範 §7.1）。Base URL / timeout / 攔截器鏈集中於此。
///
/// 攔截器順序（501 強制升級擋路移除後；裝名頭同批新增）：
/// Logging(debug only) → Version → PackageName → AdaptiveVersion(有接版本刷新時) →
/// Authorization → UploadSignature，另加集中處理 401/666 的 AuthFailure（規範 §6.3）。
///
/// PackageName 放 Version 之後、AdaptiveVersion 之前：Request 標頭組裝類
/// 攔截器集中在前（AdaptiveVersion 的 501/403 偵測在回應側，不受此順序影響）；
/// 自適應重試走 `dio.fetch` 重跑全鏈，重試請求同樣經過本攔截器補頭。
/// 理由另記於 docs/架構.md §三。
///
/// [versionStore] 為版本 header 現值來源；[versionRefresher] 有給時才掛自適應
/// 偽裝攔截器（501 → 刷新＋重試一次），沒給則 501 直接走一般錯誤處理。
Dio buildDioClient({
  required AuthSessionManager session,
  required AppVersionStore versionStore,
  required void Function(int code) onAuthFailure,
  AppVersionRefresher? versionRefresher,
  String? Function()? acceptLanguageResolver,
}) {
  final Dio dio = Dio(
    BaseOptions(
      baseUrl: ApiConstants.baseUrl,
      connectTimeout: ApiConstants.connectTimeout,
      receiveTimeout: ApiConstants.receiveTimeout,
      sendTimeout: ApiConstants.sendTimeout,
    ),
  );

  if (kDebugMode) {
    dio.interceptors.add(const LoggingInterceptor());
  }
  dio.interceptors.add(
    VersionInterceptor(
      store: versionStore,
      acceptLanguageResolver: acceptLanguageResolver,
    ),
  );
  dio.interceptors.add(PackageNameInterceptor());
  final AppVersionRefresher? refresher = versionRefresher;
  if (refresher != null) {
    dio.interceptors.add(
      AdaptiveVersionInterceptor(
        refresher: refresher,
        // 重試走完整攔截器鏈：VersionInterceptor 自動改送刷新後的現值。
        retryFetch: (RequestOptions options) => dio.fetch<dynamic>(options),
      ),
    );
  }
  dio.interceptors.add(AuthorizationInterceptor(session));
  dio.interceptors.add(UploadSignatureInterceptor());
  dio.interceptors.add(AuthFailureInterceptor(onAuthFailure));

  return dio;
}
