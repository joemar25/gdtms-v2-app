import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:fsi_courier_app/core/providers/notifications_provider.dart';
import 'package:fsi_courier_app/core/services/report_service.dart';
import 'package:fsi_courier_app/features/report/report_issue_screen.dart';

class MockReportService extends Mock implements ReportService {}

void main() {
  for (final summary in ['', '   ']) {
    testWidgets('rejects blank summary "$summary" before submitting', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = MockReportService();
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, state) => const ReportIssueScreen()),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportServiceProvider.overrideWithValue(service),
            notificationsUnreadCountProvider.overrideWithValue(0),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byType(TextFormField).first, summary);
      final submit = find.widgetWithText(ElevatedButton, 'Submit Report');
      await tester.scrollUntilVisible(
        submit,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(submit);
      await tester.pump(const Duration(seconds: 1));
      verifyNever(
        () => service.submit(
          type: any(named: 'type'),
          severity: any(named: 'severity'),
          summary: any(named: 'summary'),
          userMessage: any(named: 'userMessage'),
          includeLogs: any(named: 'includeLogs'),
        ),
      );
      expect(find.text('Required'), findsOneWidget);
    });
  }
}
