import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/payroll.dart';
import 'payroll_calculation_service.dart';

class PdfService {
  static const payslipPageFormat = PdfPageFormat(
    148 * PdfPageFormat.mm,
    95 * PdfPageFormat.mm,
  );

  static Future<Uint8List> buildPayslip({
    required Employee employee,
    required PayrollRecord p,
    String branchAddress = '',
    String branchName = '',
    List<PayrollRecord> history = const [],
    List<AttendanceRecord> attendance = const [],
  }) async {
    final branchKey = '$branchName $branchAddress ${employee.branchId}'.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final isSungaiPetani = branchKey.contains('sungaipetani') || employee.branchId.toUpperCase() == 'TEST-AB03';
    final isAlorSetar = branchKey.contains('alorsetar') || employee.branchId.toUpperCase() == 'TEST-AB01';
    final officialAddress = isSungaiPetani
        ? 'No 70, Jalan Fairuz 4, Kawasan Perusahaan Ringan Bakar Arang, 08000 Sungai Petani, Kedah'
        : isAlorSetar
            ? 'No 9 Taman Seri Astana, Fasa 1, Jln Langgar, Hutan Kampung, 05150 Alor Setar, Kedah'
            : branchAddress.trim();
    if (officialAddress.isEmpty) {
      throw StateError('Branch address unavailable. Assign Alor Setar or Sungai Petani to this employee.');
    }
    final document = pw.Document();
    pw.MemoryImage? logo;

    try {
      final data = await rootBundle.load(isSungaiPetani ? 'assets/hasani_management.png' : 'assets/hasani_management.png');
      logo = pw.MemoryImage(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    } catch (_) {}

    final month = DateFormat('MMMM, yyyy').format(p.period);
    final monthlyAttendance = attendance
        .where((record) =>
            record.employeeId.trim().toUpperCase() ==
                p.employeeId.trim().toUpperCase() &&
            record.date.year == p.period.year &&
            record.date.month == p.period.month)
        .toList();
    var overtimeHours = monthlyAttendance.fold<double>(
        0, (sum, record) => sum + _overtimeHours(record));
    final isForeignEmployee = _isForeignAddress(employee.address);
    final requiredWorkMinutes = isForeignEmployee ? 630 : 450;
    final calendarDays = DateTime(p.period.year, p.period.month + 1, 0).day;
    final unpaidDailyRate = PayrollCalculationService.unpaidDailyRate(
      basicSalary: p.basicSalary,
      month: p.period,
      isForeignEmployee: isForeignEmployee,
    );
    // Keep the exact count on historical payroll generated under older rates.
    final savedUnpaidDays = int.tryParse(
        RegExp(r'Unpaid days: (\d+)\.').firstMatch(p.remarks ?? '')?.group(1) ??
            '');
    final payrollUnpaidDays = p.unpaidLeave <= 0
        ? 0
        : savedUnpaidDays != null && savedUnpaidDays > 0
            ? savedUnpaidDays.clamp(0, calendarDays)
            : unpaidDailyRate > 0
                ? (p.unpaidLeave / unpaidDailyRate)
                    .round()
                    .clamp(0, calendarDays)
                : 0;
    final attendanceUnpaidDays =
        monthlyAttendance.where(_unpaid).length.clamp(0, calendarDays);
    final unpaidDays = payrollUnpaidDays > attendanceUnpaidDays
        ? payrollUnpaidDays
        : attendanceUnpaidDays;

    // UNPAID reports leave time only. Normal-day shortages and late deductions
    // must never turn into fictitious unpaid-leave hours on the payslip.
    final unpaidHours = unpaidDays * requiredWorkMinutes / 60.0;

    // Older cached attendance could omit approval minutes. When payroll has
    // a local OT amount, retain a monetary fallback so the payslip never shows
    // zero hours for paid overtime.
    if (overtimeHours <= 0 && !isForeignEmployee && p.overtime > 0) {
      final hourlyOtRate = p.basicSalary > 0
          ? (p.basicSalary / 26.0 / (requiredWorkMinutes / 60.0)) * 1.5
          : 0.0;
      if (hourlyOtRate > 0) overtimeHours = p.overtime / hourlyOtRate;
    }

    final income = <String, double>{
      'BASIC PAY': p.salaryBase,
      'ELAUN KEDATANGAN': p.elaunKedatangan,
      'ELAUN PERKHIDMATAN': p.elaunPerkhidmatan,
      'ELAUN KERAJINAN': p.elaunKerajinan,
      'ELAUN MAKANAN': p.elaunMakanan,
      'OVERTIME': p.overtime,
      'CUTI UMUM': p.cutiUmum,
      'BONUS': p.bonus,
      if (p.commission +
              p.otherEarnings +
              p.housingAllowance +
              p.travelAllowance !=
          0)
        'OTHER EARNINGS': p.commission +
            p.otherEarnings +
            p.housingAllowance +
            p.travelAllowance,
    };
    final deductions = <String, double>{
      'ADVANCE': p.advanceDeduction,
      'LOAN': p.loanDeduction,
      'UNPAID LEAVE': p.unpaidLeave + p.lateDeduction,
      'EPF': p.epfEmployee,
      'SOCSO': p.socsoEmployee,
      'EIS': p.eisEmployee,
      'PCB': p.pcb,
      'ZAKAT': p.zakat,
      if (p.otherDeductionAmount != 0)
        'OTHER DEDUCTIONS': p.otherDeductionAmount,
    };
    final gross = p.storedGrossSalary ?? p.totalEarnings;
    final totalDeductions = p.storedTotalDeductions ?? p.totalDeductions;
    final net = p.netPay;

    document.addPage(
      pw.Page(
        pageFormat: payslipPageFormat,
        margin: const pw.EdgeInsets.symmetric(
          horizontal: 5 * PdfPageFormat.mm,
          vertical: 3 * PdfPageFormat.mm,
        ),
        theme: pw.ThemeData.withFont(
          base: pw.Font.courier(),
          bold: pw.Font.courierBold(),
        ),
        build: (_) => pw.Container(
          decoration: pw.BoxDecoration(
            border: pw.Border.all(width: 1.1, color: PdfColors.black),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _slipHeader(logo, month, employee, officialAddress, isSungaiPetani),
              _ledger(income, deductions),
              _totalsRow(gross, totalDeductions),
              _paymentRow(net, employee, p),
              _contributionAndAttendance(
                p: p,
                overtimeHours: overtimeHours,
                unpaidHours: unpaidHours,
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.fromLTRB(7, 5, 7, 6),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'COMPUTER-GENERATED PAYSLIP',
                      style: const pw.TextStyle(fontSize: 5.5),
                    ),
                    pw.Text(
                      'RECEIVED BY: ____________________',
                      style: const pw.TextStyle(fontSize: 5.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return document.save();
  }

  static pw.Widget _slipHeader(
    pw.MemoryImage? logo,
    String month,
    Employee employee,
    String branchAddress,
    bool isSungaiPetani,
  ) {
    final identityNumber = employee.newIcNo.trim();
    final identityDigitCount =
        identityNumber.replaceAll(RegExp(r'\D'), '').length;
    final identityLabel = identityDigitCount > 10 ? 'I/C NO' : 'PASSPORT NO';

    return pw.Container(
      padding: const pw.EdgeInsets.all(7),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(width: .8)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          if (logo != null)
            pw.Container(
              width: isSungaiPetani ? 75 : 42,
              height: 42,
              margin: const pw.EdgeInsets.only(right: 8),
              child: pw.Image(logo, fit: pw.BoxFit.contain),
            ),
          pw.Expanded(
            flex: 9,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  isSungaiPetani ? 'NEW COMPANY' : 'NEW COMPANY',
                  maxLines: 1,
                  style: pw.TextStyle(
                    fontSize: 5.8,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  branchAddress,
                  style: const pw.TextStyle(fontSize: 6.5, lineSpacing: 1),
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 4),
          pw.Expanded(
            flex: 8,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _headerPair(
                  'EMPLOYEE NAME',
                  employee.name,
                  boldValue: true,
                  maxLines: 2,
                ),
                _headerPair(identityLabel, identityNumber),
                _headerPair('MONTH', month.toUpperCase()),
                _headerPair('EMPLOYEE ID', employee.employeeId),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _headerPair(
    String label,
    String value, {
    bool boldValue = false,
    int maxLines = 1,
  }) {
    final displayValue = value.trim().isEmpty ? '-' : value.trim();
    const style = pw.TextStyle(fontSize: 6, height: 1.25);
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: 48,
          child: pw.Text(label, style: style, maxLines: 1),
        ),
        pw.SizedBox(
          width: 6,
          child: pw.Text(':', style: style),
        ),
        pw.Expanded(
          child: pw.RichText(
            text: pw.TextSpan(
              style: style,
              children: [
                pw.TextSpan(
                  text: displayValue,
                  style: boldValue
                      ? pw.TextStyle(fontWeight: pw.FontWeight.bold)
                      : null,
                ),
              ],
            ),
            maxLines: maxLines,
          ),
        ),
      ],
    );
  }

  static pw.Widget _ledger(
    Map<String, double> income,
    Map<String, double> deductions,
  ) {
    final incomeEntries = income.entries.toList();
    final deductionEntries = deductions.entries.toList();
    final count = incomeEntries.length > deductionEntries.length
        ? incomeEntries.length
        : deductionEntries.length;
    return pw.Table(
      border: const pw.TableBorder(
        verticalInside: pw.BorderSide(width: .55),
      ),
      columnWidths: const {
        0: pw.FlexColumnWidth(3.1),
        1: pw.FlexColumnWidth(1.25),
        2: pw.FlexColumnWidth(3.1),
        3: pw.FlexColumnWidth(1.25),
      },
      children: [
        _ledgerRow('EARNINGS', 'AMOUNT', 'DEDUCTIONS', 'AMOUNT', header: true),
        for (var index = 0; index < count; index++)
          _ledgerRow(
            index < incomeEntries.length ? incomeEntries[index].key : '',
            index < incomeEntries.length
                ? _money(incomeEntries[index].value)
                : '',
            index < deductionEntries.length ? deductionEntries[index].key : '',
            index < deductionEntries.length
                ? _money(deductionEntries[index].value)
                : '',
          ),
      ],
    );
  }

  static pw.TableRow _ledgerRow(
    String earning,
    String earningAmount,
    String deduction,
    String deductionAmount, {
    bool header = false,
  }) {
    return pw.TableRow(
      decoration: header
          ? const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(width: .7)),
            )
          : null,
      children: [
        _ledgerCell(earning, bold: header),
        _ledgerCell(earningAmount, bold: header, right: !header),
        _ledgerCell(deduction, bold: header),
        _ledgerCell(deductionAmount, bold: header, right: !header),
      ],
    );
  }

  static pw.Widget _ledgerCell(
    String value, {
    bool bold = false,
    bool right = false,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.2),
      child: pw.Text(
        value,
        textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(
          fontSize: 6.2,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  static pw.Widget _totalsRow(double gross, double deductions) {
    return pw.Table(
      border: const pw.TableBorder(
        top: pw.BorderSide(width: .8),
        bottom: pw.BorderSide(width: .8),
        verticalInside: pw.BorderSide(width: .55),
      ),
      columnWidths: const {
        0: pw.FlexColumnWidth(3.1),
        1: pw.FlexColumnWidth(1.25),
        2: pw.FlexColumnWidth(3.1),
        3: pw.FlexColumnWidth(1.25),
      },
      children: [
        pw.TableRow(
          children: [
            _ledgerCell('TOTAL EARNINGS', bold: true),
            _ledgerCell(_money(gross), bold: true, right: true),
            _ledgerCell('TOTAL DEDUCTIONS', bold: true),
            _ledgerCell(_money(deductions), bold: true, right: true),
          ],
        ),
      ],
    );
  }

  static pw.Widget _paymentRow(
    double net,
    Employee employee,
    PayrollRecord payroll,
  ) {
    final bankAccount = payroll.bankAccount.isNotEmpty
        ? payroll.bankAccount
        : employee.bankAccount;
    final bankName = payroll.bankName.isNotEmpty
        ? payroll.bankName
        : payroll.bankCode.isNotEmpty
            ? payroll.bankCode
            : employee.bankCode;
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(width: .8)),
      ),
      child: pw.Row(
        children: [
          pw.Expanded(
            flex: 3,
            child: pw.Text(
              'BANK ACC : ${bankName.isEmpty ? '-' : bankName}  ${bankAccount.isEmpty ? '-' : bankAccount}',
              style: const pw.TextStyle(fontSize: 6.2),
            ),
          ),
          pw.Expanded(
            flex: 2,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.end,
              children: [
                pw.Text(
                  'NET PAY  ',
                  style:
                      pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                ),
                pw.Container(
                  padding:
                      const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: pw.BoxDecoration(border: pw.Border.all(width: 1)),
                  child:
                      pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
                    pw.Text('RM ${net.toStringAsFixed(2)}',
                        style: pw.TextStyle(
                            fontSize: 9, fontWeight: pw.FontWeight.bold)),
                    if (payroll.roundingAdjustment != 0)
                      pw.Text(
                          'Rounding RM ${payroll.roundingAdjustment > 0 ? '+' : ''}${payroll.roundingAdjustment.toStringAsFixed(2)}',
                          style: const pw.TextStyle(fontSize: 5.5)),
                  ]),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _contributionAndAttendance({
    required PayrollRecord p,
    required double overtimeHours,
    required double unpaidHours,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(width: .8)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Text(
              'EMPLOYER  EPF ${_money(p.epfEmployer)}  |  SOCSO ${_money(p.socsoEmployer)}  |  EIS ${_money(p.eisEmployer)}',
              style: const pw.TextStyle(fontSize: 5.8, height: 1.3),
            ),
          ),
          pw.SizedBox(width: 8),
          pw.Expanded(
            child: pw.Text(
              'OT ${overtimeHours.toStringAsFixed(2)} HRS  |  UNPAID ${unpaidHours.toStringAsFixed(2)} HRS',
              textAlign: pw.TextAlign.right,
              style: const pw.TextStyle(fontSize: 5.8, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }

  static bool _unpaid(AttendanceRecord record) =>
      record.isUnpaid ||
      PayrollCalculationService.isUnpaidAttendanceStatus(record.status);

  static double _overtimeHours(AttendanceRecord record) {
    final approvedMinutes = record.approvedOtMinutes;
    if (approvedMinutes != null) {
      return approvedMinutes > 0 ? approvedMinutes / 60.0 : 0;
    }
    if (record.overtimeMinutes > 0) {
      return record.overtimeMinutes / 60.0;
    }
    if (!record.otAuthorized) return 0;
    final start = _minutes(record.overtimeIn);
    final end = _minutes(record.overtimeOut);
    return start == null || end == null || end <= start
        ? 0
        : (end - start) / 60.0;
  }

  static int? _minutes(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(value.trim());
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    return hour == null || minute == null || hour > 23 || minute > 59
        ? null
        : hour * 60 + minute;
  }

  static String _money(double value) =>
      value == 0 ? '' : value.toStringAsFixed(2);

  static bool _isForeignAddress(String address) {
    final normalized = address.trim().toUpperCase();
    return normalized.contains('FRN') ||
        normalized.contains('FOREIGN') ||
        normalized.contains('FORGNER');
  }
}
