import 'package:dio/dio.dart';

import '../../constants/api_constants.dart';
import '../../version/domain/app_version.dart';
import '../../version/domain/app_version_store.dart';

/// 版本 header 攔截器（規範 §7.0，對照 VersionInterceptor）。
/// 每個請求加上 App-Version-Code / App-Version-Name；值讀自 [AppVersionStore]
/// 現值（自適應版本定案：不再直接讀硬編常數，刷新後即生效）。
/// `Accept-Language: zh-CN` 僅在 [acceptLanguageResolver] 回傳非空時送出
///（本 App 預設繁中，預設不送）。
class VersionInterceptor extends Interceptor {
  VersionInterceptor({
    required AppVersionStore store,
    String? Function()? acceptLanguageResolver,
  }) : _store = store,
       _acceptLanguageResolver = acceptLanguageResolver;

  final AppVersionStore _store;
  final String? Function()? _acceptLanguageResolver;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final AppVersion version = _store.current;
    options.headers[ApiConstants.headerVersionCode] = '${version.code}';
    options.headers[ApiConstants.headerVersionName] = version.name;

    final String? acceptLanguage = _acceptLanguageResolver?.call();
    if (acceptLanguage != null && acceptLanguage.isNotEmpty) {
      options.headers[ApiConstants.headerAcceptLanguage] = acceptLanguage;
    }
    handler.next(options);
  }
}
