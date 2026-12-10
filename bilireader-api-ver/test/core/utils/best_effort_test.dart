import 'package:bilireader/core/utils/best_effort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('runBestEffort（清除鏈收尾共用元件）', () {
    test('成功時回傳 true、不拋例外', () async {
      bool ran = false;
      final bool ok = await runBestEffort('t', () async => ran = true);
      expect(ok, isTrue);
      expect(ran, isTrue);
    });

    test('失敗時吞掉例外回傳 false，後續動作仍照常執行', () async {
      bool secondRan = false;
      final bool first = await runBestEffort(
        't.fail',
        () async => throw StateError('dao boom'),
      );
      final bool second = await runBestEffort(
        't.next',
        () async => secondRan = true,
      );
      expect(first, isFalse);
      expect(second, isTrue);
      expect(secondRan, isTrue); // 第一則失敗不阻斷第二則（單步失敗不中斷收尾）
    });
  });
}
