import 'company_config.dart';
import 'dart:typed_data';
import 'package:excel_plus/excel_plus.dart' as xls;
import 'saved_payroll_amounts.dart';

/// Company-neutral exports: branch sheets come from this database, never a
/// previous company's templates, staff names, branch codes or bank information.
Uint8List buildCompanyPayrollWorkbook({
  required List<Map<String, dynamic>> records,
  required Map<String, Map<String, dynamic>> employees,
  required Map<String, String> branchNames,
  required String month,
}) {
  final excel = xls.Excel.createExcel();
  final original = excel.getDefaultSheet() ?? 'Sheet1';
  excel[original];
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final row in records) {
    final employee = employees['${row['employee_id']}'] ?? {};
    final branch =
        '${row['branch_id'] ?? employee['payroll_branch_id'] ?? employee['branch_id'] ?? 'Unassigned'}';
    groups.putIfAbsent(branch, () => []).add(row);
  }
  final used = <String>{};
  for (final entry in groups.entries) {
    final label = branchNames[entry.key] ?? entry.key;
    var name = label.replaceAll(RegExp(r'[\\/?*\[\]:]'), ' ').trim();
    if (name.isEmpty) name = 'Branch';
    if (name.length > 26) name = name.substring(0, 26);
    final base = name;
    var suffix = 1;
    while (used.any((n) => n.toLowerCase() == name.toLowerCase()))
      name = '$base ${suffix++}';
    if (used.isEmpty) excel.rename(original, name);
    used.add(name);
    final sheet = excel[name];
    sheet.appendRow(
        [xls.TextCellValue('${BranchBrand.of(label).name} — Payroll $month — $label — ${BranchBrand.of(label).address}')]);
    sheet.appendRow([
      for (final h in [
        'EMPLOYEE ID',
        'NAME',
        'BRANCH',
        'BASIC',
        'OVERTIME',
        'GROSS',
        'EPF EE',
        'EPF ER',
        'SOCSO EE',
        'SOCSO ER',
        'EIS EE',
        'EIS ER',
        'DEDUCTIONS',
        'NET PAY'
      ])
        xls.TextCellValue(h),
    ]);
    final totals = List<double>.filled(14, 0);
    for (final row in entry.value) {
      final person = employees['${row['employee_id']}'] ?? {};
      final saved = SavedPayrollAmounts.fromRow(row);
      double n(String key) => double.tryParse('${row[key] ?? 0}') ?? 0;
      final values = <dynamic>[
        row['employee_id'],
        person['name'] ?? row['employee_name'] ?? '',
        label,
        n('basic_salary'),
        n('overtime'),
        saved.gross,
        n('epf_employee'),
        n('epf_employer'),
        n('socso_employee'),
        n('socso_employer'),
        n('eis_employee'),
        n('eis_employer'),
        saved.deductions,
        saved.net
      ];
      sheet.appendRow(values.asMap().entries.map((e) {
        if (e.value is num) {
          totals[e.key] += (e.value as num).toDouble();
          return xls.DoubleCellValue((e.value as num).toDouble());
        }
        return xls.TextCellValue('${e.value ?? ''}');
      }).toList());
    }
    sheet.appendRow([
      xls.TextCellValue('TOTAL'),
      null,
      null,
      ...totals.skip(3).map(xls.DoubleCellValue.new)
    ]);
  }
  if (used.isNotEmpty) excel.setDefaultSheet(used.first);
  if (!used.contains(original)) excel.delete(original);
  final bytes = excel.encode();
  if (bytes == null)
    throw StateError('Payroll workbook could not be generated.');
  return Uint8List.fromList(bytes);
}
