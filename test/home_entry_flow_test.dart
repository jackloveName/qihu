import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petcare_manager/main.dart';
import 'package:petcare_manager/models.dart';
import 'package:petcare_manager/services/app_update_service.dart';
import 'package:petcare_manager/services/auth_service.dart';

void main() {
  testWidgets('每次进入首页都重新获取 borrowFlag 后再决定是否检查更新', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState.inMemory();
    var profileRequests = 0;
    var updateChecks = 0;
    var serverBorrowFlag = 0;
    await tester.pumpWidget(
      PetCareApp(
        state: state,
        sessionTokenLoader: () async => 'token',
        userProfileLoader: (_) async {
          profileRequests += 1;
          return UserProfile(
            name: '测试账号',
            phone: '13800138000',
            borrowFlag: serverBorrowFlag,
          );
        },
        homeUpdateChecker: (_, _) async {
          updateChecks += 1;
          return const AppUpdateCheckResult(status: UpdateCheckStatus.upToDate);
        },
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(profileRequests, 1);
    expect(state.borrowFlag, 0);
    expect(updateChecks, 0);

    serverBorrowFlag = 1;
    await tester.tap(find.text('首页').last);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(profileRequests, 2);
    expect(state.borrowFlag, 1);
    expect(updateChecks, 1);
  });

  testWidgets('borrowFlag 不是 1 时不请求更新', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var updateChecks = 0;
    await tester.pumpWidget(
      PetCareApp(
        state: AppState.inMemory(),
        sessionTokenLoader: () async => 'token',
        userProfileLoader: (_) async => const UserProfile(
          name: '测试账号',
          phone: '13800138000',
          borrowFlag: 0,
        ),
        homeUpdateChecker: (_, _) async {
          updateChecks += 1;
          return const AppUpdateCheckResult(status: UpdateCheckStatus.upToDate);
        },
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(updateChecks, 0);
  });
}
