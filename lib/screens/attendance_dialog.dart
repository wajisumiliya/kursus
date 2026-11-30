// ignore_for_file: unused_field, deprecated_member_use

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'supabase_service.dart';
import '../services/attendance_pdf_service.dart';
import '../services/attendance_net_hours.dart';
import '../services/attendance_working_rules.dart';
import '../services/attendance_payroll_service.dart';
import '../services/app_service.dart';
import '../services/neon_api.dart';
import '../services/payroll_calculation_service.dart';
import '../widgets/employee_photo.dart';

// ============================================================================
// ATTENDANCE DIALOG
// ============================================================================

/// Attendance / payroll calculation rules:
/// - Entered working time defaults to Present; Late is not assigned automatically.
/// - Unpaid: automatically based on attendance rows marked unpaid by Admin.
/// - Public holiday: only counted when Admin marks the day as public holiday
///   and the employee actually worked.
/// - Local OT is calculated from net hours above the full allocated shift;
///   Admin may override it. Foreign-staff OT remains Admin-entered.
/// The payroll service should consume these attendance totals.
///
class AttendanceDialog extends StatefulWidget {
  const AttendanceDialog({
    super.key,
    required this.employee,
    required this.month,
    required this.branchId,
    this.editable = true,
    this.showSubmitButton = false,
    this.adminView = false,
  });

  final Map<String, dynamic> employee;
  final DateTime month;
  final String branchId;

  /// Whether this user may edit attendance in the current sheet.
  final bool editable;
  final bool showSubmitButton;
  final bool adminView;

  @override
  State<AttendanceDialog> createState() => _AttendanceDialogState();
}

class _AttendanceDialogState extends State<AttendanceDialog> {
  late final List<AttendanceDayControllers> controllers;

  late final int daysInMonth;

  bool loading = true;
  bool saving = false;
  bool printingAttendance = false;
  bool submitted = false;
  final Set<int> _submittedDays = <int>{};
  bool _showBreakAttendanceOnMobile = false;
  String? loadError;
  Timer? _liveRefreshTimer;

  String get _watermarkBranchName {
    final branch = AppService.instance.branchById(widget.branchId);
    final name = branch?.branchName ??
        widget.employee['branch_name']?.toString() ??
        widget.employee['branchName']?.toString() ??
        widget.branchId;
    return name.trim().isEmpty ? widget.branchId : name.trim();
  }

  double _requiredWorkHours = 7.5;
  bool _isLocalStaff = true;
  bool _salaryRuleLoaded = false;
  String _salaryAddress = '';
  bool get _isForeignEmployee => AttendanceWorkingRules.isForeign(
      widget.employee['address'], _salaryAddress);
  final Map<int, Map<String, dynamic>> _weeklyRoster = {};
  final Map<int, Map<String, dynamic>> _dailyRoster = {};

  // ==========================================================================
  // INIT / DISPOSE
  // ==========================================================================

  @override
  void initState() {
    super.initState();

    daysInMonth = DateUtils.getDaysInMonth(
      widget.month.year,
      widget.month.month,
    );

    controllers = List.generate(
      daysInMonth,
      (_) => AttendanceDayControllers(),
    );

    _loadAttendance();

    // Refresh employee attendance from the authenticated data service.
    // Avoid subscribing to the legacy Supabase Realtime attendance table.
    if (!widget.editable) {
      _liveRefreshTimer = Timer.periodic(
        const Duration(minutes: 5),
        (_) => _loadAttendance(silent: true),
      );
    }
  }

  @override
  void dispose() {
    _liveRefreshTimer?.cancel();
    for (final controller in controllers) {
      controller.dispose();
    }

    super.dispose();
  }

  // ==========================================================================
  // EMPLOYEE HELPERS
  // ==========================================================================

  String _employeeId() {
    return (widget.employee['employee_id'] ?? widget.employee['id'] ?? '')
        .toString();
  }

  bool get _isOvertimeEligible =>
      PayrollCalculationService.isEmployeeOvertimeEligible(_employeeId());

  String _employeeName() {
    return widget.employee['name']?.toString() ?? 'Employee';
  }

  String _department() {
    return widget.employee['department']?.toString() ?? '';
  }

  String _section() {
    return widget.employee['section']?.toString() ?? '';
  }

  bool _toBool(dynamic value) {
    if (value is bool) {
      return value;
    }

    return value?.toString().toLowerCase() == 'true';
  }

  int _intValue(dynamic value) {
    if (value is num) return value.round();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  Future<void> _loadSalaryWorkingRule(String employeeId) async {
    try {
      Map<String, dynamic>? salary;

      // Production schema uses epf_category. Avoid a failing query on every load.
      final rows = await SupabaseService.database
          .from('employee_salary_defaults')
          .select('eis_applicable,epf_category,address')
          .eq('employee_id', employeeId)
          .limit(1);
      if (rows.isNotEmpty) {
        salary = Map<String, dynamic>.from(rows.first);
      }

      if (salary != null) {
        _salaryAddress = '${salary['address'] ?? ''}';
        final epfCategory =
            (salary['epf_catagory'] ?? salary['epf_category'] ?? '')
                .toString()
                .trim()
                .toLowerCase();
        final eisApplicable = _toBool(salary['eis_applicable']);

        // normal1 has 7:30 target and can receive approved OT.
        // EIS-applicable employees also have 7:30 target and can receive OT.
        // EIS-not-applicable employees have 10:30 target and no OT.
        if (epfCategory == 'normal1' || eisApplicable) {
          _requiredWorkHours = 7.5;
          _isLocalStaff = true;
        } else {
          _requiredWorkHours = 10.5;
          _isLocalStaff = false;
        }
      }
    } finally {
      _salaryRuleLoaded = true;
    }
  }

  // ==========================================================================
  // LOAD ATTENDANCE
  // ==========================================================================

  Future<void> _loadAttendance({bool silent = false}) async {
    try {
      final employeeId = _employeeId();

      if (employeeId.trim().isEmpty) {
        throw Exception(
          'Employee ID is missing.',
        );
      }

      // Attendance rows and sheet dependencies are independent. Loading them
      // concurrently removes one complete network round-trip from every open.
      final results = await Future.wait<Object>([
        SupabaseService.getAttendanceByEmployeeMonth(
          employeeId,
          widget.month.year,
          widget.month.month,
        ),
        AppService.instance.loadAttendanceSheetDependencies(
          employeeId: employeeId,
          year: widget.month.year,
          month: widget.month.month,
        ),
      ]);
      final allRows = results[0] as List<Map<String, dynamic>>;
      _loadedAttendanceDays
        ..clear()
        ..addAll(allRows.map((row) => DateTime.tryParse('${row['attendance_date']}')?.day).whereType<int>());
      final dependencies = results[1] as Map<String, dynamic>;
      final salary = dependencies['salary'];
      if (salary is Map) {
        _salaryAddress = '${salary['address'] ?? ''}';
        final epfCategory =
            (salary['epf_category'] ?? '').toString().trim().toLowerCase();
        final eisApplicable = _toBool(salary['eis_applicable']);
        if (epfCategory == 'normal1' || eisApplicable) {
          _requiredWorkHours = 7.5;
          _isLocalStaff = true;
        } else {
          _requiredWorkHours = 10.5;
          _isLocalStaff = false;
        }
      }
      _salaryRuleLoaded = true;
      final monthly = dependencies['monthly_rosters'] as List;
      final daily = dependencies['daily_rosters'] as List;
      _weeklyRoster
        ..clear()
        ..addEntries(monthly.map((value) {
          final row = Map<String, dynamic>.from(value as Map);
          return MapEntry(_intValue(row['week_number']), row);
        }));
      _dailyRoster
        ..clear()
        ..addEntries(daily.map((value) {
          final row = Map<String, dynamic>.from(value as Map);
          return MapEntry(
              DateTime.parse(row['roster_date'].toString()).day, row);
        }));

      final rows = widget.editable || AppService.instance.isBranch
          ? allRows
          : allRows.where((row) => _toBool(row['is_submitted'])).toList();

      _lockedApprovalDays
        ..clear()
        ..addAll(allRows
            .where((row) => row['approval_status'] == 'approved' &&
                dependencies['lock_after_approval'] != false)
            .map((row) => DateTime.tryParse('${row['attendance_date']}')?.day)
            .whereType<int>());
      _submittedDays.clear();
      for (final row in allRows) {
        if (!_toBool(row['is_submitted'])) continue;
        final submittedDate =
            DateTime.tryParse((row['attendance_date'] ?? '').toString());
        if (submittedDate != null) _submittedDays.add(submittedDate.day);
      }
      submitted = _submittedDays.isNotEmpty;

      for (final row in rows) {
        final date = DateTime.tryParse(
          (row['attendance_date'] ?? '').toString(),
        );

        if (date == null) continue;

        if (date.year != widget.month.year ||
            date.month != widget.month.month) {
          continue;
        }

        if (date.day < 1 || date.day > daysInMonth) {
          continue;
        }

        final c = controllers[date.day - 1];

        c.workingIn.text =
            (row['check_in'] ?? row['working_in'] ?? '').toString();

        c.workingOut.text =
            (row['check_out'] ?? row['working_out'] ?? '').toString();

        c.morningIn.text = (row['morning_in'] ?? '').toString();

        c.morningOut.text = (row['morning_out'] ?? '').toString();

        c.afternoonIn.text = (row['afternoon_in'] ?? '').toString();

        c.afternoonOut.text = (row['afternoon_out'] ?? '').toString();

        // IMPORTANT:
        // These database columns are kept for compatibility,
        // but the UI treats them as EVENING BREAK.
        c.overtimeIn.text = (row['overtime_in'] ?? '').toString();

        c.overtimeOut.text = (row['overtime_out'] ?? '').toString();

        c.status = (row['status'] ?? '')
            .toString()
            .trim()
            .replaceAll('PH-GUNTI', 'PH-GANTI');
        if (c.status.toUpperCase() == 'UL') c.status = 'UL-UNPAID';
        c.otRequested = _toBool(row['ot_requested']);
        c.otAuthorized = _toBool(row['ot_authorized']);
        c.isUnpaid = _toBool(row['is_unpaid']);
        c.isPublicHoliday = _toBool(row['is_public_holiday']);

        c.savedNetWorkingMinutes = _intValue(row['net_working_minutes']);
        c.savedOvertimeMinutes = _intValue(row['overtime_minutes']);
        c.approvedOtMinutes = _intValue(row['approved_ot_minutes']);
        c.hasManualOtOverride = _toBool(row['ot_manual_override']);
        if (_isOvertimeEligible) {
          c.approvedOtHours.text = c.hasManualOtOverride
              ? _directOtHoursText(c.approvedOtMinutes)
              : '';
        } else {
          c.otRequested = false;
          c.otAuthorized = false;
          c.savedOvertimeMinutes = 0;
          c.approvedOtMinutes = 0;
          c.hasManualOtOverride = false;
          c.approvedOtHours.clear();
        }
      }
    } catch (e) {
      loadError = e.toString();
    }

    if (!mounted) return;

    setState(() {
      loading = false;
    });
  }

  bool get _canEdit => widget.editable;

  bool _canEditDay(int day) {
    if (!_canEdit || _lockedApprovalDays.contains(day)) return false;
    if (widget.adminView) return true;
    if (_submittedDays.contains(day)) return false;
    final session = AppService.instance;
    return !session.isBranch || session.hasPortalPermission(
      _loadedAttendanceDays.contains(day) ? 'branch_attendance_edit' : 'branch_attendance_entry',
    );
  }

  int? get _nextSubmissionEnd {
    for (final checkpoint in <int>[10, 20, daysInMonth]) {
      if (!_submittedDays.contains(checkpoint)) return checkpoint;
    }
    return null;
  }

  final _loadedAttendanceDays = <int>{};
  final _lockedApprovalDays = <int>{};

  bool get _canSubmitCheckpoint => !saving && (widget.adminView || _nextSubmissionEnd != null);

  String get _submissionButtonLabel {
    if (widget.adminView) return saving ? 'Submitting...' : 'Submit Month for Review';
    final end = _nextSubmissionEnd;
    if (end == null) return 'Month Fully Submitted';
    if (saving) return 'Submitting...';
    return 'Submit Days 1-$end';
  }

  // ==========================================================================
  // BUILD
  // ==========================================================================

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Dialog(
        child: SizedBox(
          width: 400,
          height: 250,
          child: Center(
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }

    if (loadError != null) {
      return Dialog(
        child: SizedBox(
          width: 450,
          child: Padding(
            padding: const EdgeInsets.all(30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: Colors.red,
                  size: 55,
                ),
                const SizedBox(height: 15),
                const Text(
                  'Unable to load attendance',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  loadError!,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 25),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: saving
                          ? null
                          : () {
                              Navigator.of(
                                context,
                              ).pop();
                            },
                      child: const Text('Close'),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: saving
                          ? null
                          : () {
                              setState(() {
                                loading = true;
                                loadError = null;
                              });

                              _loadAttendance();
                            },
                      icon: const Icon(
                        Icons.refresh,
                      ),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(10),
      child: SizedBox(
        width: 1250,
        height: MediaQuery.of(context).size.height * .94,
        child: Column(
          children: [
            _attendanceDialogHeader(),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 720) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _workingAttendanceCard()),
                          const SizedBox(width: 12),
                          Expanded(child: _breakAttendanceCard()),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: const [
                              BoxShadow(color: Colors.black12, blurRadius: 8)
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: () => setState(() =>
                                      _showBreakAttendanceOnMobile = false),
                                  icon: const Icon(Icons.schedule_outlined),
                                  label: const Text('Work'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        !_showBreakAttendanceOnMobile
                                            ? const Color(0xFF3155D9)
                                            : Colors.transparent,
                                    foregroundColor:
                                        !_showBreakAttendanceOnMobile
                                            ? Colors.white
                                            : const Color(0xFF3155D9),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: () => setState(() =>
                                      _showBreakAttendanceOnMobile = true),
                                  icon:
                                      const Icon(Icons.free_breakfast_outlined),
                                  label: const Text('Break'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        _showBreakAttendanceOnMobile
                                            ? const Color(0xFFD92F2F)
                                            : Colors.transparent,
                                    foregroundColor:
                                        _showBreakAttendanceOnMobile
                                            ? Colors.white
                                            : const Color(0xFFD92F2F),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 280),
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(
                              scale: Tween<double>(begin: .92, end: 1)
                                  .animate(animation),
                              child: FadeTransition(
                                  opacity: animation, child: child),
                            ),
                            child: KeyedSubtree(
                              key: ValueKey(_showBreakAttendanceOnMobile),
                              child: _showBreakAttendanceOnMobile
                                  ? _breakAttendanceCard()
                                  : _workingAttendanceCard(),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            _attendanceSummary(),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 8,
                    offset: Offset(0, -2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  TextButton(
                    onPressed: saving
                        ? null
                        : () {
                            Navigator.of(
                              context,
                            ).pop();
                          },
                    child: const Text('Close'),
                  ),
                  const Spacer(),
                  if ((AppService.instance.isAdmin && submitted) ||
                      AppService.instance.hasPortalPermission('branch_roster_manage'))
                    OutlinedButton.icon(
                      onPressed: saving
                          ? null
                          : () async {
                              final changed = await _reviewDailyRoster(
                                  daysInMonth,
                                  editingSubmitted: true);
                              if (changed && mounted)
                                await _loadAttendance(silent: true);
                            },
                      icon: const Icon(Icons.edit_calendar_outlined),
                      label: const Text('Edit shift roster'),
                    ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: printingAttendance ? null : _printAttendance,
                    icon: printingAttendance
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.print_outlined),
                    label:
                        Text(printingAttendance ? 'Preparing...' : 'Print A4'),
                  ),
                  const SizedBox(width: 10),
                  if (_canEdit) ...[
                    OutlinedButton.icon(
                      onPressed:
                          saving ? null : () => _saveAttendance(submit: false),
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Save Draft'),
                    ),
                  ],
                  if (widget.showSubmitButton) ...[
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: _canSubmitCheckpoint ? () => _saveAttendance(submit: true) : null,
                      icon: const Icon(Icons.send),
                      label: Text(_submissionButtonLabel),
                    ),
                  ],
                  if (!_canEdit && !widget.showSubmitButton)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: submitted
                            ? Colors.green.shade50
                            : Colors.orange.shade50,
                        borderRadius: BorderRadius.zero,
                      ),
                      child: Text(
                        submitted ? 'Submitted for review' : 'Draft',
                        style: TextStyle(
                          color: submitted
                              ? Colors.green.shade700
                              : Colors.orange.shade700,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _reviewDailyRoster(int submissionEnd,
      {bool editingSubmitted = false}) async {
    if (editingSubmitted && !AppService.instance.isAdmin) return false;
    final firstDay = editingSubmitted
        ? 1
        : List<int>.generate(submissionEnd, (index) => index + 1).firstWhere(
            (day) => !_submittedDays.contains(day),
            orElse: () => 0);
    if (firstDay == 0) return true;

    final shifts = <String, List<dynamic>>{
      '09:00 - 17:30 (60 min break)': ['09:00', '17:30', 60],
      '09:00 - 18:00 (90 min break)': ['09:00', '18:00', 90],
      '09:00 - 20:00 (60 min break)': ['09:00', '20:00', 60],
      '10:00 - 18:30 (60 min break)': ['10:00', '18:30', 60],
      '10:00 - 19:00 (90 min break)': ['10:00', '19:00', 90],
      '11:00 - 20:00 (90 min break)': ['11:00', '20:00', 90],
      '12:00 - 21:00 (90 min break)': ['12:00', '21:00', 90],
      '13:00 - 22:00 (90 min break)': ['13:00', '22:00', 90],
      '09:00 - 21:00 (90 min break)': ['09:00', '21:00', 90],
      '10:00 - 22:00 (90 min break)': ['10:00', '22:00', 90],
      '09:00 - 21:00 (120 min break)': ['09:00', '21:00', 120],
      '09:00 - 19:00 (60 min break)': ['09:00', '19:00', 60],
      '09:00 - 18:00 (60 min break)': ['09:00', '18:00', 60],
    };
    const nonWorking = <String>[
      'OFF',
      'MC',
      'PL',
      'AL',
      'EL',
      'PH',
      'UL-UNPAID',
      'UNPAID'
    ];
    final choices = <int, String?>{};

    for (var day = firstDay; day <= submissionEnd; day++) {
      final existing = _dailyRoster[day] ??
          (editingSubmitted ? _weeklyRoster[((day - 1) ~/ 7) + 1] : null);
      final type = existing?['assignment_type']?.toString() ??
          (existing == null ? '' : 'SHIFT');
      if (type == 'SHIFT') {
        final start = _shortRosterTime(existing?['shift_start']);
        final end = _shortRosterTime(existing?['shift_end']);
        final breaks = _intValue(existing?['break_minutes']);
        for (final entry in shifts.entries) {
          if (entry.value[0] == start &&
              entry.value[1] == end &&
              entry.value[2] == breaks) {
            choices[day] = entry.key;
            break;
          }
        }
        if (choices[day] == null && start.isNotEmpty && end.isNotEmpty) {
          final label = '$start - $end ($breaks min break)';
          shifts[label] = [start, end, breaks];
          choices[day] = label;
        }
      } else if (nonWorking.contains(type)) {
        choices[day] = type;
      } else if (nonWorking.contains(controllers[day - 1].status)) {
        choices[day] = controllers[day - 1].status;
      }
    }

    final originalChoices = Map<int, String?>.of(choices);
    bool savingRoster = false;
    String? rosterError;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Row(children: [
            const Icon(Icons.calendar_month, color: Color(0xFF3155D9)),
            const SizedBox(width: 10),
            Expanded(
                child: Text(
                    '${editingSubmitted ? 'Correct shift roster' : 'Assign roster'}: days $firstDay-$submissionEnd')),
          ]),
          content: SizedBox(
            width: 560,
            height: MediaQuery.of(context).size.height * .68,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '${_employeeName()} • ${DateFormat('MMMM yyyy').format(widget.month)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 5),
              const Text(
                'Assign a shift for each working day. For a non-working day choose OFF, MC, leave, public holiday, or unpaid.',
                style: TextStyle(color: Colors.black54, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  itemCount: submissionEnd - firstDay + 1,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final day = firstDay + index;
                    final date =
                        DateTime(widget.month.year, widget.month.month, day);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        SizedBox(
                          width: 115,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(DateFormat('EEE, dd MMM').format(date),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(
                                    controllers[day - 1].status.isEmpty
                                        ? 'Attendance: not set'
                                        : 'Attendance: ${controllers[day - 1].status}',
                                    style: const TextStyle(
                                        fontSize: 10, color: Colors.black54)),
                              ]),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: choices[day],
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Shift / status',
                                isDense: true,
                                border: OutlineInputBorder()),
                            items: [
                              ...shifts.keys.map((label) => DropdownMenuItem(
                                  value: label,
                                  child: Text(label,
                                      overflow: TextOverflow.ellipsis))),
                              const DropdownMenuItem(
                                  enabled: false, child: Divider()),
                              ...nonWorking.map((status) => DropdownMenuItem(
                                  value: status, child: Text(status))),
                            ],
                            onChanged: savingRoster
                                ? null
                                : (value) => setDialogState(() {
                                      choices[day] = value;
                                      rosterError = null;
                                    }),
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),
              if (rosterError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(rosterError!,
                      style: const TextStyle(
                          color: Colors.red, fontWeight: FontWeight.w600)),
                ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: savingRoster
                    ? null
                    : () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: savingRoster
                  ? null
                  : () async {
                      final missing = <int>[
                        for (var day = firstDay; day <= submissionEnd; day++)
                          if (!editingSubmitted && choices[day] == null) day
                      ];
                      if (missing.isNotEmpty) {
                        setDialogState(() => rosterError =
                            'Assign a roster or status for day(s): ${missing.join(', ')}.');
                        return;
                      }
                      setDialogState(() {
                        savingRoster = true;
                        rosterError = null;
                      });
                      try {
                        final updatedAt =
                            DateTime.now().toUtc().toIso8601String();
                        // The selected screen branch can differ from the
                        // employee's persisted branch (for example, in the
                        // Admin attendance view). The Neon API validates
                        // roster rows against employees.branch_id, just like
                        // the attendance save path below.
                        final employeeBranchId =
                            (widget.employee['branch_id'] ??
                                    widget.employee['branchId'] ??
                                    widget.branchId)
                                .toString()
                                .trim();
                        final rows = <Map<String, dynamic>>[];
                        for (var day = firstDay; day <= submissionEnd; day++) {
                          if (editingSubmitted &&
                              (choices[day] == null ||
                                  choices[day] == originalChoices[day])) {
                            continue;
                          }
                          final choice = choices[day]!;
                          final shift = shifts[choice];
                          final type = shift == null ? choice : 'SHIFT';
                          final row = <String, dynamic>{
                            'branch_id': employeeBranchId,
                            'employee_id': _employeeId(),
                            'roster_date': DateFormat('yyyy-MM-dd').format(
                                DateTime(widget.month.year, widget.month.month,
                                    day)),
                            'assignment_type': type,
                            'shift_start': shift?[0],
                            'shift_end': shift?[1],
                            'break_minutes': shift?[2] ?? 0,
                            'updated_at': updatedAt,
                          };
                          rows.add(row);
                          if (editingSubmitted) {
                            continue;
                          }
                          final attendance = controllers[day - 1];
                          if (shift == null) {
                            attendance.status = type;
                            attendance.isPublicHoliday = type == 'PH';
                            attendance.isUnpaid =
                                (type == 'UNPAID' || type == 'UL-UNPAID');
                          } else if (nonWorking.contains(attendance.status)) {
                            attendance.status = '';
                            attendance.isPublicHoliday = false;
                            attendance.isUnpaid = false;
                          }
                        }
                        if (rows.isNotEmpty) {
                          await AppService.instance.saveNeonDailyRosters(rows);
                          for (final row in rows) {
                            _dailyRoster[
                                DateTime.parse(row['roster_date'] as String)
                                    .day] = row;
                          }
                        }
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (error) {
                        setDialogState(() {
                          savingRoster = false;
                          rosterError = 'Unable to save daily roster: $error';
                        });
                      }
                    },
              icon: savingRoster
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_circle_outline),
              label: Text(savingRoster
                  ? 'Saving...'
                  : editingSubmitted
                      ? 'Save roster corrections'
                      : 'Continue to Submit'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
    return result == true;
  }

  String _shortRosterTime(dynamic value) {
    final text = value?.toString() ?? '';
    return text.length >= 5 ? text.substring(0, 5) : text;
  }

  Future<void> _printAttendance() async {
    if (printingAttendance) return;
    setState(() => printingAttendance = true);

    try {
      await NeonApi.jsonRequest('/api/attendance-sheet/print-permission', method: 'GET');
      double? approvedOtAmount;
      double? lateDeductionAmount;
      double? unpaidDeductionAmount;
      double? payrollBasicSalary;
      var estimatedAmounts = false;
      Map<String, dynamic>? printSalary;
      List<Map<String, dynamic>>? printRosters;
      final role = AppService.instance.currentUser?.role.trim().toUpperCase();
      final scopedPrint = role == 'ADMIN' || role == 'BRANCH';
      if (scopedPrint) {
        final context = await AppService.instance.loadAttendancePrintContext(
          employeeId: _employeeId(),
          year: widget.month.year,
          month: widget.month.month,
        );
        if (context['salary'] is Map) {
          printSalary = {
            ...Map<String, dynamic>.from(context['salary'] as Map),
            'epf_enabled': false,
            'socso_enabled': false,
            'eis_enabled': false,
          };
        }
        printRosters = (context['monthly_rosters'] as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
        final payroll = context['payroll'];
        if (payroll is Map) {
          double amount(dynamic value) => double.tryParse('$value') ?? 0;
          approvedOtAmount = amount(payroll['overtime']);
          lateDeductionAmount = amount(payroll['late_deduction']);
          unpaidDeductionAmount = amount(payroll['unpaid_deduction']);
          payrollBasicSalary = double.tryParse('${payroll['basic_salary']}');
        } else if (printSalary == null) {
          throw StateError(
              'No salary default found for attendance print values.');
        }
      } else {
        try {
          final periodStart = DateTime(widget.month.year, widget.month.month);
          final periodEnd = DateTime(widget.month.year, widget.month.month + 1);
          String dateText(DateTime value) =>
              '${value.year.toString().padLeft(4, '0')}-'
              '${value.month.toString().padLeft(2, '0')}-01';
          final payroll = await SupabaseService.database
              .from('payroll')
              .select('basic_salary,overtime,late_deduction,unpaid_deduction')
              .eq('employee_id', _employeeId())
              .gte('period', dateText(periodStart))
              .lt('period', dateText(periodEnd))
              .maybeSingle();
          double amount(dynamic value) {
            if (value is num) return value.toDouble();
            return double.tryParse(value?.toString() ?? '') ?? 0;
          }

          if (payroll != null) {
            approvedOtAmount = amount(payroll['overtime']);
            lateDeductionAmount = amount(payroll['late_deduction']);
            unpaidDeductionAmount = amount(payroll['unpaid_deduction']);
            payrollBasicSalary = double.tryParse('${payroll['basic_salary']}');
          }
        } catch (_) {
          // Fall back to a read-only calculation when saved payroll is unavailable.
        }
      }

      final days = List<AttendancePrintDay>.generate(daysInMonth, (index) {
        final day = index + 1;
        final c = controllers[index];
        final work = calculateWorkMinutes(c);
        final breaks = _calculateBreakMinutes(c);
        final net = (work - breaks).clamp(0, 24 * 60).toInt();
        return AttendancePrintDay(
          day: day,
          workingIn: c.workingIn.text,
          workingOut: c.workingOut.text,
          morningIn: c.morningIn.text,
          morningOut: c.morningOut.text,
          afternoonIn: c.afternoonIn.text,
          afternoonOut: c.afternoonOut.text,
          eveningIn: c.overtimeIn.text,
          eveningOut: c.overtimeOut.text,
          status: _calculatedAttendanceStatus(day, c),
          workMinutes: work,
          breakMinutes: breaks,
          netMinutes: net,
          overtimeMinutes: _calculateDailyOtMinutes(
            day: day,
            c: c,
            netWorkingMinutes: net,
          ),
          lateMinutes: _calculateLateMinutes(day, c),
          assignedNetMinutes: _assignedNetMinutes(day),
          isUnpaid: c.isUnpaid,
        );
      });

      final attendance = <Map<String, dynamic>>[
        for (final day in days)
          {
            'employee_id': _employeeId(),
            'attendance_date': DateFormat('yyyy-MM-dd').format(
                DateTime(widget.month.year, widget.month.month, day.day)),
            'check_in': day.workingIn,
            'check_out': day.workingOut,
            'status': day.status,
            'net_working_minutes': day.netMinutes,
            'work_minutes': day.workMinutes,
            'break_minutes': day.breakMinutes,
            'overtime_minutes': day.overtimeMinutes,
            'approved_ot_minutes': _isAdminView()
                ? (day.overtimeMinutes > 0 ||
                        controllers[day.day - 1].hasManualOtOverride
                    ? day.overtimeMinutes
                    : null)
                : (controllers[day.day - 1].approvedOtMinutes > 0 ||
                        controllers[day.day - 1].hasManualOtOverride
                    ? controllers[day.day - 1].approvedOtMinutes
                    : null),
            'is_unpaid': controllers[day.day - 1].isUnpaid,
            'is_public_holiday': controllers[day.day - 1].isPublicHoliday,
          },
      ];
      final deductionMinutes =
          AttendancePayrollService.attendanceShortageMinutes(
        employee: {
          ...widget.employee,
          'employee_id': _employeeId(),
          'branch_id': widget.branchId
        },
        salaryDefault: printSalary ??
            {
              'epf_category': _isLocalStaff ? 'normal1' : 'normal',
              'eis_applicable': _isLocalStaff
            },
        attendance: attendance,
        rosterRows: printRosters ??
            [
              for (final entry in _weeklyRoster.entries)
                {
                  ...entry.value,
                  'branch_id': widget.branchId,
                  'week_number': entry.key
                }
            ],
      );
      if (approvedOtAmount == null) {
        final estimate = await AttendancePayrollService.previewEmployeePayroll(
          normalOvertimeMultiplier: await AttendancePayrollService.loadNormalOvertimeMultiplier(widget.month),
          employee: {
            ...widget.employee,
            'employee_id': _employeeId(),
            'branch_id': widget.branchId,
          },
          month: widget.month,
          attendance: attendance,
          salaryDefault: printSalary,
          rosterRows: printRosters,
        );
        if (!estimate.calculated) {
          throw StateError(estimate.message);
        }
        approvedOtAmount = estimate.overtimeAmount;
        lateDeductionAmount = estimate.lateDeduction;
        unpaidDeductionAmount = estimate.unpaidDeduction;
        estimatedAmounts = true;
      }

      final bytes = await AttendancePdfService.build(
        employeeId: _employeeId(),
        employeeName: _employeeName(),
        department: _department(),
        section: _section(),
        branchId: widget.branchId,
        isForeignEmployee: _isForeignEmployee,
        month: widget.month,
        days: days,
        estimatedAmounts: estimatedAmounts,
        deductionMinutes: deductionMinutes,
        basicSalary: double.tryParse('${printSalary?['basic_salary']}') ?? 0,
        payrollBasicSalary: payrollBasicSalary,
        approvedOtAmount: approvedOtAmount,
        lateDeductionAmount: lateDeductionAmount,
        unpaidDeductionAmount: unpaidDeductionAmount,
      );
      await Printing.layoutPdf(
        name:
            'attendance_${_employeeId()}_${DateFormat('yyyy_MM').format(widget.month)}.pdf',
        format: PdfPageFormat.a4,
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (mounted) {
        _showError('Unable to print attendance:\n$error');
      }
    } finally {
      if (mounted) setState(() => printingAttendance = false);
    }
  }
  // ==========================================================================
  // SAVE ATTENDANCE
  // ==========================================================================

  Future<void> _saveAttendance({required bool submit}) async {
    if (saving) return;

    int? submissionEnd;
    if (submit) {
      submissionEnd = widget.adminView ? daysInMonth : _nextSubmissionEnd;
      if (submissionEnd == null) return;
      if (widget.adminView) {
        final rosterReady = await _reviewDailyRoster(submissionEnd);
        if (!rosterReady || !mounted) return;
      }

      final incompleteDays = <int>[
        for (var day = 1; day <= submissionEnd; day++)
          if (!_isNonWorkingDay(day, controllers[day - 1]) &&
              !_hasCompleteWorkingTime(controllers[day - 1]))
            day,
      ];
      if (incompleteDays.isNotEmpty) {
        _showError(
          'Attendance is still missing for working day(s): ${incompleteDays.join(', ')}. Enter attendance times, or choose OFF/MC/leave in the roster.',
        );
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.lock_outline,
              color: Color(0xFF3155D9), size: 34),
          title: Text(widget.adminView ? 'Submit monthly attendance for review?' : 'Submit attendance for days 1-$submissionEnd?'),
          content: Text(
            'Days 1-$submissionEnd will be sent for administrator review.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Review Again'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              icon: const Icon(Icons.lock),
              label: const Text('Submit for review'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final employeeId = _employeeId();

    if (employeeId.trim().isEmpty) {
      _showError(
        'Cannot save attendance: employee ID is missing.',
      );
      return;
    }

    final employeeBranchId = (widget.employee['branch_id'] ??
            widget.employee['branchId'] ??
            widget.branchId)
        .toString();

    setState(() {
      saving = true;
    });

    var savedRows = 0;
    final attendanceRows = <Map<String, dynamic>>[];

    try {
      for (var day = 1; day <= daysInMonth; day++) {
        if (submit && day > submissionEnd!) continue;
        if (!_canEditDay(day)) continue;
        final row = controllers[day - 1];
        var hasManualOtOverride = false;

        if (_isAdminView()) {
          if (!_isOvertimeEligible) {
            row.approvedOtHours.clear();
            row.approvedOtMinutes = 0;
            row.hasManualOtOverride = false;
            row.otRequested = false;
            row.otAuthorized = false;
          } else {
            hasManualOtOverride = row.approvedOtHours.text.trim().isNotEmpty;
            row.hasManualOtOverride = hasManualOtOverride;
            if (_isLocalStaff && !hasManualOtOverride) {
              row.approvedOtMinutes = 0;
              row.otAuthorized = false;
            } else {
              final directOtMinutes =
                  PayrollCalculationService.directOvertimeMinutes(
                      row.approvedOtHours.text);
              if (directOtMinutes == null) {
                throw Exception(
                  'Invalid OT hours on day $day. Enter a number from 0 to 24.',
                );
              }
              row.approvedOtMinutes = directOtMinutes;
              row.otAuthorized = directOtMinutes > 0;
            }
          }
        }

        if (!row.hasData &&
            !(widget.adminView &&
                (row.otAuthorized || row.isUnpaid || row.isPublicHoliday))) {
          continue;
        }

        // ================================================================
        // VALIDATE TIME INPUTS
        // ================================================================

        final timeFields = <String, String>{
          'Working In': row.workingIn.text,
          'Working Out': row.workingOut.text,
          'Morning In': row.morningIn.text,
          'Morning Out': row.morningOut.text,
          'Afternoon In': row.afternoonIn.text,
          'Afternoon Out': row.afternoonOut.text,

          // Kept as overtime_in/out in database,
          // but used as EVENING BREAK.
          'Evening In': row.overtimeIn.text,
          'Evening Out': row.overtimeOut.text,
        };

        for (final entry in timeFields.entries) {
          final value = entry.value.trim();

          if (!_isTimePlaceholder(value) && parseTimeToMinutes(value) == null) {
            throw Exception(
              'Invalid ${entry.key} time on '
              '${DateFormat('dd MMM yyyy').format(
                DateTime(
                  widget.month.year,
                  widget.month.month,
                  day,
                ),
              )}. '
              'Use HH:MM, e.g. 08:30.',
            );
          }
        }

        // ================================================================
        // CALCULATE WORK
        // ================================================================

        final workMinutes = calculateWorkMinutes(row);

        // ================================================================
        // CALCULATE BREAKS
        // ================================================================

        final breakMinutes = _calculateBreakMinutes(row);

        // NET WORKING = WORKING PERIOD - ALL BREAKS.
        final netWorkingMinutes =
            (workMinutes - breakMinutes).clamp(0, 24 * 60).toInt();

        // OT is available only when the employee exceeds the required
        // working hours AND Admin has explicitly authorized OT.
        final dailyOtMinutes = _calculateDailyOtMinutes(
          day: day,
          c: row,
          netWorkingMinutes: netWorkingMinutes,
        );

        // ================================================================
        // SAVE
        // ================================================================

        final attendanceDate =
            '${widget.month.year.toString().padLeft(4, '0')}-'
            '${widget.month.month.toString().padLeft(2, '0')}-'
            '${day.toString().padLeft(2, '0')}';
        attendanceRows.add({
          'id': '${employeeId.trim()}_$attendanceDate',
          'employee_id': employeeId.trim(),
          'branch_id': employeeBranchId.trim(),
          'attendance_date': attendanceDate,
          'check_in': row.workingIn.text.trim().isEmpty
              ? '-'
              : row.workingIn.text.trim(),
          'check_out': row.workingOut.text.trim().isEmpty
              ? '-'
              : row.workingOut.text.trim(),
          'morning_in': row.morningIn.text.trim().isEmpty
              ? null
              : row.morningIn.text.trim(),
          'morning_out': row.morningOut.text.trim().isEmpty
              ? null
              : row.morningOut.text.trim(),
          'afternoon_in': row.afternoonIn.text.trim().isEmpty
              ? null
              : row.afternoonIn.text.trim(),
          'afternoon_out': row.afternoonOut.text.trim().isEmpty
              ? null
              : row.afternoonOut.text.trim(),
          'overtime_in': row.overtimeIn.text.trim().isEmpty
              ? null
              : row.overtimeIn.text.trim(),
          'overtime_out': row.overtimeOut.text.trim().isEmpty
              ? null
              : row.overtimeOut.text.trim(),
          'status': _calculatedAttendanceStatus(day, row),
          'work_minutes': workMinutes,
          'break_minutes': breakMinutes,
          'net_working_minutes': netWorkingMinutes,
          'net_working_duration': formatMinutes(netWorkingMinutes),
          'overtime_minutes': dailyOtMinutes,
          'overtime_duration': formatMinutes(dailyOtMinutes),
          'ot_requested': row.otRequested,
          'ot_authorized': _isAdminView() && dailyOtMinutes > 0,
          if (_isAdminView() || !_isOvertimeEligible) ...{
            'approved_ot_minutes': _isOvertimeEligible
                ? (dailyOtMinutes > 0
                    ? dailyOtMinutes
                    : (hasManualOtOverride ? 0 : null))
                : null,
            'ot_manual_override': _isOvertimeEligible && hasManualOtOverride,
          },
          'is_unpaid': row.isUnpaid,
          'is_public_holiday': row.isPublicHoliday,
        });

        savedRows++;
      }

      if (savedRows == 0 && !submit) {
        throw Exception(
          'Please enter attendance in at least one date row.',
        );
      }

      String? submitStart;
      String? submitEnd;
      if (submit) {
        final start = DateTime(widget.month.year, widget.month.month, 1);
        final end = DateTime(
          widget.month.year,
          widget.month.month,
          submissionEnd! + 1,
        );
        submitStart = start.toIso8601String().substring(0, 10);
        submitEnd = end.toIso8601String().substring(0, 10);
      }

      if (attendanceRows.isEmpty && submitStart != null && submitEnd != null) {
        await AppService.instance.submitNeonAttendance(
          employeeId: employeeId, start: submitStart, end: submitEnd,
        );
      } else {
        await AppService.instance.saveNeonAttendanceRows(
          attendanceRows, submitStart: submitStart, submitEnd: submitEnd,
        );
      }

      if (submit) {
        _submittedDays.addAll(
          List<int>.generate(submissionEnd!, (index) => index + 1),
        );
        submitted = true;
      }

      if (!mounted) return;

      setState(() {
        saving = false;
      });

      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        saving = false;
      });

      _showError(
        'Attendance was NOT saved:\n$e',
      );
    }
  }

  // ==========================================================================
  // ERROR MESSAGE
  // ==========================================================================

  void _showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 8),
        content: Text(message),
      ),
    );
  }

  // ==========================================================================
  // HEADER
  // ==========================================================================

  Widget _attendanceDialogHeader() {
    final name = _employeeName();
    final id = _employeeId();
    final department = _department();
    final section = _section();

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 20,
        vertical: 14,
      ),
      color: const Color(0xFF15965D),
      child: Row(
        children: [
          EmployeePhoto(
            name: name,
            photoUrl: widget.employee['photo_url']?.toString(),
            radius: 25,
            backgroundColor: Colors.white,
            foregroundColor: const Color(0xFF15965D),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    id,
                    department,
                    section,
                  ]
                      .where(
                        (v) => v.isNotEmpty,
                      )
                      .join(' • '),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                DateFormat('MMMM yyyy').format(widget.month),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                submitted ? 'SUBMITTED' : 'DRAFT',
                style: TextStyle(
                  color: submitted ? Colors.white : Colors.white70,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // WORK ATTENDANCE
  // ==========================================================================

  Widget _workingAttendanceCard() {
    const blue = Color(0xFF315AD9);

    return _attendanceTableCard(
      title: 'WORK ATTENDANCE',
      color: blue,
      child: _responsiveAttendanceTable(
        child: Column(
          children: [
            _workHeader(blue),
            Expanded(
              child: Scrollbar(
                thumbVisibility: true,
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: daysInMonth,
                  itemBuilder: (
                    context,
                    index,
                  ) {
                    final day = index + 1;
                    final c = controllers[index];

                    return _workRow(
                      day,
                      c,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _workHeader(Color color) {
    return Container(
      height: 42,
      color: const Color(0xFFE8EEFF),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final widths = _workColumnWidths(constraints.maxWidth);
          return Row(
            children: [
              _headerCell('DATE', widths[0], color),
              _headerCell('CHECK IN', widths[1], color),
              _headerCell('CHECK OUT', widths[2], color),
              _headerCell('TOTAL', widths[3], color),
              _headerCell('NET WORKING HOURS', widths[4], color),
              _headerCell(
                _isAdminView() ? 'OT HOURS' : 'OVERTIME',
                widths[5],
                color,
              ),
              Expanded(
                child: Container(
                  height: double.infinity,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: color)),
                  ),
                  child: Text(
                    'STATUS',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: constraints.maxWidth < 430 ? 9 : 11,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<double> _workColumnWidths(double availableWidth) => [
        availableWidth * .07,
        availableWidth * .12,
        availableWidth * .12,
        availableWidth * .09,
        availableWidth * .15,
        availableWidth * .10,
      ];

  Widget _workRow(
    int day,
    AttendanceDayControllers c,
  ) {
    final total = calculateWorkMinutes(c);
    final breakMinutes = _calculateBreakMinutes(c);
    final netWorkingMinutes = (total - breakMinutes).clamp(0, 24 * 60).toInt();
    final overtimeMinutes = _calculateDailyOtMinutes(
      day: day,
      c: c,
      netWorkingMinutes: netWorkingMinutes,
    );

    return SizedBox(
      height: 42,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final widths = _workColumnWidths(constraints.maxWidth);
          return Row(
            children: [
              _tableCell(day.toString(), widths[0], bold: true),
              _timeInput(
                c.workingIn,
                widths[1],
                day: day,
                focusNode: c.workingInFocus,
                prevFocus:
                    day > 1 ? controllers[day - 2].workingOutFocus : null,
                nextFocus: c.workingOutFocus,
              ),
              _timeInput(
                c.workingOut,
                widths[2],
                day: day,
                focusNode: c.workingOutFocus,
                prevFocus: c.workingInFocus,
                nextFocus:
                    day < daysInMonth ? controllers[day].workingInFocus : null,
              ),
              _tableCell(
                formatMinutes(total),
                widths[3],
                bold: true,
                color: total > 0 ? const Color(0xFF315AD9) : Colors.black54,
              ),
              _tableCell(
                formatMinutes(_displayNetMinutes(day, c, netWorkingMinutes)),
                widths[4],
                bold: true,
                color: _displayNetMinutes(day, c, netWorkingMinutes) > 0
                    ? const Color(0xFF315AD9)
                    : Colors.black54,
              ),
              AttendanceNetHours.isPaidAbsence(
                      _calculatedAttendanceStatus(day, c))
                  ? _tableCell('00:00', widths[5])
                  : !_isOvertimeEligible
                      ? _tableCell('', widths[5])
                      : _isAdminView()
                          ? _directOtInput(
                              c,
                              widths[5],
                              day: day,
                              automaticMinutes:
                                  _isLocalStaff ? overtimeMinutes : null,
                            )
                          : _tableCell(
                              overtimeMinutes <= 0
                                  ? ''
                                  : _directOtHoursText(overtimeMinutes),
                              widths[5],
                              bold: true,
                              color: overtimeMinutes > 0
                                  ? Colors.orange.shade800
                                  : Colors.black38,
                            ),
              Expanded(
                child: Container(
                  height: double.infinity,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    border: Border(
                      right: BorderSide(color: Color(0xFF15965D)),
                      bottom: BorderSide(color: Color(0xFF15965D)),
                    ),
                  ),
                  child: _statusCell(day, c, netWorkingMinutes),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================================================
  // ADMIN PAYROLL OPTIONS
  // ==========================================================================

  bool _isAdminView() => widget.adminView;

  String _directOtHoursText(int minutes) {
    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;
    return remainingMinutes == 0
        ? hours.toString()
        : '$hours.${remainingMinutes.toString().padLeft(2, '0')}';
  }

  Widget _directOtInput(
    AttendanceDayControllers c,
    double width, {
    required int day,
    int? automaticMinutes,
  }) {
    return Container(
      width: width,
      height: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
      decoration: const BoxDecoration(
        border: Border(
          right: BorderSide(color: Color(0xFF15965D)),
          bottom: BorderSide(color: Color(0xFF15965D)),
        ),
      ),
      child: TextField(
        controller: c.approvedOtHours,
        enabled: _canEditDay(day),
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'^\d{0,2}(\.\d{0,2})?')),
        ],
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: Colors.orange.shade900,
        ),
        decoration: InputDecoration(
          hintText: automaticMinutes != null && automaticMinutes > 0
              ? _directOtHoursText(automaticMinutes)
              : 'Hours',
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 2, vertical: 7),
          border: OutlineInputBorder(),
        ),
        onChanged: (value) {
          final minutes =
              PayrollCalculationService.directOvertimeMinutes(value);
          if (minutes == null) return;
          setState(() {
            c.hasManualOtOverride = value.trim().isNotEmpty;
            c.approvedOtMinutes = minutes;
            c.otAuthorized = minutes > 0;
          });
        },
      ),
    );
  }

  int _calculateBreakMinutes(AttendanceDayControllers c) {
    final actual = calculateMinutes(c.morningIn.text, c.morningOut.text) +
        calculateMinutes(c.afternoonIn.text, c.afternoonOut.text) +
        calculateMinutes(c.overtimeIn.text, c.overtimeOut.text);
    return AttendanceWorkingRules.breakMinutes(
      isForeignEmployee: _isForeignEmployee,
      workMinutes: calculateWorkMinutes(c),
      actualMinutes: actual,
      status: c.status,
    );
  }

  int _calculateDailyOtMinutes({
    required int day,
    required AttendanceDayControllers c,
    required int netWorkingMinutes,
  }) {
    if (!_isOvertimeEligible ||
        AttendanceNetHours.isPaidAbsence(_calculatedAttendanceStatus(day, c))) {
      return 0;
    }

    if (_isLocalStaff) {
      if (_isAdminView() && c.approvedOtHours.text.trim().isNotEmpty) {
        return PayrollCalculationService.eligibleOvertimeMinutes(
          c.approvedOtMinutes,
        );
      }
      final actualBreakMinutes = _calculateBreakMinutes(c);
      final allocation = _allocatedShift(day);
      return PayrollCalculationService.automaticLocalOvertimeMinutes(
        isLocalStaff: true,
        // Rebuild gross elapsed work time so an unused portion of the
        // allocated break can never be converted into overtime.
        workMinutes: netWorkingMinutes + actualBreakMinutes,
        actualBreakMinutes: actualBreakMinutes,
        allocatedShiftMinutes: allocation.shiftMinutes,
        allocatedBreakMinutes: allocation.breakMinutes,
      );
    }

    // Foreign-staff overtime retains the existing Admin approval rule.
    return c.otAuthorized
        ? PayrollCalculationService.eligibleOvertimeMinutes(
            c.approvedOtMinutes,
          )
        : 0;
  }

  int _assignedNetMinutes(int day) => AttendanceNetHours.assignedMinutes(
        dailyRoster: _dailyRoster[day],
        weeklyRoster: _weeklyRoster[((day - 1) ~/ 7) + 1],
        fallbackMinutes: (_requiredWorkHours * 60).round(),
      );

  int _displayNetMinutes(int day, AttendanceDayControllers c, int actual) =>
      AttendanceNetHours.displayMinutes(
        status: _calculatedAttendanceStatus(day, c),
        actualMinutes: actual,
        assignedMinutes: _assignedNetMinutes(day),
      );

  ({int shiftMinutes, int breakMinutes}) _allocatedShift(
    int day,
  ) {
    final roster = _dailyRoster[day] ?? _weeklyRoster[((day - 1) ~/ 7) + 1];
    final shiftStart = _clockMinutes(roster?['shift_start']?.toString() ?? '');
    final shiftEnd = _clockMinutes(roster?['shift_end']?.toString() ?? '');
    if (shiftStart != null && shiftEnd != null) {
      var grossMinutes = shiftEnd - shiftStart;
      if (grossMinutes <= 0) grossMinutes += 24 * 60;
      if (grossMinutes > 0) {
        return (
          shiftMinutes: grossMinutes,
          breakMinutes: _intValue(roster?['break_minutes']),
        );
      }
    }

    // Older attendance can have no daily/weekly roster. Local employees still
    // have a one-hour allocated break, and none of that unused allowance may
    // be claimed as OT. A saved roster (including a 90-minute allocation)
    // always takes precedence above.
    const fallbackBreakMinutes = 60;
    return (
      shiftMinutes: (_requiredWorkHours * 60).round() + fallbackBreakMinutes,
      breakMinutes: fallbackBreakMinutes,
    );
  }

  int? _clockMinutes(String value) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(value.trim());
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null || hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }

  bool _isTimePlaceholder(String value) {
    final normalized = value.trim();
    return normalized.isEmpty ||
        normalized == '-' ||
        normalized == '--' ||
        normalized == '--:--';
  }

  bool _isNonWorkingDay(int day, AttendanceDayControllers c) {
    const nonWorkingStatuses = {
      'OFF',
      'MC',
      'PL',
      'AL',
      'EL',
      'PH',
      'PH-OFF',
      'PH-SPL',
      'UL-UNPAID',
      'UNPAID',
    };
    final status = c.status.trim().toUpperCase();
    final rosterStatus = (_dailyRoster[day]?['assignment_type'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    return nonWorkingStatuses.contains(status) ||
        nonWorkingStatuses.contains(rosterStatus);
  }

  bool _hasCompleteWorkingTime(AttendanceDayControllers c) {
    return _clockMinutes(c.workingIn.text) != null &&
        _clockMinutes(c.workingOut.text) != null;
  }

  int _calculateLateMinutes(int day, AttendanceDayControllers c) {
    final actualIn = _clockMinutes(c.workingIn.text);
    final roster = _dailyRoster[day] ?? _weeklyRoster[((day - 1) ~/ 7) + 1];
    final shiftIn = _clockMinutes(roster?['shift_start']?.toString() ?? '');
    if (actualIn == null || shiftIn == null) return 0;
    return (actualIn - shiftIn).clamp(0, 24 * 60).toInt();
  }

  int _calculateEarlyOutMinutes(int day, AttendanceDayControllers c) {
    const checkoutGraceMinutes = 15;
    final actualOut = _clockMinutes(c.workingOut.text);
    final roster = _dailyRoster[day] ?? _weeklyRoster[((day - 1) ~/ 7) + 1];
    final shiftOut = _clockMinutes(roster?['shift_end']?.toString() ?? '');
    if (actualOut == null || shiftOut == null) return 0;
    return (shiftOut - actualOut - checkoutGraceMinutes)
        .clamp(0, 24 * 60)
        .toInt();
  }

  String _calculatedAttendanceStatus(
    int day,
    AttendanceDayControllers c,
  ) {
    const manualStatuses = {
      'OFF',
      'MC',
      'PL',
      'AL',
      'EL',
      'PH',
      'PH-OFF',
      'PH-SPL',
      'PH-GANTI',
      'UL-UNPAID',
      'UNPAID',
    };
    final manual = c.status.trim().toUpperCase();
    if (manualStatuses.contains(manual)) return manual;

    // Employee Portal is read-only and must show the status saved by the
    // branch/admin even when that employee's roster is no longer available.
    if (!widget.editable) {
      return switch (manual) {
        'LATE' => 'Late',
        'EARLY OUT' => 'Early Out',
        'LATE + EARLY OUT' => 'Late + Early Out',
        'PRESENT' => 'Present',
        _ => manual,
      };
    }

    final actualIn = _clockMinutes(c.workingIn.text);
    if (actualIn == null) return '';

    final roster = _dailyRoster[day] ?? _weeklyRoster[((day - 1) ~/ 7) + 1];
    if (roster == null) return 'Present';

    final shiftIn = _clockMinutes(roster['shift_start']?.toString() ?? '');
    final shiftOut = _clockMinutes(roster['shift_end']?.toString() ?? '');
    final actualOut = _clockMinutes(c.workingOut.text);
    final isLate = shiftIn != null && actualIn > shiftIn;
    // Checkout alone receives a 15-minute grace period. Check-in has no grace:
    // even one minute after shift start remains Late.
    final isEarlyOut =
        actualOut != null && shiftOut != null && actualOut < shiftOut - 15;

    if (isLate && isEarlyOut) return 'Late + Early Out';
    if (isLate) return 'Late';
    if (isEarlyOut) return 'Early Out';
    return 'Present';
  }

  Widget _statusCell(
    int day,
    AttendanceDayControllers c,
    int netWorkingMinutes,
  ) {
    final effectiveStatus = _calculatedAttendanceStatus(day, c);
    final hasWorkingTime = _clockMinutes(c.workingIn.text) != null;
    final roster = _dailyRoster[day] ?? _weeklyRoster[((day - 1) ~/ 7) + 1];
    final actualIn = _clockMinutes(c.workingIn.text);
    final shiftIn = _clockMinutes(roster?['shift_start']?.toString() ?? '');
    final lateMinutes = actualIn != null && shiftIn != null
        ? (actualIn - shiftIn).clamp(0, 1440)
        : 0;
    final earlyOutMinutes = _calculateEarlyOutMinutes(day, c);

    Color background;
    Color foreground;
    switch (effectiveStatus) {
      case 'Late':
      case 'Late + Early Out':
      case 'Early Out':
        background = const Color(0xFFFFCDD2);
        foreground = const Color(0xFFC62828);
        break;
      case 'MC':
        background = const Color(0xFFFFCDD2);
        foreground = const Color(0xFFB71C1C);
        break;
      case 'PH':
        background = const Color(0xFFFF8A80);
        foreground = const Color(0xFF7F0000);
        break;
      case 'PH-OFF':
        background = const Color(0xFFFFCC80);
        foreground = const Color(0xFF8A3B00);
        break;
      case 'PH-SPL':
        background = const Color(0xFFCE93D8);
        foreground = const Color(0xFF4A1458);
        break;
      case 'PH-GANTI':
        background = const Color(0xFF80CBC4);
        foreground = const Color(0xFF004D40);
        break;
      case 'PL':
      case 'AL':
      case 'UL-UNPAID':
      case 'UNPAID':
        background = const Color(0xFFE1BEE7);
        foreground = const Color(0xFF6A1B9A);
        break;
      case 'EL':
        background = const Color(0xFFBBDEFB);
        foreground = const Color(0xFF1565C0);
        break;
      case 'OFF':
        background = const Color(0xFFFFE082);
        foreground = const Color(0xFF6D4C00);
        break;
      case '':
        background = const Color(0xFFECEFF1);
        foreground = const Color(0xFF455A64);
        break;
      default:
        background = const Color(0xFFE8F5E9);
        foreground = const Color(0xFF2E7D32);
    }

    final displayStatus = switch ((lateMinutes, earlyOutMinutes)) {
      (> 0, > 0) =>
        '$effectiveStatus (Late $lateMinutes min · Early $earlyOutMinutes min)',
      (> 0, _) when effectiveStatus.contains('Late') =>
        '$effectiveStatus ($lateMinutes min)',
      (_, > 0) => '$effectiveStatus ($earlyOutMinutes min)',
      _ => effectiveStatus,
    };
    final child = Container(
      width: double.infinity,
      height: double.infinity,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      color: background,
      child: Text(
        displayStatus,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 8.5, fontWeight: FontWeight.w800, color: foreground),
      ),
    );
    if (!_canEditDay(day)) return child;

    return PopupMenuButton<String>(
      tooltip: 'Status / OT for day $day',
      padding: EdgeInsets.zero,
      onSelected: (value) {
        setState(() {
          switch (value) {
            case 'OFF':
            case 'MC':
            case 'PL':
            case 'AL':
            case 'EL':
            case 'PH':
            case 'PH-OFF':
            case 'PH-SPL':
            case 'PH-GANTI':
            case 'UL-UNPAID':
            case 'UNPAID':
              c.status = value;
              c.isPublicHoliday = value == 'PH' ||
                  value == 'PH-OFF' ||
                  value == 'PH-SPL' ||
                  value == 'PH-GANTI';
              c.isUnpaid = (value == 'UNPAID' || value == 'UL-UNPAID');
              if (!hasWorkingTime) {
                c.otRequested = false;
                c.otAuthorized = false;
              }
              break;
            case 'CLEAR_STATUS':
              c.status = '';
              c.isPublicHoliday = false;
              c.isUnpaid = false;
              break;
            case 'REQUEST_OT':
              if (!_isAdminView()) {
                c.otRequested = true;
                c.otAuthorized = false;
              }
              break;
            case 'CANCEL_OT':
              c.otRequested = false;
              c.otAuthorized = false;
              break;
            case 'APPROVE_OT':
              if (_isAdminView() && c.otRequested) {
                c.otAuthorized = true;
              }
              break;
            case 'REJECT_OT':
              if (_isAdminView()) {
                c.otRequested = false;
                c.otAuthorized = false;
              }
              break;
          }
        });
      },
      itemBuilder: (context) {
        final items = <PopupMenuEntry<String>>[
          const PopupMenuItem(value: 'OFF', child: Text('OFF')),
          const PopupMenuItem(value: 'MC', child: Text('MC')),
          const PopupMenuItem(value: 'PL', child: Text('PL')),
          const PopupMenuItem(value: 'AL', child: Text('AL')),
          const PopupMenuItem(value: 'EL', child: Text('EL')),
          const PopupMenuItem(
            value: 'PH',
            child: Text('PH - PUBLIC HOLIDAY'),
          ),
          const PopupMenuItem(
            value: 'PH-OFF',
            child: Text('PH-OFF - PUBLIC HOLIDAY OFF'),
          ),
          const PopupMenuItem(
            value: 'PH-SPL',
            child: Text('PH-SPL - SPECIAL PUBLIC HOLIDAY'),
          ),
          const PopupMenuItem(
            value: 'PH-GANTI',
            child: Text('PH-GANTI - WORK FOR REPLACEMENT OFF'),
          ),
          const PopupMenuItem(value: 'UL-UNPAID', child: Text('UL-UNPAID')),
          const PopupMenuItem(
            value: 'UNPAID',
            child: Text('UNPAID'),
          ),
          const PopupMenuDivider(),
        ];

        if (_isOvertimeEligible) {
          if (_isAdminView()) {
            items.add(
              PopupMenuItem(
                value: 'APPROVE_OT',
                enabled: c.otRequested,
                child: Text(
                  c.otAuthorized
                      ? 'OT APPROVED'
                      : (c.otRequested
                          ? 'APPROVE OT'
                          : 'APPROVE OT (request required)'),
                ),
              ),
            );
            items.add(
              PopupMenuItem(
                value: 'REJECT_OT',
                enabled: c.otRequested || c.otAuthorized,
                child: const Text('REJECT OT'),
              ),
            );
          } else {
            items.add(
              PopupMenuItem(
                value: 'REQUEST_OT',
                enabled: !c.otRequested,
                child: const Text('REQUEST OT'),
              ),
            );
            items.add(
              PopupMenuItem(
                value: 'CANCEL_OT',
                enabled: c.otRequested,
                child: const Text('CANCEL OT REQUEST'),
              ),
            );
          }
        }

        items.add(const PopupMenuDivider());
        items.add(
          const PopupMenuItem(
            value: 'CLEAR_STATUS',
            child: Text('CLEAR STATUS'),
          ),
        );
        return items;
      },
      child: child,
    );
  }

  // ==========================================================================
  // BREAK ATTENDANCE
  // ==========================================================================

  Widget _breakAttendanceCard() {
    const red = Color(0xFFD32F2F);

    return _attendanceTableCard(
      title: 'BREAK ATTENDANCE',
      color: red,
      child: _responsiveAttendanceTable(
        child: Column(
          children: [
            _breakHeader(red),
            Expanded(
              child: Scrollbar(
                thumbVisibility: true,
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: daysInMonth,
                  itemBuilder: (
                    context,
                    index,
                  ) {
                    final day = index + 1;
                    final c = controllers[index];

                    return _breakRow(
                      day,
                      c,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _responsiveAttendanceTable({
    required Widget child,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SizedBox(
          width: constraints.maxWidth,
          height: constraints.maxHeight,
          child: child,
        );
      },
    );
  }

  Widget _breakHeader(Color color) {
    return Column(
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              _headerCell(
                'DATE',
                45,
                color,
              ),
              Expanded(
                child: _groupHeader(
                  'MORNING',
                  color,
                ),
              ),
              Expanded(
                child: _groupHeader(
                  'AFTERNOON',
                  color,
                ),
              ),
              Expanded(
                child: _groupHeader(
                  'EVENING BREAK',
                  color,
                ),
              ),
              _headerCell(
                'TOTAL',
                80,
                color,
              ),
            ],
          ),
        ),
        SizedBox(
          height: 34,
          child: Row(
            children: [
              _headerCell(
                '',
                45,
                color,
              ),
              Expanded(
                child: _subHeader(
                  'IN',
                  color,
                ),
              ),
              Expanded(
                child: _subHeader(
                  'OUT',
                  color,
                ),
              ),
              Expanded(
                child: _subHeader(
                  'IN',
                  color,
                ),
              ),
              Expanded(
                child: _subHeader(
                  'OUT',
                  color,
                ),
              ),
              Expanded(
                child: _subHeader(
                  'IN',
                  color,
                ),
              ),
              Expanded(
                child: _subHeader(
                  'OUT',
                  color,
                ),
              ),
              _headerCell(
                '',
                80,
                color,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================================================
  // BREAK ROW
  // ==========================================================================

  Widget _breakRow(
    int day,
    AttendanceDayControllers c,
  ) {
    final morning = calculateMinutes(
      c.morningIn.text,
      c.morningOut.text,
    );

    final afternoon = calculateMinutes(
      c.afternoonIn.text,
      c.afternoonOut.text,
    );

    // IMPORTANT:
    // overtimeIn/out are used for EVENING BREAK.
    // They are NEVER added to overtime.
    final evening = calculateMinutes(
      c.overtimeIn.text,
      c.overtimeOut.text,
    );

    final breakTotal = AttendanceWorkingRules.breakMinutes(
      isForeignEmployee: _isForeignEmployee,
      workMinutes: calculateWorkMinutes(c),
      actualMinutes: morning + afternoon + evening,
      status: c.status,
    );

    return SizedBox(
      height: 42,
      child: Row(
        children: [
          _tableCell(
            day.toString(),
            45,
            bold: true,
          ),

          // ==============================================================
          // MORNING BREAK
          // ==============================================================

          Expanded(
            child: _smallTimeInput(
              c.morningIn,
              day: day,
              focusNode: c.morningInFocus,
              prevFocus: day > 1 ? controllers[day - 2].overtimeOutFocus : null,
              nextFocus: c.morningOutFocus,
            ),
          ),

          Expanded(
            child: _smallTimeInput(
              c.morningOut,
              day: day,
              focusNode: c.morningOutFocus,
              prevFocus: c.morningInFocus,
              nextFocus: c.afternoonInFocus,
            ),
          ),

          // ==============================================================
          // AFTERNOON BREAK
          // ==============================================================

          Expanded(
            child: _smallTimeInput(
              c.afternoonIn,
              day: day,
              focusNode: c.afternoonInFocus,
              prevFocus: c.morningOutFocus,
              nextFocus: c.afternoonOutFocus,
            ),
          ),

          Expanded(
            child: _smallTimeInput(
              c.afternoonOut,
              day: day,
              focusNode: c.afternoonOutFocus,
              prevFocus: c.afternoonInFocus,
              nextFocus: c.overtimeInFocus,
            ),
          ),

          // ==============================================================
          // EVENING BREAK
          //
          // IMPORTANT:
          // These use overtimeIn/overtimeOut because the database already
          // has those columns. They are DISPLAYED as Evening Break and
          // CALCULATED as break time.
          // ==============================================================

          Expanded(
            child: _smallTimeInput(
              c.overtimeIn,
              day: day,
              focusNode: c.overtimeInFocus,
              prevFocus: c.afternoonOutFocus,
              nextFocus: c.overtimeOutFocus,
            ),
          ),

          Expanded(
            child: _smallTimeInput(
              c.overtimeOut,
              day: day,
              focusNode: c.overtimeOutFocus,
              prevFocus: c.overtimeInFocus,
              nextFocus:
                  day < daysInMonth ? controllers[day].morningInFocus : null,
            ),
          ),

          // ==============================================================
          // TOTAL BREAK
          // ==============================================================

          Container(
            width: 80,
            height: double.infinity,
            decoration: const BoxDecoration(
              border: Border(
                right: BorderSide(
                  color: Color(0xFF315AD9),
                ),
                bottom: BorderSide(
                  color: Color(0xFF315AD9),
                ),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              formatMinutes(breakTotal),
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                color: Color(0xFF315AD9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // TABLE CARD
  // ==========================================================================

  Widget _attendanceTableCard({
    required String title,
    required Color color,
    required Widget child,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: color,
          width: 1.5,
        ),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            height: 44,
            width: double.infinity,
            color: color,
            alignment: Alignment.center,
            child: Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 14,
              ),
            ),
          ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                child,
                IgnorePointer(
                  child: Center(
                    child: Transform.rotate(
                      angle: -.28,
                      child: Opacity(
                        opacity: .075,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Image.asset(
                              'assets/albaik_logo.png',
                              width: 300,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Text(
                                'NEW COMPANY',
                                style: TextStyle(
                                  color: Color(0xFF243B8F),
                                  fontSize: 32,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: const Color(0xFF243B8F),
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _watermarkBranchName.toUpperCase(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFF243B8F),
                                  fontSize: 25,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // TABLE HELPERS
  // ==========================================================================

  Widget _headerCell(
    String text,
    double width,
    Color color,
  ) {
    return Container(
      width: width,
      height: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(
            color: color,
          ),
          bottom: BorderSide(
            color: color,
          ),
        ),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _groupHeader(
    String text,
    Color color,
  ) {
    return Container(
      height: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        border: Border(
          right: BorderSide(
            color: color,
          ),
          bottom: BorderSide(
            color: color,
          ),
        ),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _subHeader(
    String text,
    Color color,
  ) {
    return Container(
      height: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(
            color: color,
          ),
          bottom: BorderSide(
            color: color,
          ),
        ),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _tableCell(
    String text,
    double width, {
    bool bold = false,
    Color? color,
  }) {
    return Container(
      width: width,
      height: double.infinity,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        border: Border(
          right: BorderSide(
            color: Color(0xFF15965D),
          ),
          bottom: BorderSide(
            color: Color(0xFF15965D),
          ),
        ),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 10,
          fontWeight: bold ? FontWeight.w800 : FontWeight.normal,
          color: color,
        ),
      ),
    );
  }

  Widget _timeInput(
    TextEditingController controller,
    double width, {
    required int day,
    required FocusNode focusNode,
    FocusNode? nextFocus,
    FocusNode? prevFocus,
  }) {
    return Container(
      width: width,
      height: double.infinity,
      decoration: const BoxDecoration(
        border: Border(
          right: BorderSide(
            color: Color(0xFF15965D),
          ),
          bottom: BorderSide(
            color: Color(0xFF15965D),
          ),
        ),
      ),
      child: RawKeyboardListener(
        focusNode: FocusNode(),
        onKey: (event) {
          if (!_canEditDay(day)) return;

          // Arrow Down or Right: Move to next focus
          if (event.isKeyPressed(LogicalKeyboardKey.arrowDown) ||
              event.isKeyPressed(LogicalKeyboardKey.arrowRight)) {
            if (nextFocus != null) {
              nextFocus.requestFocus();
            }
          }
          // Arrow Up or Left: Move to previous focus
          else if (event.isKeyPressed(LogicalKeyboardKey.arrowUp) ||
              event.isKeyPressed(LogicalKeyboardKey.arrowLeft)) {
            if (prevFocus != null) {
              prevFocus.requestFocus();
            }
          }
        },
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          readOnly: !_canEditDay(day),
          enabled: _canEditDay(day),
          textInputAction:
              nextFocus == null ? TextInputAction.done : TextInputAction.next,
          onChanged: (value) {
            _formatTimeInput(controller, value, nextFocus);
            if (mounted) {
              setState(() {});
            }
          },
          onSubmitted: (_) => _moveToNextField(nextFocus),
          textAlign: TextAlign.center,
          keyboardType: TextInputType.datetime,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
          decoration: const InputDecoration(
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(
              horizontal: 2,
              vertical: 10,
            ),
            hintText: '--:--',
            hintStyle: TextStyle(
              fontSize: 10,
              color: Colors.black26,
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================================================
  // SMALL BREAK TIME INPUT
  //
  // FIXED:
  // This accepts ONLY the controller.
  // It rebuilds the dialog on every change so the break total and
  // monthly summary update immediately.
  // ==========================================================================

  Widget _smallTimeInput(
    TextEditingController controller, {
    required int day,
    required FocusNode focusNode,
    FocusNode? nextFocus,
    FocusNode? prevFocus,
  }) {
    return Container(
      height: double.infinity,
      decoration: const BoxDecoration(
        border: Border(
          right: BorderSide(
            color: Color(0xFF315AD9),
          ),
          bottom: BorderSide(
            color: Color(0xFF315AD9),
          ),
        ),
      ),
      child: RawKeyboardListener(
        focusNode: FocusNode(),
        onKey: (event) {
          if (!_canEditDay(day)) return;

          // Arrow Down or Right: Move to next focus
          if (event.isKeyPressed(LogicalKeyboardKey.arrowDown) ||
              event.isKeyPressed(LogicalKeyboardKey.arrowRight)) {
            if (nextFocus != null) {
              nextFocus.requestFocus();
            }
          }
          // Arrow Up or Left: Move to previous focus
          else if (event.isKeyPressed(LogicalKeyboardKey.arrowUp) ||
              event.isKeyPressed(LogicalKeyboardKey.arrowLeft)) {
            if (prevFocus != null) {
              prevFocus.requestFocus();
            }
          }
        },
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          readOnly: !_canEditDay(day),
          enabled: _canEditDay(day),
          textInputAction:
              nextFocus == null ? TextInputAction.done : TextInputAction.next,
          onChanged: (value) {
            _formatTimeInput(controller, value, nextFocus);
            if (mounted) {
              setState(() {});
            }
          },
          onSubmitted: (_) => _moveToNextField(nextFocus),
          textAlign: TextAlign.center,
          keyboardType: TextInputType.datetime,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
          decoration: const InputDecoration(
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(
              horizontal: 1,
              vertical: 11,
            ),
            hintText: '--:--',
            hintStyle: TextStyle(
              fontSize: 9,
              color: Colors.black26,
            ),
          ),
        ),
      ),
    );
  }

  void _formatTimeInput(
    TextEditingController controller,
    String value,
    FocusNode? nextFocus,
  ) {
    // Remove all non-digit characters
    final digits = value.replaceAll(RegExp(r'\D'), '');

    // Limit to 4 digits max (HHMM)
    final limited = digits.length > 4 ? digits.substring(0, 4) : digits;

    // Format as HH:MM
    String formatted;
    if (limited.isEmpty) {
      formatted = '';
    } else if (limited.length == 1) {
      formatted = limited;
    } else if (limited.length == 2) {
      // Auto-insert colon after 2 digits
      formatted = '$limited:';
    } else if (limited.length == 3) {
      // Format: HH:M
      formatted = '${limited.substring(0, 2)}:${limited.substring(2)}';
    } else {
      // Format: HH:MM
      formatted = '${limited.substring(0, 2)}:${limited.substring(2)}';
    }

    // Update the controller only if the formatted value is different
    if (controller.text != formatted) {
      controller.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }

    // Auto-move to next field when time is complete (HH:MM format)
    if (limited.length == 4 && nextFocus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) nextFocus.requestFocus();
      });
    }
  }

  void _moveToNextField(FocusNode? nextFocus) {
    if (nextFocus != null) {
      nextFocus.requestFocus();
    } else {
      FocusScope.of(context).unfocus();
    }
  }

  // ==========================================================================
  // ATTENDANCE SUMMARY
  // ==========================================================================

  Widget _attendanceSummary() {
    var workTotal = 0;
    var breakTotal = 0;
    var netTotal = 0;
    var overtimeTotal = 0;

    for (var i = 0; i < daysInMonth; i++) {
      final c = controllers[i];
      final work = calculateWorkMinutes(c);
      final breaks = _calculateBreakMinutes(c);
      final net = (work - breaks).clamp(0, 24 * 60).toInt();
      final ot = _calculateDailyOtMinutes(
        day: i + 1,
        c: c,
        netWorkingMinutes: net,
      );

      workTotal += work;
      breakTotal += breaks;
      netTotal += _displayNetMinutes(i + 1, c, net);
      overtimeTotal += ot;
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F7FB),
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            const SizedBox(width: 20),
            _summaryChip(
                'ASSIGNED',
                formatMinutes(AttendanceWorkingRules.monthlyTarget(
                  employeeId: _employeeId(),
                  month: widget.month,
                  offDays: controllers
                      .where((c) => c.status.trim().toUpperCase() == 'OFF')
                      .length,
                  isForeignEmployee: _isForeignEmployee,
                )),
                const Color(0xFF315AD9)),
            const SizedBox(width: 10),
            _summaryChip(
                'WORK', formatMinutes(workTotal), const Color(0xFF315AD9)),
            const SizedBox(width: 10),
            _summaryChip(
                'BREAK', formatMinutes(breakTotal), const Color(0xFFD32F2F)),
            const SizedBox(width: 10),
            _summaryChip(
                'NET WORK', formatMinutes(netTotal), const Color(0xFF315AD9)),
            const SizedBox(width: 10),
            _summaryChip(
              'OT',
              overtimeTotal <= 0 ? '' : _directOtHoursText(overtimeTotal),
              Colors.orange,
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryChip(
    String title,
    String value,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.zero,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$title: ',
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // TIME CALCULATIONS
  // ==========================================================================

  int calculateWorkMinutes(
    AttendanceDayControllers c,
  ) {
    return calculateMinutes(
      c.workingIn.text,
      c.workingOut.text,
    );
  }

  int calculateMinutes(
    String start,
    String end,
  ) {
    final startMinutes = parseTimeToMinutes(start);

    final endMinutes = parseTimeToMinutes(end);

    if (startMinutes == null || endMinutes == null) {
      return 0;
    }

    var difference = endMinutes - startMinutes;

    // Overnight shift.
    if (difference < 0) {
      difference += 24 * 60;
    }

    return difference;
  }

  int? parseTimeToMinutes(
    String value,
  ) {
    final text = value.trim();

    if (text.isEmpty) {
      return null;
    }

    final match = RegExp(
      r'^(\d{1,2})\s*[:.]\s*(\d{1,2})$',
    ).firstMatch(text);

    if (match == null) {
      return null;
    }

    final hour = int.tryParse(
      match.group(1)!,
    );

    final minute = int.tryParse(
      match.group(2)!,
    );

    if (hour == null || minute == null) {
      return null;
    }

    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return null;
    }

    return hour * 60 + minute;
  }

  String formatMinutes(
    int minutes,
  ) {
    if (minutes <= 0) {
      return '00:00';
    }

    final hours = minutes ~/ 60;
    final mins = minutes % 60;

    return '${hours.toString().padLeft(2, '0')}:'
        '${mins.toString().padLeft(2, '0')}';
  }
}

// ============================================================================
// ATTENDANCE DAY CONTROLLERS
// ============================================================================

class AttendanceDayControllers {
  final TextEditingController workingIn = TextEditingController();

  final TextEditingController workingOut = TextEditingController();
  final FocusNode workingInFocus = FocusNode();
  final FocusNode workingOutFocus = FocusNode();

  final TextEditingController morningIn = TextEditingController();

  final TextEditingController morningOut = TextEditingController();
  final FocusNode morningInFocus = FocusNode();
  final FocusNode morningOutFocus = FocusNode();

  final TextEditingController afternoonIn = TextEditingController();

  final TextEditingController afternoonOut = TextEditingController();
  final FocusNode afternoonInFocus = FocusNode();
  final FocusNode afternoonOutFocus = FocusNode();

  // ==========================================================================
  // IMPORTANT:
  // These names remain "overtime" ONLY because your existing database uses
  // overtime_in / overtime_out.
  //
  // In the Branch Portal they are now treated as:
  //
  //     EVENING BREAK IN
  //     EVENING BREAK OUT
  //
  // They are NOT calculated as overtime.
  // ==========================================================================

  final TextEditingController overtimeIn = TextEditingController();

  final TextEditingController overtimeOut = TextEditingController();
  final FocusNode overtimeInFocus = FocusNode();
  final FocusNode overtimeOutFocus = FocusNode();

  String status = '';
  bool otRequested = false;
  bool otAuthorized = false;
  bool isUnpaid = false;
  bool isPublicHoliday = false;

  int savedNetWorkingMinutes = 0;
  int savedOvertimeMinutes = 0;
  int approvedOtMinutes = 0;
  bool hasManualOtOverride = false;
  final TextEditingController approvedOtHours = TextEditingController();

  bool get hasData {
    return workingIn.text.trim().isNotEmpty ||
        workingOut.text.trim().isNotEmpty ||
        morningIn.text.trim().isNotEmpty ||
        morningOut.text.trim().isNotEmpty ||
        afternoonIn.text.trim().isNotEmpty ||
        afternoonOut.text.trim().isNotEmpty ||
        overtimeIn.text.trim().isNotEmpty ||
        overtimeOut.text.trim().isNotEmpty ||
        approvedOtHours.text.trim().isNotEmpty ||
        status.trim().isNotEmpty ||
        otRequested ||
        otAuthorized ||
        isUnpaid ||
        isPublicHoliday;
  }

  void dispose() {
    workingIn.dispose();
    workingOut.dispose();
    workingInFocus.dispose();
    workingOutFocus.dispose();

    morningIn.dispose();
    morningOut.dispose();
    morningInFocus.dispose();
    morningOutFocus.dispose();

    afternoonIn.dispose();
    afternoonOut.dispose();
    afternoonInFocus.dispose();
    afternoonOutFocus.dispose();

    overtimeIn.dispose();
    overtimeOut.dispose();
    approvedOtHours.dispose();
    overtimeInFocus.dispose();
    overtimeOutFocus.dispose();
  }
}
