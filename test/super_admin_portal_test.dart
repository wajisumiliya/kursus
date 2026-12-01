import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kursus_payroll_portal/screens/administration_portal.dart';
import 'package:kursus_payroll_portal/widgets/admin_feature_icon.dart';

void main() {
  testWidgets('desktop dashboard opens the overtime rules page', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: AdministrationPortal()));
    await tester.pumpAndSettle();

    expect(find.text('Super Admin console'), findsOneWidget);
    expect(find.text('Open monthly payroll guide'), findsOneWidget);
    expect(find.byType(AdminFeatureIcon), findsWidgets);
    final overtime = find.text('Change overtime rates');
    await tester.ensureVisible(overtime);
    await tester.tap(overtime);
    await tester.pumpAndSettle();

    expect(find.text('Overtime Rules'), findsWidgets);
    expect(find.text(
      'Set overtime rates for the company or for an individual employee.',
    ), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile drawer closes when selecting a page', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: AdministrationPortal()));
    await tester.pumpAndSettle();

    expect(find.text('Super Admin console'), findsNothing);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.text('Super Admin console'), findsOneWidget);

    await tester.tap(find.text('Monthly Payroll Guide'));
    await tester.pumpAndSettle();
    expect(find.text('Super Admin console'), findsNothing);
    expect(find.text('Run monthly payroll'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
