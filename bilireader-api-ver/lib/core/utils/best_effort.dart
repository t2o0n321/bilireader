import 'package:flutter/foundation.dart';

/// 執行一則「失敗可容忍」的收尾動作：吞掉例外、記 log、不中斷呼叫端。
///
/// 成功回傳 true；失敗以 `[tag]` 記 log 並回傳 false。供登出／401 失效清除鏈
/// 等**必須走完**的收尾使用：單步失敗不得讓後續步驟
/// 跳過、也不得把例外外抛中斷登出。例外於此處被吞掉，呼叫端以回傳值決定
/// 是否另有補償動作。
Future<bool> runBestEffort(String tag, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } on Object catch (e, s) {
    debugPrint('[$tag] 最佳努力動作失敗（僅記錄，不中斷流程）：$e\n$s');
    return false;
  }
}
