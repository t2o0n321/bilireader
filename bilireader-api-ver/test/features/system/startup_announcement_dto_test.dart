import 'package:bilireader/features/system/data/dto/system_dtos.dart';
import 'package:flutter_test/flutter_test.dart';

/// 啟動公告 `latestVersionCode` 型別寬容。
/// 數值與數字字串都要能解析；解析不出來視為缺欄（null）——**公告本體照常
/// 解析成功**，不得整則報廢（修正前：字串直接 TypeError，整則公告＋來源①報廢，
/// AC-T5.2 實測）。
void main() {
  const Map<String, dynamic> base = <String, dynamic>{
    'bid': 1,
    'title': '公告',
    'content': '內容',
    'latestVersionName': '1.9.7',
  };

  test('數字值與數字字串都解析為 int', () {
    expect(
      AppStartupAnnouncementDto.fromJson(<String, dynamic>{
        ...base,
        'latestVersionCode': 80,
      }).latestVersionCode,
      80,
    );
    expect(
      AppStartupAnnouncementDto.fromJson(<String, dynamic>{
        ...base,
        'latestVersionCode': '80',
      }).latestVersionCode,
      80,
    );
    expect(
      AppStartupAnnouncementDto.fromJson(<String, dynamic>{
        ...base,
        'latestVersionCode': ' 81 ',
      }).latestVersionCode,
      81,
    );
  });

  test('浮點截斷語意不變（79.9 → 79，同 AC-T5.1）', () {
    expect(
      AppStartupAnnouncementDto.fromJson(<String, dynamic>{
        ...base,
        'latestVersionCode': 79.9,
      }).latestVersionCode,
      79,
    );
    expect(
      AppStartupAnnouncementDto.fromJson(<String, dynamic>{
        ...base,
        'latestVersionCode': '79.9',
      }).latestVersionCode,
      79,
    );
  });

  test('解析不出來 → null（缺欄語意），其餘欄照常（公告不報廢）', () {
    for (final Object? junk in <Object?>['abc', {}, true, <String, dynamic>{}]) {
      final AppStartupAnnouncementDto dto =
          AppStartupAnnouncementDto.fromJson(<String, dynamic>{
            ...base,
            'latestVersionCode': junk,
          });
      expect(dto.latestVersionCode, isNull, reason: '$junk');
      expect(dto.title, '公告'); // 整則公告仍解析成功、照常顯示。
      expect(dto.latestVersionName, '1.9.7');
    }
  });

  test('欄位缺失／null → null（缺欄語意不變）', () {
    expect(
      AppStartupAnnouncementDto.fromJson(base).latestVersionCode,
      isNull,
    );
    expect(
      AppStartupAnnouncementDto.fromJson(<String, dynamic>{
        ...base,
        'latestVersionCode': null,
      }).latestVersionCode,
      isNull,
    );
  });
}
