import 'dart:async';

import 'package:dio/dio.dart';

import '../../constants/api_constants.dart';
import '../../version/application/version_refresher.dart';
import '../../version/domain/app_version.dart';

/// 自適應版本偽裝攔截器（定案）：HTTP 501 或 body `code == 501` 觸發
/// 「版本刷新＋重試」，**不彈任何升級提示**。
///
/// - 重試以 [retryFetch]（整個攔截器鏈重跑）送原請求一次，並以
///   `options.extra[retriedKey]` 標記，杜絕無限重試；重試後仍 501 交給一般錯誤處理。
/// - 刷新委派 [VersionRefresher]（來源優先序與自我保護都在 version 模組）；
///   回傳 null（同名稱／已是內建最新／節流窗內）→ 不重試，原樣放行。
/// - 重試請求重跑 VersionInterceptor，自動改送 store 刷新後的現值，本攔截器
///   不直接改 header（觸發與重試在網路層、版本邏輯在 version 模組，分層規範）。
class AdaptiveVersionInterceptor extends Interceptor {
  AdaptiveVersionInterceptor({
    required VersionRefresher refresher,
    required Future<Response<dynamic>> Function(RequestOptions options)
    retryFetch,
  }) : _refresher = refresher,
       _retryFetch = retryFetch;

  /// 已做過版本偽裝重試的請求標記（options.extra）。
  static const String retriedKey = 'adaptive-version-retried';

  final VersionRefresher _refresher;
  final Future<Response<dynamic>> Function(RequestOptions options) _retryFetch;

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    if (!_requiresUpdate(response.statusCode, response.data) ||
        _alreadyRetried(response.requestOptions)) {
      handler.next(response);
      return;
    }
    unawaited(_recoverOnResponse(response, handler));
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (!_requiresUpdate(err.response?.statusCode, err.response?.data) ||
        _alreadyRetried(err.requestOptions)) {
      handler.next(err);
      return;
    }
    unawaited(_recoverOnError(err, handler));
  }

  /// HTTP 501 或 body.code==501（比照原 VersionCheckInterceptor 觸發條件）。
  static bool _requiresUpdate(int? statusCode, Object? body) {
    if (statusCode == ApiConstants.codeUpdateRequired) {
      return true;
    }
    if (body is Map) {
      final Object? code = body['code'];
      if (code is num && code.toInt() == ApiConstants.codeUpdateRequired) {
        return true;
      }
    }
    return false;
  }

  static bool _alreadyRetried(RequestOptions options) =>
      options.extra[retriedKey] == true;

  Future<void> _recoverOnResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    final RequestOptions options = response.requestOptions;
    options.extra[retriedKey] = true;
    final AppVersion? next = await _refresher.refreshFromCdnOrFallback();
    if (next == null) {
      handler.next(response); // 擋下原因不是版本號（或節流中）：原樣放行。
      return;
    }
    try {
      handler.resolve(await _retryFetch(options));
    } on DioException catch (e) {
      handler.reject(e); // 重試結果以重試的錯誤為準（內層鏈已做過各攔截器）。
    }
  }

  Future<void> _recoverOnError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final RequestOptions options = err.requestOptions;
    options.extra[retriedKey] = true;
    final AppVersion? next = await _refresher.refreshFromCdnOrFallback();
    if (next == null) {
      handler.next(err); // 不重試：原錯誤交給一般錯誤處理。
      return;
    }
    try {
      handler.resolve(await _retryFetch(options));
    } on DioException catch (e) {
      handler.reject(e); // 同上：內層鏈已跑過，避免 401 等處理雙重觸發。
    }
  }
}
