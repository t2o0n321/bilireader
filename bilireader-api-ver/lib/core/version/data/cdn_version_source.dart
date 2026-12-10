import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../constants/api_constants.dart';
import '../domain/app_version.dart';
import '../domain/version_source.dart';

/// 來源優先序第二：官方 APK 下載頁（`https://cdn.a.ln.yodu.app/tw/`）解析最新版
/// 本名稱。只認檔名格式 `biliNovel-<名稱>-<build>.apk`（`<檔名>.apk.sha256` 變體
/// 以同一格式命中；**`.apk` 後必須是結尾或 `.sha256`**，`.apk.bak`／`.apk.download`
/// 等後綴變體不認，錨定）；頁内多個檔名取版本名稱最高者。
///
/// CDN 為外部不可信資料：除檔名内的版本名稱外不採用任何內容，格式不符視為失敗。
/// 限制：逾時 5s、回應只讀前 256KB、傳輸失敗最多重試 1 次（解析失敗不重試）。
class CdnVersionSource implements VersionSource {
  CdnVersionSource({Dio? dio, int maxAttempts = 2})
    : _dio = dio ?? Dio(),
      _maxAttempts = maxAttempts {
    // 注入的 Dio 也一律套上 CDN 用逾時（5s）。
    _dio.options
      ..connectTimeout = ApiConstants.versionCdnTimeout
      ..receiveTimeout = ApiConstants.versionCdnTimeout
      ..sendTimeout = ApiConstants.versionCdnTimeout;
  }

  /// 下載頁檔名格式：群組 1 = 版本名稱（點分數字）、群組 2 = build 號。
  /// 結尾錨定：`.apk` 後只容結尾或 `.sha256`，不得再掛單字／點分
  /// 後綴（`(?![\w.])` 排除 `x`、`.bak` 這類續字；引號、空白等分隔符正常結算）。
  static final RegExp _apkPattern = RegExp(
    r'biliNovel-(\d+(?:\.\d+)+)-(\d+)\.apk(?:\.sha256)?(?![\w.])',
  );

  final Dio _dio;
  final int _maxAttempts;

  @override
  Future<String?> fetchLatestVersionName() async {
    for (int attempt = 0; attempt < _maxAttempts; attempt++) {
      String? text;
      try {
        text = await _fetchPageText();
      } on Object {
        text = null; // 傳輸失敗／逾時／非 2xx：於上限內重試。
      }
      if (text != null) {
        return parseLatestVersionName(text); // 解析失敗屬終局失敗，不重試。
      }
    }
    return null;
  }

  /// 由頁面文字解析最新版本名稱；無合法檔名回 null。
  /// 「取最高」準則：名稱有映射者以映射碼（單調建置計數器）為準；映射外的名稱
  /// 視為更新的發布（映射表只會落后於 CDN）優先取；同級再逐段比數值、比 build 號。
  static String? parseLatestVersionName(String pageText) {
    String? latest;
    int latestBuild = -1;
    for (final RegExpMatch m in _apkPattern.allMatches(pageText)) {
      final String name = m.group(1)!;
      final int build = int.tryParse(m.group(2)!) ?? 0;
      final int c = latest == null ? 1 : _compareForLatest(name, latest);
      if (c > 0 || (c == 0 && build > latestBuild)) {
        latest = name;
        latestBuild = build;
      }
    }
    return latest;
  }

  static int _compareForLatest(String a, String b) {
    final int? ca = ApiConstants.versionCodeByName[a];
    final int? cb = ApiConstants.versionCodeByName[b];
    if (ca != null && cb != null) {
      return ca.compareTo(cb);
    }
    if (ca != null) {
      return -1; // b 映射外 → b 較新。
    }
    if (cb != null) {
      return 1;
    }
    return AppVersion.compareNames(a, b);
  }

  /// 取頁面文字：串流讀取、超過 [ApiConstants.versionCdnMaxBytes] 即停止
  ///（CDN 頁面理論上小，此上限防異常大檔塞滿記憶體）。
  Future<String> _fetchPageText() async {
    final Response<ResponseBody> resp = await _dio.get<ResponseBody>(
      ApiConstants.versionCdnUrl,
      options: Options(
        responseType: ResponseType.stream,
        validateStatus: (int? s) => s != null && s >= 200 && s < 300,
      ),
    );
    final List<int> bytes = <int>[];
    await for (final Uint8List chunk
        in resp.data?.stream ?? const Stream<Uint8List>.empty()) {
      bytes.addAll(chunk);
      if (bytes.length >= ApiConstants.versionCdnMaxBytes) {
        break; // await-for 的 break 會取消底層訂閱。
      }
    }
    // 只取前 256KB：單一巨大 chunk 也可能超過上限，精確截斷。
    if (bytes.length > ApiConstants.versionCdnMaxBytes) {
      bytes.removeRange(ApiConstants.versionCdnMaxBytes, bytes.length);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
