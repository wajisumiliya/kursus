import 'package:flutter_test/flutter_test.dart';
import 'package:excel_plus/excel_plus.dart' as xls;
import 'package:kursus_payroll_portal/services/company_payroll_workbook.dart';

void main() {
  test(
      'export uses this company branches and saved payroll without inherited templates',
      () {
    final bytes = buildCompanyPayrollWorkbook(
      records: [
        {
          'employee_id': 'BLK011',
          'branch_id': 'HBSP',
          'basic_salary': 2000,
          'epf_employee': 200,
          'epf_employer': 260,
          'net_salary': 1800
        },
        {
          'employee_id': 'NEW002',
          'branch_id': 'SHOP02',
          'basic_salary': 1500,
          'epf_employee': 150,
          'epf_employer': 195,
          'net_salary': 1350
        },
      ],
      employees: {
        'BLK011': {'name': 'Test employee one'},
        'NEW002': {'name': 'Test employee two'}
      },
      branchNames: {'HBSP': 'NEW COMPANY STORE ONE', 'SHOP02': 'NEW COMPANY STORE TWO'},
      month: '2026_11',
    );
    final book = xls.Excel.decodeBytes(bytes);
    expect(
        book.tables.keys.toSet(), {'NEW COMPANY STORE ONE', 'NEW COMPANY STORE TWO'});
    final sheet = book['NEW COMPANY STORE ONE'];
    expect(sheet.cell(xls.CellIndex.indexByString('A1')).value.toString(),
        contains('NEW COMPANY'));
    expect(
        double.parse(
            sheet.cell(xls.CellIndex.indexByString('H3')).value.toString()),
        260);
    expect(
        double.parse(
            sheet.cell(xls.CellIndex.indexByString('N3')).value.toString()),
        1800);
  });
}
