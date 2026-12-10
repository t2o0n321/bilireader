import 'package:bilireader/core/auth/auth_session_manager.dart';
import 'package:bilireader/core/storage/token_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_stores.dart';

/// delete() 就丟例外的 TokenStore（模擬 secure storage 失敗）。
class _ThrowingDeleteTokenStore implements TokenStore {
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async => token = value;

  @override
  Future<void> delete() async => throw StateError('secure storage down');
}

void main() {
  test('clear 以舊 uid 呼叫 clearOwnerCache，並清 token/uid', () async {
    final FakeTokenStore ts = FakeTokenStore()..token = 't';
    final FakeSessionStore ss = FakeSessionStore()
      ..uid = 42
      ..groupId = 5;
    int? clearedUid;
    final AuthSessionManager m = AuthSessionManager(
      tokenStore: ts,
      sessionStore: ss,
      clearOwnerCache: (int uid) async => clearedUid = uid,
    );
    await m.load();

    await m.clear();

    expect(clearedUid, 42);
    expect(ts.token, isNull);
    expect(ss.uid, isNull);
  });

  test('clear 先落地清 token/uid/groupid，再呼叫 clearOwnerCache（定案順序）', () async {
    final FakeTokenStore ts = FakeTokenStore()..token = 't';
    final FakeSessionStore ss = FakeSessionStore()
      ..uid = 7
      ..groupId = 5;
    bool storesClearedBeforeCallback = false;
    bool memoryClearedBeforeCallback = false;
    late AuthSessionManager m;
    m = AuthSessionManager(
      tokenStore: ts,
      sessionStore: ss,
      clearOwnerCache: (int uid) async {
        // 定案：先讀舊 uid → token/uid/groupid 落地＋記憶體清除
        // → owner-cache 清理。回呼執行時落地與記憶體都應已清零。
        storesClearedBeforeCallback = ts.token == null && ss.uid == null;
        memoryClearedBeforeCallback = m.currentToken == null;
      },
    );
    await m.load();

    await m.clear();

    expect(storesClearedBeforeCallback, isTrue);
    expect(memoryClearedBeforeCallback, isTrue);
  });

  test('clearOwnerCache 回呼拋例外不外漏，清除仍全部完成（收口保證）', () async {
    final FakeTokenStore ts = FakeTokenStore()..token = 't';
    final FakeSessionStore ss = FakeSessionStore()..uid = 9;
    final AuthSessionManager m = AuthSessionManager(
      tokenStore: ts,
      sessionStore: ss,
      clearOwnerCache: (int uid) async => throw StateError('dao boom'),
    );
    await m.load();

    // 修正前：回呼例外沿 clear() 外抛、打斷呼叫端登出鏈（迴圈風暴根源之一）。
    await expectLater(m.clear(), completes);

    expect(ts.token, isNull);
    expect(ss.uid, isNull);
    expect(m.currentToken, isNull);
    expect(m.isLoggedIn, isFalse);
  });

  test('tokenStore.delete 拋例外時 sessionStore 仍清、記憶體仍歸零、不外抛', () async {
    final _ThrowingDeleteTokenStore ts = _ThrowingDeleteTokenStore()
      ..token = 't';
    final FakeSessionStore ss = FakeSessionStore()..uid = 3;
    final AuthSessionManager m = AuthSessionManager(
      tokenStore: ts,
      sessionStore: ss,
    );
    await m.load();

    await expectLater(m.clear(), completes);

    expect(ss.uid, isNull); // 單步失敗不阻斷後續步驟
    expect(m.currentToken, isNull); // 記憶體無條件歸零，不復用失效 token
    expect(m.isLoggedIn, isFalse);
  });

  test('未提供 clearOwnerCache 時 clear 仍正常', () async {
    final FakeTokenStore ts = FakeTokenStore()..token = 't';
    final FakeSessionStore ss = FakeSessionStore()..uid = 1;
    final AuthSessionManager m = AuthSessionManager(
      tokenStore: ts,
      sessionStore: ss,
    );
    await m.load();

    await m.clear();

    expect(ts.token, isNull);
  });
}
