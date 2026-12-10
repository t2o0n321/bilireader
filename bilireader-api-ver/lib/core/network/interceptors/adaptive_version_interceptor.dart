import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../constants/api_constants.dart';
import '../../version/domain/app_version.dart';
import '../../version/domain/app_version_refresher.dart';

/// 自適應版本偽裝攔截器（定案）：HTTP 501、body `code == 501`，
/// **或業務 403「无效的版本信息」**（組合不在站方登記表，實測
/// 走 403 而非 501）觸發「版本刷新＋重試」，**不彈任何升級提示**。
/// 403 只在 code＋msg 兩特徵齊備（[ApiConstants.versionRejectedMessages]）時
/// 比照 501 路徑；其他 403／401／666 通道完全不動。
///
/// - 重試以 [retryFetch]（整個攔截器鏈重跑）送原請求一次，並以
///   `options.extra[retriedKey]` 標記，杜絕無限重試；重試後仍擋路交給一般錯誤處理。
/// - 恢復前先比對「該請求實際送出的版本頭」與刷新器現值：不同 → store 已被
///   並行請求刷新版，直接以現值重試，不刷新、不受節流窗／CDN 放棄影響
///   ；相同 → 委派 [AppVersionRefresher] 刷新（來源優先序與
///   自我保護都在 version 模組），回傳 null → 不重試，原樣放行。
/// - 刷新或重試丟出非 DioException 的例外時，一律放行原始回應／錯誤，
///   handler 必被呼叫，請求不永久懸掛；現值取值段
///（fromSentHeaders／current）同在 try 內，例外由**自身**兜底、不靠 dio
///   版本 zone，收尾語意恆為原始回應／錯誤。
/// - 重試請求重跑 VersionInterceptor，自動改送刷新後的現值，本攔截器
///   不直接改 header（觸發與重試在網路層、版本邏輯在 version 模組，分層規範）。
class AdaptiveVersionInterceptor extends Interceptor {
  AdaptiveVersionInterceptor({
    required AppVersionRefresher refresher,
    required Future<Response<dynamic>> Function(RequestOptions options)
    retryFetch,
  }) : _refresher = refresher,
       _retryFetch = retryFetch;

  /// 已做過版本偽裝重試的請求標記（options.extra）。
  static const String retriedKey = 'adaptive-version-retried';

  final AppVersionRefresher _refresher;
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

  /// HTTP 501 或 body.code==501（比照原 VersionCheckInterceptor 觸發條件）；
  /// 或業務 403＋msg 特徵齊備（比照 501 通道；msg 欄位鍵比照
  /// BaseResponse 寬容讀 `msg`／`message`，站方實測用 `msg`）。
  static bool _requiresUpdate(int? statusCode, Object? body) {
    if (statusCode == ApiConstants.codeUpdateRequired) {
      return true;
    }
    if (body is Map) {
      final Object? code = body['code'];
      if (code is num) {
        if (code.toInt() == ApiConstants.codeUpdateRequired) {
          return true;
        }
        if (code.toInt() == ApiConstants.codeVersionCombinationInvalid &&
            ApiConstants.versionRejectedMessages.contains(
              body['msg'] ?? body['message'],
            )) {
          return true;
        }
      }
    }
    return false;
  }

  static bool _alreadyRetried(RequestOptions options) =>
      options.extra[retriedKey] == true;

  /// 決定能否以新版重試；回 null 代表不重試。標記先於一切寫入（防迴圈）。
  /// 主體（含 fromSentHeaders／current 取值段與刷新）整在同一 try：任何例外
  /// 一律吞掉回 null（兜底由自身程式給，呼叫端
  /// 恆以**原始回應／錯誤**收尾，不靠 dio 版本 zone、語意不偏離 unknown）。
  Future<AppVersion?> _recover(RequestOptions options) async {
    options.extra[retriedKey] = true;
    try {
      final AppVersion? sent = AppVersion.fromSentHeaders(options.headers);
      final AppVersion current = _refresher.current;
      if (sent != null && sent != current) {
        return current; // 舊版頭送出後 store 已被並行請求刷新版：直接重試。
      }
      return await _refresher.refreshFromCdnOrFallback();
    } on Object catch (e) {
      debugPrint('[version] 版本恢復流程丟出例外，放行原請求：$e');
      return null;
    }
  }

  Future<void> _recoverOnResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    final AppVersion? next = await _recover(response.requestOptions);
    if (next == null) {
      handler.next(response); // 擋下原因不是版本號（或節流中）：原樣放行。
      return;
    }
    try {
      handler.resolve(await _retryFetch(response.requestOptions));
    } on DioException catch (e) {
      handler.reject(e); // 重試結果以重試的錯誤為準（內層鏈已做過各攔截器）。
    } on Object catch (e) {
      debugPrint('[version] 重試丟出非預期例外，放行原回應：$e');
      handler.next(response); // 不懸掛。
    }
  }

  Future<void> _recoverOnError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final AppVersion? next = await _recover(err.requestOptions);
    if (next == null) {
      handler.next(err); // 不重試：原錯誤交給一般錯誤處理。
      return;
    }
    try {
      handler.resolve(await _retryFetch(err.requestOptions));
    } on DioException catch (e) {
      handler.reject(e); // 同上：內層鏈已跑過，避免 401 等處理雙重觸發。
    } on Object catch (e) {
      debugPrint('[version] 重試丟出非預期例外，放行原錯誤：$e');
      handler.next(err); // 不懸掛。
    }
  }
}
