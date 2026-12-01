import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kursus_payroll_portal/screens/payroll_run_guide.dart';

void main() {
  testWidgets('shows release holds and opens the selected month', (tester) async {
    String? requestedMonth;
    String? openedTask;
    DateTime? openedMonth;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PayrollRunGuide(
      initialMonth: DateTime(2026, 12),
      loadReadiness: (month) async {
        requestedMonth = month;
        return {'total': 3, 'ready': 1, 'approval': 1, 'one_off_review': 1, 'released': 0, 'enabled': true};
      },
      openTask: (task, month) {
        openedTask = task;
        openedMonth = month;
      },
    ))));
    await tester.pumpAndSettle();

    expect(requestedMonth, '2026-12');
    expect(find.text('1 need approval'), findsOneWidget);
    expect(find.text('1 need one-off review'), findsOneWidget);

    final release = find.text('6. Schedule payslip release');
    await tester.scrollUntilVisible(release, 200);
    await tester.tap(release);
    expect(openedTask, 'Payslip Release');
    expect(openedMonth, DateTime(2026, 12));
  });
}
