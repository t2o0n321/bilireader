import 'dart:convert';
import 'dart:typed_data';

import 'package:bilireader/core/constants/api_constants.dart';
import 'package:bilireader/core/version/data/cdn_version_source.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// CDN 下載頁資料源：解析 / 404 / 格式壞 / 超大回應 / 傳輸重試。全用假適配器，不連外。
class _FakeCdnAdapter implements HttpClientAdapter {
  _FakeCdnAdapter({
    this.pageText = '',
    this.status = 200,
    this.throwOnFetch = 0,
  });

  final String pageText;
  final int status;

  /// 前 N 次呼叫直接擲傳輸層錯誤。
  int throwOnFetch;
  int calls = 0;
  Uri? lastUri;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    lastUri = options.uri;
    if (throwOnFetch > 0) {
      throwOnFetch--;
      throw Exception('transport boom');
    }
    return ResponseBody(
      Stream<Uint8List>.value(Uint8List.fromList(utf8.encode(pageText))),
      status,
    );
  }

  @override
  void close({bool force = false}) {}
}

CdnVersionSource _source(_FakeCdnAdapter adapter) {
  final Dio dio = Dio();
  dio.httpClientAdapter = adapter;
  return CdnVersionSource(dio: dio);
}

void main() {
  group('parseLatestVersionName（純解析）', () {
    test('正常頁：單一 apk 連結取名稱', () {
      expect(
        CdnVersionSource.parseLatestVersionName(
          '<a href="../downloads/biliNovel-1.9.6-1.apk">download</a>',
        ),
        '1.9.6',
      );
    });

    test('.apk.sha256 檔名變體同格式命中', () {
      expect(
        CdnVersionSource.parseLatestVersionName('biliNovel-1.9.6-1.apk.sha256'),
        '1.9.6',
      );
    });

    test('.apk 必須是檔名結尾（錨定）：後綴變體不認，.apk.sha256 保留', () {
      expect(
        CdnVersionSource.parseLatestVersionName('biliNovel-2.0.0-9.apk.bak'),
        isNull,
      );
      expect(
        CdnVersionSource.parseLatestVersionName('biliNovel-1.9.6-1.apk.download'),
        isNull,
      );
      expect(
        CdnVersionSource.parseLatestVersionName('biliNovel-1.9.6-1.apkx'),
        isNull,
      );
      // 同頁混有 .bak 與合法檔：只認合法檔，不把 .bak 的高版本當最新。
      expect(
        CdnVersionSource.parseLatestVersionName(
          'biliNovel-2.0.0-9.apk.bak biliNovel-1.9.6-1.apk',
        ),
        '1.9.6',
      );
      // .apk.sha256 是文件宣稱的刻意寬容，錨定後仍要命中。
      expect(
        CdnVersionSource.parseLatestVersionName(
          'biliNovel-2.0.0-9.apk.sha256',
        ),
        '2.0.0',
      );
    });

    test('多檔名取版本名稱最高（1.10.0 > 1.9.6；1.9.6 依 build 號取高）', () {
      expect(
        CdnVersionSource.parseLatestVersionName(
          <String>[
            'biliNovel-1.74.1-3.apk',
            'biliNovel-1.9.6-1.apk',
            'biliNovel-1.9.6-3.apk',
            'biliNovel-1.10.0-2.apk',
          ].join('\n'),
        ),
        '1.10.0',
      );
      expect(
        CdnVersionSource.parseLatestVersionName(
          'biliNovel-1.9.6-1.apk biliNovel-1.9.6-3.apk',
        ),
        '1.9.6',
      );
    });

    test('格式不符 → null（名稱非數字 / 缺 build / 大小寫不符 / 空頁）', () {
      for (final String junk in <String>[
        'biliNovel-abc-1.apk',
        'biliNovel-1.9.6.apk',
        'bilinovel-1.9.6-1.apk',
        'biliNovel-1.9.6-1x.apk',
        '<html>nothing here</html>',
        '',
      ]) {
        expect(
          CdnVersionSource.parseLatestVersionName(junk),
          isNull,
          reason: junk,
        );
      }
    });
  });

  test('fetch：抓 CDN URL，正常頁回最新版名稱', () async {
    final _FakeCdnAdapter adapter = _FakeCdnAdapter(
      pageText: 'href="../downloads/biliNovel-1.9.6-1.apk.sha256"',
    );
    expect(await _source(adapter).fetchLatestVersionName(), '1.9.6');
    expect(adapter.lastUri.toString(), ApiConstants.versionCdnUrl);
    expect(adapter.calls, 1);
  });

  test('fetch：404 → null（重試上限後放棄）', () async {
    final _FakeCdnAdapter adapter = _FakeCdnAdapter(status: 404);
    expect(await _source(adapter).fetchLatestVersionName(), isNull);
    expect(adapter.calls, 2); // 原一次＋最多重試一次。
  });

  test('fetch：格式壞 → null 且不重試', () async {
    final _FakeCdnAdapter adapter = _FakeCdnAdapter(pageText: 'no apk here');
    expect(await _source(adapter).fetchLatestVersionName(), isNull);
    expect(adapter.calls, 1);
  });

  test('fetch：傳輸失敗最多重試一次', () async {
    final _FakeCdnAdapter adapter = _FakeCdnAdapter(throwOnFetch: 9);
    expect(await _source(adapter).fetchLatestVersionName(), isNull);
    expect(adapter.calls, 2);
  });

  test('fetch：第一次傳輸失敗、重試成功', () async {
    final _FakeCdnAdapter adapter = _FakeCdnAdapter(
      pageText: 'biliNovel-1.9.6-1.apk',
      throwOnFetch: 1,
    );
    expect(await _source(adapter).fetchLatestVersionName(), '1.9.6');
    expect(adapter.calls, 2);
  });

  test('fetch：超大回應只讀前 256KB（上限後的内容不解析）', () async {
    const int cap = ApiConstants.versionCdnMaxBytes;
    // 檔名後留分隔符：錨定後 `.apk` 直接掛字元（無分隔）屬檔名變體、
    // 不認，此處測的是「大小上限截斷」不是「檔名右界」，故補空白分隔。
    const String head = 'biliNovel-1.9.6-1.apk ';
    const String tail = 'biliNovel-2.0.0-1.apk';
    // 高版本檔名放在 256KB 上限之後 → 不應被讀到，解析結果仍是上限内的 1.9.6。
    final _FakeCdnAdapter adapter = _FakeCdnAdapter(
      pageText: '$head${'x' * (cap + 1024)}$tail',
    );
    expect(await _source(adapter).fetchLatestVersionName(), '1.9.6');

    // 合法檔名整包放在上限之後 → 讀不到、視為失敗。
    final _FakeCdnAdapter beyond = _FakeCdnAdapter(
      pageText: '${'x' * (cap + 1024)}$tail',
    );
    expect(await _source(beyond).fetchLatestVersionName(), isNull);
  });
}
