import 'saved_payroll_amounts.dart';
import 'bonus_report.dart';
import 'attendance_allowance_report.dart';
// ignore_for_file: camel_case_types

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:postgrest/postgrest.dart';
import 'neon_api.dart';
import 'attendance_allowance_service.dart';

import '../models/payroll.dart';
import '../screens/supabase_service.dart';

// ============================================================================
// APP USER
// ============================================================================

class AdminOperationalAccess {
  const AdminOperationalAccess({required this.permissions, this.branches});

  final List<String> permissions;
  final List<String>? branches;

  static AdminOperationalAccess? from(dynamic value) {
    if (value is! Map || value['permissions'] is! List) return null;
    return AdminOperationalAccess(
      permissions: (value['permissions'] as List).whereType<String>().toList(),
      branches: (value['branch_ids'] as List?)?.whereType<String>().toList(),
    );
  }

  Map<String, dynamic> toJson() => {'permissions': permissions, 'branch_ids': branches};
}

class app_user {
  final String username;
  final String role;
  final String? branchId;
  final String? employeeId;
  final String? displayName;
  final String? staffScope;
  final bool isReviewer;
  final AdminOperationalAccess? adminAccess;

  const app_user({
    required this.username,
    required this.role,
    this.branchId,
    this.employeeId,
    this.displayName,
    this.staffScope,
    this.isReviewer = false,
    this.adminAccess,
  });

  String get _normalizedRole => role.trim().toLowerCase();

  String get _normalizedUsername => username.trim().toLowerCase();

  String? get _normalizedStaffScope {
    final normalized = staffScope?.trim().toLowerCase();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  bool get isAdmin => _normalizedRole == 'admin';

  bool get isSuperAdmin => _normalizedRole == 'superadmin';

  String get portalPath {
    if (isSuperAdmin) return '/superadmin';
    if (isAdmin) return '/admin';
    if (isBranch) return '/branch';
    if (isEmployee) return '/employee';
    return '/';
  }

  bool get isBranch => _normalizedRole == 'branch';

  bool get isEmployee => _normalizedRole == 'employee';

  bool get isLocalAdmin => isAdmin && _normalizedStaffScope == 'local';

  bool get isForeignAdmin => isAdmin && _normalizedStaffScope == 'foreign';

  bool get isRequestAdmin => isAdmin && _normalizedStaffScope == 'requests';

  /// The username fallback keeps an already-persisted `account` session
  /// restricted after upgrading from a build that did not save staffScope.
  bool get isAttendanceAdmin =>
      isAdmin &&
      (_normalizedStaffScope == 'attendance' ||
          _normalizedUsername == 'account' ||
          _normalizedUsername == 'account@attendance.local');

  Map<String, dynamic> toJson() {
    return {
      'username': username,
      'role': role,
      'branch_id': branchId,
      'employee_id': employeeId,
      'display_name': displayName,
      'staff_scope': staffScope,
      'is_reviewer': isReviewer,
      'admin_scope': adminAccess?.toJson(),
    };
  }

  factory app_user.fromJson(
    Map<String, dynamic> json,
  ) {
    return app_user(
      username: json['username']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      branchId: json['branch_id']?.toString() ?? json['branchId']?.toString(),
      employeeId:
          json['employee_id']?.toString() ?? json['employeeId']?.toString(),
      displayName:
          json['display_name']?.toString() ?? json['displayName']?.toString(),
      staffScope:
          json['staff_scope']?.toString() ?? json['staffScope']?.toString(),
      isReviewer: json['is_reviewer'] == true || json['isReviewer'] == true,
      adminAccess: AdminOperationalAccess.from(json['admin_scope'] ?? json['adminScope']),
    );
  }
}

// ============================================================================
// APP USER COMPATIBILITY MODEL
// ============================================================================

class FirstLoginOtpState {
  final String employeeId;
  final String email;
  final String? username;
  final String? otpId;
  final String? verificationId;

  const FirstLoginOtpState({
    required this.employeeId,
    required this.email,
    this.username,
    this.otpId,
    this.verificationId,
  });

  FirstLoginOtpState copyWith({
    String? employeeId,
    String? email,
    String? username,
    String? otpId,
    String? verificationId,
  }) {
    return FirstLoginOtpState(
      employeeId: employeeId ?? this.employeeId,
      email: email ?? this.email,
      username: username ?? this.username,
      otpId: otpId ?? this.otpId,
      verificationId: verificationId ?? this.verificationId,
    );
  }
}

class EmployeeGardenProgress {
  const EmployeeGardenProgress({
    this.totalCare = 0,
    this.availableCare = 0,
    this.gardenLevel = 1,
    this.weeklyVisits = 0,
    this.visitsUntilNextUnlock = 4,
    this.featureAwarded = false,
    this.neglectedCount = 0,
    this.plantDates = const [],
  });

  final int totalCare;
  final int availableCare;
  final int gardenLevel;
  final int weeklyVisits;
  final int visitsUntilNextUnlock;
  final bool featureAwarded;
  final int neglectedCount;
  final List<DateTime> plantDates;

  factory EmployeeGardenProgress.fromJson(Map<String, dynamic> json) =>
      EmployeeGardenProgress(
        totalCare: int.tryParse('${json['total_care'] ?? 0}') ?? 0,
        availableCare: int.tryParse('${json['available_care'] ?? 0}') ?? 0,
        gardenLevel: int.tryParse('${json['garden_level'] ?? 1}') ?? 1,
        weeklyVisits: int.tryParse('${json['weekly_visits'] ?? 0}') ?? 0,
        visitsUntilNextUnlock:
            int.tryParse('${json['visits_until_next_unlock'] ?? 4}') ?? 4,
        featureAwarded: json['feature_awarded'] == true,
        neglectedCount: int.tryParse('${json['neglected_count'] ?? 0}') ?? 0,
        plantDates: (json['plant_dates'] is List
                ? json['plant_dates'] as List
                : const [])
            .map((value) => DateTime.tryParse(value.toString()))
            .whereType<DateTime>()
            .toList(),
      );
}

// ============================================================================
// APP SERVICE
// ============================================================================

class AppService extends ChangeNotifier {
  AppService._();

  static final AppService instance = AppService._();

  static const String _currentUserStorageKey = 'albaik_current_user';

  PostgrestClient get _database => SupabaseService.database;

  final Map<String, Map<String, dynamic>> _lateReportCache = {};
  final Map<String, DateTime> _lateReportCacheTime = {};
  final Map<String, Future<Map<String, dynamic>>> _lateReportInFlight = {};

  FirstLoginOtpState? _firstLoginOtpState;

  FirstLoginOtpState? get firstLoginOtpState => _firstLoginOtpState;

  bool get requiresFirstLoginOtp => _firstLoginOtpState != null;

  Uri _authUri(String path) {
    final normalizedPath = path.replaceFirst(RegExp(r'^/+'), '');
    return Uri.parse('${NeonApi.baseUrl}/$normalizedPath');
  }

  Future<Map<String, dynamic>> verifyDailyReportPinOnNeon(String pin) {
    return _postAuth(
      '/api/daily-reports/pin/verify',
      {'pin': pin.trim()},
      authenticated: true,
    );
  }

  Future<void> changeDailyReportPinOnNeon({
    required String currentPin,
    required String newPin,
  }) async {
    final result = await _postAuth(
      '/api/daily-reports/pin/change',
      {'current_pin': currentPin.trim(), 'new_pin': newPin.trim()},
      authenticated: true,
    );
    if (result['ok'] != true) {
      throw StateError(result['message']?.toString() ?? 'PIN update failed.');
    }
  }

  Future<Map<String, dynamic>> configureBranchPassword({
    required String username,
    required String newPassword,
  }) {
    return _postAuth(
      '/api/admin/branch-password',
      {'username': username.trim(), 'newPassword': newPassword},
      authenticated: true,
    );
  }

  Future<Map<String, dynamic>> _postAuth(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = false,
  }) async {
    final token = _accessToken;
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (authenticated && token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final response = await http
        .post(
          _authUri(path),
          headers: headers,
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));

    Map<String, dynamic> data = {};
    if (response.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } catch (_) {
        data = {'message': response.body};
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      data['ok'] = false;
    }
    return data;
  }

  Future<Map<String, dynamic>> _getAuth(String path) async {
    final token = _accessToken;
    final response = await http.get(
      _authUri(path),
      headers: {
        'Accept': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    ).timeout(const Duration(seconds: 45));
    Map<String, dynamic> data = {};
    if (response.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      } catch (_) {
        data = {'message': response.body};
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      data['ok'] = false;
    }
    return data;
  }

  /// Loads the original admin dashboard's existing data model from Neon.
  /// Authentication and permissions are checked by the Node API.
  Future<Map<String, dynamic>> loadNeonAdminDashboard(DateTime month) async {
    final data = await _getAuth(
      '/api/admin/dashboard/overview?year=${month.year}&month=${month.month}',
    );
    if (data['ok'] != true ||
        data['source'] != 'neon' ||
        data['employees'] is! List ||
        data['payroll'] is! List ||
        data['branches'] is! List) {
      throw StateError(
        data['message']?.toString() ??
            'Cannot load dashboard from Neon. Check your DEV backend.',
      );
    }
    return data;
  }

  /// All datasets required by the admin Payroll screen, from the Node/Neon API.
  Future<Map<String, dynamic>> loadNeonPayrollPage(DateTime month) async {
    final data = await _getAuth(
      '/api/admin/payroll-page?year=${month.year}&month=${month.month}',
    );
    if (data['ok'] != true ||
        data['branches'] is! List ||
        data['employees'] is! List ||
        data['payroll'] is! List ||
        data['salary_defaults'] is! List ||
        data['attendance'] is! List) {
      throw StateError(data['message']?.toString() ??
          'Unable to load payroll page from Neon.');
    }
    return data;
  }

  /// Safe branch selector data from Neon.
  Future<List<Map<String, dynamic>>> loadNeonBranches() async {
    final data = await _getAuth('/api/branches');
    if (data['ok'] != true || data['branches'] is! List) {
      throw StateError(
        data['message']?.toString() ?? 'Cannot load branches from Neon.',
      );
    }
    final rows = (data['branches'] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    branches
      ..clear()
      ..addAll(rows.map((row) => Branch(
            id: '${row['id'] ?? row['branch_id'] ?? ''}',
            name: '${row['name'] ?? row['branch_name'] ?? ''}',
            location: '${row['location'] ?? ''}',
            username: '${row['username'] ?? row['id'] ?? ''}',
            address: '${row['address'] ?? ''}',
            phone: '${row['phone'] ?? ''}',
          )));
    return rows;
  }

  /// Authenticated attendance rows from Neon, scoped by the Node API.
  Future<List<Map<String, dynamic>>> loadNeonAttendance({
    String? employeeId,
    String? branchId,
    String? date,
    int? year,
    int? month,
  }) async {
    final parameters = <String, String>{
      if (employeeId != null && employeeId.trim().isNotEmpty)
        'employee_id': employeeId.trim(),
      if (branchId != null && branchId.trim().isNotEmpty)
        'branch_id': branchId.trim(),
      if (date != null && date.trim().isNotEmpty) 'date': date.trim(),
      if (year != null) 'year': '$year',
      if (month != null) 'month': '$month',
    };
    final path = Uri(
        path: employeeId != null && employeeId.trim().isNotEmpty
            ? '/api/attendance/employee-month'
            : '/api/attendance',
        queryParameters: parameters);
    final data = await _getAuth(path.toString());
    if (data['ok'] != true || data['attendance'] is! List) {
      throw StateError(
        data['message']?.toString() ?? 'Cannot load attendance from Neon.',
      );
    }
    return (data['attendance'] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<void> saveNeonDailyRosters(List<Map<String, dynamic>> rosters) async {
    final data = await _postAuth(
        '/api/attendance-sheet/rosters', {'rosters': rosters},
        authenticated: true);
    if (data['ok'] != true)
      throw StateError(
          data['message']?.toString() ?? 'Unable to save daily roster.');
  }

  Future<void> saveNeonAttendanceRow(Map<String, dynamic> attendance) async {
    final data = await _postAuth(
        '/api/attendance-sheet/save', {'attendance': attendance},
        authenticated: true);
    if (data['ok'] != true)
      throw StateError(
          data['message']?.toString() ?? 'Unable to save attendance.');
  }

  /// Save all changed attendance days in one request. When the caller
  /// supplies a submission range, the API saves and locks the days atomically.
  Future<void> saveNeonAttendanceRows(
    List<Map<String, dynamic>> attendanceRows, {
    String? submitStart,
    String? submitEnd,
  }) async {
    final data = await _postAuth(
      '/api/attendance-sheet/save-batch',
      {
        'attendance_rows': attendanceRows,
        if (submitStart != null) 'submit_start': submitStart,
        if (submitEnd != null) 'submit_end': submitEnd,
      },
      authenticated: true,
    );
    if (data['ok'] != true) {
      throw StateError(
        data['message']?.toString() ?? 'Unable to save attendance.',
      );
    }
  }

  Future<void> submitNeonAttendance({
    required String employeeId,
    required String start,
    required String end,
  }) async {
    final data = await _postAuth(
        '/api/attendance-sheet/submit',
        {
          'employee_id': employeeId,
          'start': start,
          'end': end,
        },
        authenticated: true);
    if (data['ok'] != true)
      throw StateError(
          data['message']?.toString() ?? 'Unable to submit attendance.');
  }

  Future<Map<String, dynamic>> loadLateReport(DateTime month,
      {bool forceRefresh = false, bool includeApprovedArrivals = false}) async {
    final key =
        '${month.year}-${month.month.toString().padLeft(2, '0')}-${includeApprovedArrivals ? 'raw' : 'report'}';
    final cachedAt = _lateReportCacheTime[key];
    final cached = _lateReportCache[key];
    if (!forceRefresh &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < const Duration(seconds: 30)) {
      return cached;
    }
    final existing = _lateReportInFlight[key];
    if (!forceRefresh && existing != null) return existing;

    final request = _fetchLateReport(month, key, includeApprovedArrivals);
    _lateReportInFlight[key] = request;
    return request.whenComplete(() {
      if (identical(_lateReportInFlight[key], request)) {
        _lateReportInFlight.remove(key);
      }
    });
  }

  Future<Map<String, dynamic>> _fetchLateReport(
      DateTime month, String cacheKey, bool includeApprovedArrivals) async {
    final data = await _getAuth(
        Uri(path: '/api/attendance/late-report', queryParameters: {
      'year': '${month.year}',
      'month': '${month.month}',
      if (includeApprovedArrivals) 'include_approved_arrivals': 'true',
      '_fresh': '${DateTime.now().microsecondsSinceEpoch}'
    }).toString());
    if (data['ok'] != true) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to load late report.');
    }
    _lateReportCache[cacheKey] = data;
    _lateReportCacheTime[cacheKey] = DateTime.now();
    return data;
  }

  /// Resolve eligibility from the same monthly lists used by dashboard reports.
  /// Errors propagate so payroll never pays an unchecked attendance allowance.
  Future<Set<String>> attendanceAllowanceDisqualifiedEmployees(
      DateTime month, List<String> employeeIds) async {
    return AttendanceAllowanceService.disqualifiedEmployees(
      employeeIds: employeeIds,
      // Approval changes report visibility only; preserve the established allowance rule.
      loadLate: () => loadLateReport(month,
          forceRefresh: true, includeApprovedArrivals: true),
      loadStatus: (status, ids) => loadAttendanceStatusReport(
          month: month, status: status, employeeIds: ids),
    );
  }

  Future<List<Map<String, dynamic>>> loadEmployeeWelfare() async {
    _requireSalaryReportAdmin();
    final session = NeonApi.sessionVersion;
    final data = await _getAuth('/api/reports/employee-welfare');
    if (session != NeonApi.sessionVersion) {
      throw StateError('Session changed. Reload the summary.');
    }
    if (data['ok'] != true) {
      throw StateError('Unable to load employee welfare.');
    }
    return (data['entries'] as List)
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
  }

  Future<Map<String, dynamic>> importEmployeeWelfare(
      Uint8List bytes, bool commit) async {
    _requireSalaryReportAdmin();
    final session = NeonApi.sessionVersion;
    final data = await NeonApi.jsonRequest(
        '/api/reports/employee-welfare/import',
        method: 'POST',
        body: {'file_base64': base64Encode(bytes), 'commit': commit});
    if (session != NeonApi.sessionVersion) {
      throw StateError('Session changed. Reload the summary.');
    }
    if (data['ok'] != true) {
      throw StateError(data['message']?.toString() ??
          'Unable to import welfare.');
    }
    return data;
  }

  Future<Map<String, dynamic>> loadSalaryReport(int startYear) async {
    final user = currentUser;
    if (user == null ||
        !user.isAdmin ||
        user.isReviewer ||
        user.isAttendanceAdmin ||
        user.isRequestAdmin) {
      throw StateError('Payroll administrator access required.');
    }
    final session = NeonApi.sessionVersion;
    final data = await _getAuth(Uri(
        path: '/api/reports/salary',
        queryParameters: {'start_year': '$startYear'}).toString());
    if (session != NeonApi.sessionVersion)
      throw StateError('Session changed. Reload the report.');
    if (data['ok'] != true || data['report'] is! Map) {
      throw StateError('Salary Report is unavailable.');
    }
    return Map<String, dynamic>.from(data['report'] as Map);
  }

  void _requireSalaryReportAdmin() {
    final user = currentUser;
    if (user == null ||
        !user.isAdmin ||
        user.isReviewer ||
        user.isAttendanceAdmin ||
        user.isRequestAdmin) {
      throw StateError('Payroll administrator access required.');
    }
  }

  Future<Map<String, dynamic>> loadSalaryReportAssignments(int year) async {
    _requireSalaryReportAdmin();
    final session = NeonApi.sessionVersion;
    final data = await _getAuth(Uri(
        path: '/api/reports/salary/branch-assignments',
        queryParameters: {'start_year': '$year'}).toString());
    if (session != NeonApi.sessionVersion)
      throw StateError('Session changed. Reload the report.');
    if (data['ok'] != true)
      throw StateError('Unable to load report branch assignments.');
    return data;
  }

  Future<void> saveSalaryReportAssignment(
      Map<String, dynamic> assignment, bool remove) async {
    _requireSalaryReportAdmin();
    final session = NeonApi.sessionVersion;
    final data = await NeonApi.jsonRequest(
        '/api/reports/salary/branch-assignments',
        method: remove ? 'DELETE' : 'POST',
        body: assignment);
    if (session != NeonApi.sessionVersion)
      throw StateError('Session changed. Reload the report.');
    if (data['ok'] != true)
      throw StateError(data['message']?.toString() ??
          'Unable to save report branch assignments.');
  }

  Future<Map<String, dynamic>> loadTemporarySalaryPayroll(int year) async {
    _requireSalaryReportAdmin();
    final session = NeonApi.sessionVersion;
    final data = await _getAuth(Uri(
        path: '/api/reports/salary/temporary-payroll',
        queryParameters: {'start_year': '$year'}).toString());
    if (session != NeonApi.sessionVersion)
      throw StateError('Session changed. Reload the report.');
    if (data['ok'] != true)
      throw StateError('Unable to load temporary reconciliation payroll.');
    return data;
  }

  Future<void> saveTemporarySalaryPayroll(
      Map<String, dynamic> entry, String method) async {
    _requireSalaryReportAdmin();
    if (!const ['POST', 'PUT', 'DELETE'].contains(method))
      throw ArgumentError('Invalid temporary payroll action.');
    final session = NeonApi.sessionVersion;
    final data = await NeonApi.jsonRequest(
        '/api/reports/salary/temporary-payroll',
        method: method,
        body: entry);
    if (session != NeonApi.sessionVersion)
      throw StateError('Session changed. Reload the report.');
    if (data['ok'] != true)
      throw StateError(data['message']?.toString() ??
          'Unable to save temporary reconciliation payroll.');
  }

  Future<Uint8List> exportSalaryReport(
      int startYear, String format, String? branchId) async {
    final user = currentUser;
    if (user == null ||
        !user.isAdmin ||
        user.isReviewer ||
        user.isAttendanceAdmin ||
        user.isRequestAdmin) {
      throw StateError('Payroll administrator access required.');
    }
    final session = NeonApi.sessionVersion;
    final data =
        await _getAuth(Uri(path: '/api/reports/salary', queryParameters: {
      'start_year': '$startYear',
      'format': format,
      if (branchId != null) 'branch_id': branchId,
    }).toString());
    if (session != NeonApi.sessionVersion)
      throw StateError('Session changed. Reload the report.');
    if (data['ok'] != true || data['file_base64'] is! String) {
      throw StateError('Unable to export Salary Report.');
    }
    return base64Decode(data['file_base64'] as String);
  }

  Future<BonusReport> loadBonusReport(DateTime month,
      {String? branchId}) async {
    final user = currentUser;
    if (user == null ||
        !user.isAdmin ||
        user.isReviewer ||
        user.isAttendanceAdmin ||
        user.isRequestAdmin) {
      throw StateError('Payroll administrator access required.');
    }
    final session = NeonApi.sessionVersion;
    final payroll = <Map<String, dynamic>>[];
    final start = '${month.year}-${month.month.toString().padLeft(2, '0')}-01';
    final next = DateTime(month.year, month.month + 1);
    final end = '${next.year}-${next.month.toString().padLeft(2, '0')}-01';
    for (var offset = 0;; offset += 1000) {
      final page = List<Map<String, dynamic>>.from(await _database
          .from('payroll')
          .select('employee_id,period,bonus,remarks')
          .gte('period', start)
          .lt('period', end)
          .order('employee_id')
          .range(offset, offset + 999));
      payroll.addAll(page);
      if (page.length < 1000) break;
    }
    final ids = payroll
        .map((row) => '${row['employee_id']}'.trim().toUpperCase())
        .toSet()
        .toList();
    final employees = <Map<String, dynamic>>[];
    for (var offset = 0; offset < ids.length; offset += 500) {
      final batch = ids.sublist(offset, (offset + 500).clamp(0, ids.length));
      employees.addAll(List<Map<String, dynamic>>.from(await _database
          .from('employees')
          .select(
              'employee_id,name,branch_id,payroll_branch_id,joining_date,resigned_at,is_active')
          .inFilter('employee_id', batch)));
    }
    final branches = await loadNeonBranches();
    if (session != NeonApi.sessionVersion) {
      throw StateError('Session changed. Reload the report.');
    }
    return BonusReport.build(
        month: month,
        payroll: payroll,
        employees: employees,
        branches: {
          for (final branch in branches)
            '${branch['id']}'.trim().toUpperCase(): '${branch['name']}'
        },
        branchId: branchId);
  }

  Future<AttendanceAllowanceReport> loadAttendanceAllowanceReport(
      DateTime month,
      {String? branchId}) async {
    final user = currentUser;
    if (user == null ||
        !user.isAdmin ||
        user.isReviewer ||
        user.isAttendanceAdmin ||
        user.isRequestAdmin) {
      throw StateError('Payroll administrator access required.');
    }
    final session = NeonApi.sessionVersion;
    final payroll = <Map<String, dynamic>>[];
    final start = '${month.year}-${month.month.toString().padLeft(2, '0')}-01';
    final next = DateTime(month.year, month.month + 1);
    final end = '${next.year}-${next.month.toString().padLeft(2, '0')}-01';
    for (var offset = 0;; offset += 1000) {
      final page = List<Map<String, dynamic>>.from(await _database
          .from('payroll')
          .select()
          .gte('period', start)
          .lt('period', end)
          .order('employee_id')
          .range(offset, offset + 999));
      payroll.addAll(page);
      if (page.length < 1000) break;
    }
    final ids = payroll
        .map((row) => '${row['employee_id']}'.trim().toUpperCase())
        .toSet()
        .toList();
    final employees = <Map<String, dynamic>>[];
    final defaults = <Map<String, dynamic>>[];
    for (var offset = 0; offset < ids.length; offset += 500) {
      final batch = ids.sublist(offset, (offset + 500).clamp(0, ids.length));
      final data = await Future.wait([
        _database
            .from('employees')
            .select(
                'employee_id,name,branch_id,payroll_branch_id,address,joining_date,resigned_at,is_active')
            .inFilter('employee_id', batch),
        _database
            .from('employee_salary_defaults')
            .select('employee_id,elaun_kedatangan')
            .inFilter('employee_id', batch),
      ]);
      employees.addAll(List<Map<String, dynamic>>.from(data[0]));
      defaults.addAll(List<Map<String, dynamic>>.from(data[1]));
    }
    final causes = await AttendanceAllowanceService.reasons(
      employeeIds: ids,
      loadLate: () => loadLateReport(month,
          forceRefresh: true, includeApprovedArrivals: true),
      loadStatus: (status, selected) => loadAttendanceStatusReport(
          month: month, status: status, employeeIds: selected),
    );
    final branches = await loadNeonBranches();
    if (session != NeonApi.sessionVersion) {
      throw StateError('Session changed. Reload the report.');
    }
    return AttendanceAllowanceReport.build(
      month: month,
      payroll: payroll,
      employees: employees,
      defaults: defaults,
      reasons: causes,
      branches: {
        for (final branch in branches)
          '${branch['id']}'.trim().toUpperCase(): '${branch['name']}'
      },
      branchId: branchId,
    );
  }

  Future<Uint8List> loadLateReportExport(
      {required DateTime month,
      required String format,
      String? branchId,
      bool attendanceSummary = false,
      List<String>? employeeIds}) async {
    final data = await _getAuth(
        Uri(path: '/api/attendance/late-report/export', queryParameters: {
      '_fresh': '${DateTime.now().microsecondsSinceEpoch}',
      'year': '${month.year}',
      'month': '${month.month}',
      'format': format,
      if (branchId != null) 'branch_id': branchId,
      if (attendanceSummary) 'view': 'attendance-summary',
      if (employeeIds != null) 'employees': jsonEncode(employeeIds),
    }).toString());
    if (data['ok'] != true || data['file_base64'] is! String) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to export report.');
    }
    return base64Decode(data['file_base64'] as String);
  }

  Future<Map<String, dynamic>> loadAttendanceStatusReport(
      {required DateTime month,
      required String status,
      String? branchId,
      required List<String> employeeIds,
      bool pdf = false}) async {
    final data = await _getAuth(Uri(
        path: status == 'OT'
            ? '/api/attendance/approved-ot-report'
            : '/api/attendance/status-report',
        queryParameters: {
          'year': '${month.year}',
          'month': '${month.month}',
          'status': status,
          if (branchId != null) 'branch_id': branchId,
          'employees': jsonEncode(employeeIds),
          if (pdf) 'format': 'pdf',
        }).toString());
    if (data['ok'] != true ||
        (pdf ? data['file_base64'] is! String : data['reports'] is! List)) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to load attendance report.');
    }
    return data;
  }

  Future<Uint8List> loadIncrementReportPdf({
    required DateTime month,
    required bool comparison,
    String? branchId,
  }) async {
    final data = await _getAuth(Uri(
      path: '/api/payroll/increment-report',
      queryParameters: {
        'year': '${month.year}',
        'month': '${month.month}',
        'mode': comparison ? 'comparison' : 'eligible',
        'format': 'pdf',
        if (branchId != null) 'branch_id': branchId,
      },
    ).toString());
    if (data['ok'] != true || data['file_base64'] is! String) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to load increment report.');
    }
    return base64Decode(data['file_base64'] as String);
  }

  Future<void> saveLateReportReview(Map<String, dynamic> review) async {
    final data = await _postAuth('/api/attendance/late-report/reviews', review,
        authenticated: true);
    if (data['ok'] != true) {
      throw StateError(data['message']?.toString() ?? 'Unable to save review.');
    }
    _lateReportCache.clear();
    _lateReportCacheTime.clear();
  }

  /// Salary and roster data for one employee, scoped by the Node JWT.
  Future<Map<String, dynamic>> loadAttendanceBatchPrint({
    required List<String> employeeIds,
    required String branchId,
    required DateTime month,
  }) async {
    final data = await _getAuth(
        Uri(path: '/api/attendance-sheet/print-batch', queryParameters: {
      'employees': jsonEncode(employeeIds),
      'branch_id': branchId,
      'year': '${month.year}',
      'month': '${month.month}',
    }).toString());
    if (data['ok'] != true)
      throw StateError(data['message']?.toString() ??
          'Unable to load attendance print data.');
    return data;
  }

  Future<Map<String, dynamic>> loadAttendancePrintContext({
    required String employeeId,
    required int year,
    required int month,
  }) async {
    final uri =
        Uri(path: '/api/attendance-sheet/print-context', queryParameters: {
      'employee_id': employeeId,
      'year': '$year',
      'month': '$month',
    });
    final data = await _getAuth(uri.toString());
    if (data['ok'] != true) {
      throw StateError(data['message']?.toString() ??
          'Unable to load attendance print values.');
    }
    return data;
  }

  Future<Map<String, dynamic>> loadAttendanceSheetDependencies({
    required String employeeId,
    required int year,
    required int month,
  }) async {
    final uri =
        Uri(path: '/api/attendance-sheet/dependencies', queryParameters: {
      'employee_id': employeeId,
      'year': '$year',
      'month': '$month',
    });
    final data = await _getAuth(uri.toString());
    if (data['ok'] != true) {
      throw StateError(data['message']?.toString() ??
          'Unable to load attendance sheet dependencies.');
    }
    return data;
  }

  // ==========================================================================
  // CURRENT USER
  // ==========================================================================

  app_user? _currentUser;
  String? _accessToken;
  String? _dataAccessToken;
  Set<String> _portalPermissions = const {};

  bool hasPortalPermission(String permission) => _portalPermissions.contains(permission);

  Set<String> _readPortalPermissions(dynamic values) =>
      values is List ? Set<String>.of(values.whereType<String>()) : const {};

  Future<void> refreshPortalPermissions() async {
    final token = _accessToken;
    if (token == null || (_currentUser?.isBranch != true && _currentUser?.isEmployee != true)) return;
    final validation = await _getAuth('/api/auth/me');
    if (token != _accessToken) return;
    final user = validation['user'];
    _portalPermissions = _readPortalPermissions(user is Map ? user['permissions'] : null);
    notifyListeners();
  }
  String? _branchLoginActivityId;
  EmployeeGardenProgress _employeeGardenProgress =
      const EmployeeGardenProgress();

  app_user? get currentUser => _currentUser;

  bool get isLoggedIn => _currentUser != null;

  bool get isAdmin => _currentUser?.isAdmin == true || _currentUser?.isSuperAdmin == true;

  bool get isBranch => _currentUser?.isBranch ?? false;

  bool get isEmployee => _currentUser?.isEmployee ?? false;

  bool get isReviewer => _currentUser?.isReviewer ?? false;

  String? get currentBranchId => _currentUser?.branchId;

  String? get currentEmployeeId => _currentUser?.employeeId;

  EmployeeGardenProgress get employeeGardenProgress => _employeeGardenProgress;

  Future<void> refreshEmployeeGarden() async {
    if (_currentUser?.isEmployee != true) return;
    try {
      final response = await _database.rpc('get_employee_garden');
      if (response is Map) {
        _employeeGardenProgress = EmployeeGardenProgress.fromJson(
          Map<String, dynamic>.from(response),
        );
        notifyListeners();
      }
    } catch (error) {
      debugPrint('Employee garden load error: $error');
    }
  }

  Future<bool> tendEmployeeGarden() async {
    if (_currentUser?.isEmployee != true ||
        _employeeGardenProgress.availableCare < 1) {
      return false;
    }
    try {
      final response = await _database.rpc('tend_employee_garden');
      if (response is Map) {
        final data = Map<String, dynamic>.from(response);
        data.putIfAbsent(
            'neglected_count', () => _employeeGardenProgress.neglectedCount);
        data.putIfAbsent(
          'plant_dates',
          () => _employeeGardenProgress.plantDates
              .map((date) => date.toIso8601String())
              .toList(),
        );
        final tended = data['tended'] == true;
        _employeeGardenProgress = EmployeeGardenProgress.fromJson(data);
        notifyListeners();
        return tended;
      }
    } catch (error) {
      debugPrint('Employee garden care error: $error');
    }
    return false;
  }

  Future<void> _recordEmployeeGardenVisit() async {
    if (_currentUser?.isEmployee != true) return;
    try {
      final response = await _database.rpc('record_employee_garden_visit');
      if (response is Map) {
        _employeeGardenProgress = EmployeeGardenProgress.fromJson(
          Map<String, dynamic>.from(response),
        );
        notifyListeners();
      }
    } catch (error) {
      // Engagement features must never block payroll portal access.
      debugPrint('Employee garden visit error: $error');
    }
  }

  Employee? get employee => currentEmployee;

  // ==========================================================================
  // PASSWORD
  // ==========================================================================

  Future<Map<String, dynamic>> verifyForgotPasswordIdentity({
    required String username,
    required String identityNumber,
  }) async {
    try {
      return await _postAuth('/api/auth/forgot-password/verify', {
        'username': username.trim(),
        'identityNumber': identityNumber.trim(),
      });
    } catch (_) {
      return {
        'ok': false,
        'message': 'Unable to verify your identity. Please try again.'
      };
    }
  }

  Future<Map<String, dynamic>> resetForgottenPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    try {
      return await _postAuth('/api/auth/forgot-password/reset', {
        'resetToken': resetToken,
        'newPassword': newPassword,
      });
    } catch (_) {
      return {
        'ok': false,
        'message': 'Unable to reset your password. Please try again.'
      };
    }
  }

  Future<bool> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final current = currentPassword.trim();

    final newPass = newPassword.trim();

    if (current.isEmpty || newPass.isEmpty) {
      return false;
    }

    if (newPass.length < 8) {
      return false;
    }

    if (current == newPass) {
      return false;
    }

    try {
      final user = _currentUser;

      if (user == null) {
        return false;
      }

      final response = await _postAuth(
        '/api/auth/change-password',
        {'currentPassword': current, 'newPassword': newPass},
        authenticated: true,
      );
      return response['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  // ==========================================================================
  // BRANCHES
  // ==========================================================================

  final List<Branch> branches = [];

  // ==========================================================================
  // USERS
  // ==========================================================================

  final List<app_user> users = [];

  // ==========================================================================
  // EMPLOYEES
  // ==========================================================================

  final List<Employee> employees = [];

  bool _employeesLoaded = false;

  List<Employee> get employeesDemo {
    return List<Employee>.from(
      employees,
    );
  }

  // ==========================================================================
  // PAYROLL
  // ==========================================================================

  final List<PayrollRecord> payroll = [];

  // ==========================================================================
  // ATTENDANCE
  // ==========================================================================

  final List<AttendanceRecord> attendance = [];

  // ==========================================================================
  // RESTORE
  // ==========================================================================

  Future<void> restore() async {
    if (_currentUser != null && _accessToken?.isNotEmpty == true) return;
    final preferences = await SharedPreferences.getInstance();
    final stored = preferences.getString(_currentUserStorageKey);
    if (stored == null || stored.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(stored);
      if (decoded is! Map) throw const FormatException('Invalid session');
      final session = Map<String, dynamic>.from(decoded);
      final token = session['access_token']?.toString() ?? '';
      final savedUser = session['user'];
      if (token.isEmpty || savedUser is! Map) {
        throw const FormatException('Incomplete session');
      }
      _accessToken = token;
      _dataAccessToken = session['data_access_token']?.toString();
      _currentUser = app_user.fromJson(Map<String, dynamic>.from(savedUser));
      _applyDatabaseSession();

      final validation = await _getAuth('/api/auth/me');
      if (validation['ok'] != true || validation['user'] is! Map) {
        await _clearStoredUser();
        _currentUser = null;
        _accessToken = null;
        SupabaseService.setDatabaseAuth(null);
        _dataAccessToken = null;

        notifyListeners();
        return;
      }
      _dataAccessToken =
          validation['dataAccessToken']?.toString() ?? _dataAccessToken;
      _applyDatabaseSession();
      final verified = Map<String, dynamic>.from(validation['user']);
      _portalPermissions = _readPortalPermissions(verified['permissions']);
      _currentUser = app_user(
        username: verified['username']?.toString() ?? _currentUser!.username,
        role: verified['role']?.toString() ?? _currentUser!.role,
        branchId: verified['branchId']?.toString() ?? _currentUser!.branchId,
        employeeId:
            verified['employeeId']?.toString() ?? _currentUser!.employeeId,
        displayName:
            verified['displayName']?.toString() ?? _currentUser!.displayName,
        staffScope: verified['staffScope']?.toString() ??
            verified['staff_scope']?.toString() ??
            _currentUser!.staffScope,
        isReviewer: verified['isReviewer'] == true,
        adminAccess: AdminOperationalAccess.from(verified['adminScope']),
      );
      await _persistCurrentUser();
      _applyDatabaseSession();
      await _loadDataForCurrentUser();
    } catch (_) {
      await _clearStoredUser();
      _currentUser = null;
      _accessToken = null;
      SupabaseService.setDatabaseAuth(null);
      _dataAccessToken = null;
    }
    notifyListeners();
  }

  void _applyDatabaseSession() {
    try {
      SupabaseService.setDatabaseSession(
        accessToken: _accessToken,
        dataAccessToken: _dataAccessToken,
      );
    } on StateError {
      _currentUser = null;
      _accessToken = null;
      _dataAccessToken = null;
      SupabaseService.setDatabaseAuth(null);
      rethrow;
    }
  }

  Future<void> _persistCurrentUser() async {
    final user = _currentUser;
    final token = _accessToken;
    if (user == null || token == null || token.isEmpty) {
      await _clearStoredUser();
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _currentUserStorageKey,
      jsonEncode({
        'access_token': token,
        'data_access_token': _dataAccessToken,
        'user': user.toJson(),
      }),
    );
  }

  Future<void> _clearStoredUser() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_currentUserStorageKey);
  }

  // ==========================================================================
  // LOAD USERS
  // ==========================================================================

  Future<void> loadUsersFromSupabase() async {
    try {
      final result =
          await NeonApi.jsonRequest('/api/admin/users', method: 'GET');
      final response = result['users'] as List;

      users.clear();

      for (final row in response) {
        final data = Map<String, dynamic>.from(
          row,
        );

        final user = app_user.fromJson(data);

        if (user.username.trim().isNotEmpty) {
          users.add(user);
        }
      }

      notifyListeners();
    } catch (_) {
      rethrow;
    }
  }

  // ==========================================================================
  // LOAD EMPLOYEES
  // ==========================================================================

  /// Employee directory for the admin screen, sourced from the authenticated
  /// Render API backed by Neon. Never fall back to Supabase on API errors.
  Future<List<Map<String, dynamic>>> fetchEmployeeRowsFromNeon() async {
    final data = await _getAuth('/api/employees');
    if (data['ok'] != true || data['employees'] is! List) {
      throw StateError(
        data['message']?.toString() ??
            'Unable to load employees from the payroll server.',
      );
    }
    return (data['employees'] as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<Map<String, dynamic>> loadEmployeeEditData(String employeeId) async {
    final data = await _getAuth(
        '/api/admin/employees/${Uri.encodeComponent(employeeId.trim())}/edit-data');
    if (data['ok'] != true ||
        data['employee'] is! Map ||
        data['salary_defaults'] is! Map) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to load employee edit data.');
    }
    return data;
  }

  /// Read EA forms through the authenticated Neon API, never Supabase PostgREST.
  Future<List<Map<String, dynamic>>> fetchEaFormsFromNeon(int year) async {
    final data = await _getAuth('/api/ea-forms?year=$year');
    if (data['ok'] != true || data['forms'] is! List) {
      throw StateError(
        data['message']?.toString() ?? 'Unable to load EA forms from Neon.',
      );
    }
    return (data['forms'] as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  /// Scoped leave requests retrieved through the authenticated Neon backend.
  Future<List<Map<String, dynamic>>> fetchLeaveRequestsFromNeon() async {
    final data = await _getAuth('/api/leave-requests');
    if (data['ok'] != true || data['requests'] is! List) {
      throw StateError(
        data['message']?.toString() ??
            'Unable to load leave requests from Neon.',
      );
    }
    return (data['requests'] as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  /// Scoped daily reports loaded from Neon via Render API.
  Future<List<Map<String, dynamic>>> fetchDailyReportsFromNeon({
    DateTime? reportDate,
  }) async {
    final date = reportDate == null
        ? ''
        : '?date=${reportDate.year.toString().padLeft(4, '0')}-'
            '${reportDate.month.toString().padLeft(2, '0')}-'
            '${reportDate.day.toString().padLeft(2, '0')}';
    final data = await _getAuth('/api/daily-reports$date');
    if (data['ok'] != true || data['reports'] is! List) {
      throw StateError(
        data['message']?.toString() ??
            'Unable to load daily reports from Neon.',
      );
    }
    return (data['reports'] as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<Map<String, dynamic>>> fetchOtRequestsFromNeon() async {
    final data = await _getAuth('/api/ot-requests');
    if (data['ok'] != true || data['requests'] is! List) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to load OT requests.');
    }
    return (data['requests'] as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<void> reviewLeaveRequestOnNeon({
    required String requestId,
    required bool approve,
    required String remarks,
    String? approverName,
  }) async {
    final data = await _postAuth(
        '/api/leave-requests/review',
        {
          'requestId': requestId,
          'approve': approve,
          'remarks': remarks,
          if (approverName != null) 'approverName': approverName,
        },
        authenticated: true);
    if (data['ok'] != true) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to review leave request.');
    }
  }

  Future<void> reviewBranchOtOnNeon({
    required String requestId,
    required bool approve,
    String? approvedByName,
  }) async {
    final data = await _postAuth(
        '/api/ot-requests/branch-review',
        {
          'requestId': requestId,
          'approve': approve,
          'approvedByName': approvedByName ?? '',
        },
        authenticated: true);
    if (data['ok'] != true) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to review OT request.');
    }
  }

  Future<void> submitDailyReportToNeon(Map<String, dynamic> report) async {
    final data =
        await _postAuth('/api/daily-reports', report, authenticated: true);
    if (data['ok'] != true) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to submit daily report.');
    }
  }

  Future<void> reviewDailyReportOnNeon({
    required String id,
    required String comment,
    required String reviewer,
  }) async {
    final data = await _postAuth(
        '/api/daily-reports/review',
        {
          'id': id,
          'comment': comment,
          'reviewer': reviewer,
        },
        authenticated: true);
    if (data['ok'] != true) {
      throw StateError(
          data['message']?.toString() ?? 'Unable to review daily report.');
    }
  }

  Future<void> loadEmployeesFromSupabase() async {
    try {
      final data = await _getAuth('/api/employees');
      if (data['ok'] != true || data['employees'] is! List) {
        throw Exception(data['message']?.toString() ??
            'Unable to load employees from Neon.');
      }

      employees.clear();
      for (final raw in data['employees'] as List) {
        if (raw is! Map) continue;
        try {
          final row = Map<String, dynamic>.from(raw);
          final employee = _employeeFromSupabase(row);
          if (employee.employeeId.trim().isNotEmpty) {
            employees.add(employee);
          }
        } catch (_) {
          // Skip malformed rows without logging employee identity details.
        }
      }

      employees
          .removeWhere((employee) => !_employeeAllowedByStaffScope(employee));
      _employeesLoaded = true;
      notifyListeners();
    } catch (error) {
      _employeesLoaded = false;
      debugPrint('ERROR loading employees from payroll API.');
      rethrow;
    }
  }

  // ==========================================================================
  // EMPLOYEE FROM SUPABASE
  // ==========================================================================

  Employee _employeeFromSupabase(
    Map<String, dynamic> data,
  ) {
    return Employee(
      employeeId: data['employee_id']?.toString() ??
          data['employeeId']?.toString() ??
          '',
      name: data['name']?.toString() ?? '',
      annualLeaveBalance:
          double.tryParse('${data['annual_leave_balance'] ?? ''}'),
      designation: data['designation']?.toString() ?? '',
      department: data['department']?.toString() ?? '',
      email: data['email']?.toString() ?? '',
      photoUrl:
          data['photo_url']?.toString() ?? data['photoUrl']?.toString() ?? '',
      newIcNo:
          data['new_ic_no']?.toString() ?? data['newIcNo']?.toString() ?? '',
      bankCode:
          data['bank_code']?.toString() ?? data['bankCode']?.toString() ?? '',
      bankAccount: data['bank_account']?.toString() ??
          data['bankAccount']?.toString() ??
          '',
      salaryTransferMethod: data['salary_transfer_method']?.toString() ??
          data['salaryTransferMethod']?.toString() ??
          '',
      epfNo: data['epf_no']?.toString() ?? data['epfNo']?.toString() ?? '',
      socsoNo:
          data['socso_no']?.toString() ?? data['socsoNo']?.toString() ?? '',
      phone: data['phone']?.toString() ?? '',
      address: data['address']?.toString() ?? '',
      joiningDate: _supabaseDate(
        data['joining_date'] ?? data['joiningDate'],
      ),
      resignedAt: _supabaseDate(data['resigned_at'] ?? data['resignedAt']),
      birthday: _supabaseDate(data['birthday'] ?? data['date_of_birth']),
      isActive: _supabaseBool(
        data['is_active'] ?? data['isActive'],
      ),
      employmentStatus: (data['employment_status'] ??
              (data['is_active'] == false ? 'resigned' : 'active'))
          .toString()
          .trim()
          .toLowerCase(),
      isManagementStaff: _supabaseBool(
        data['is_management_staff'] ?? data['isManagementStaff'],
      ),
      isTempStaff: _supabaseBool(
        data['is_temp_staff'] ?? data['isTempStaff'],
      ),
      isSupportStaff: _supabaseBool(
        data['is_support_staff'] ?? data['isSupportStaff'],
      ),
      isOtherStaff: _supabaseBool(
        data['is_other_staff'] ?? data['isOtherStaff'],
      ),
      branchId:
          data['branch_id']?.toString() ?? data['branchId']?.toString() ?? '',
    );
  }

  // ==========================================================================
  // LOAD PAYROLL
  // ==========================================================================

  Future<void> loadPayrollFromSupabase() async {
    try {
      final uri = _authUri('/api/payroll');
      final token = _accessToken;
      final response = await http.get(
        uri,
        headers: {
          'Accept': 'application/json',
          if (token != null && token.isNotEmpty)
            'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 45));

      Map<String, dynamic> data = {};
      if (response.body.trim().isNotEmpty) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) data = Map<String, dynamic>.from(decoded);
      }
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          data['ok'] != true) {
        throw Exception(
            data['message']?.toString() ?? 'Unable to load payroll from Neon.');
      }
      final rows = data['payroll'] is List ? data['payroll'] as List : const [];
      payroll.clear();
      final allowedEmployeeIds = employees
          .map((employee) => employee.employeeId.trim().toUpperCase())
          .toSet();

      for (final raw in rows) {
        if (raw is! Map) continue;
        try {
          final row = Map<String, dynamic>.from(raw);
          final employeeId = (row['employee_id'] ?? row['employeeId'] ?? '')
              .toString()
              .trim()
              .toUpperCase();
          if (_currentUser?.isEmployee == true &&
              !(row['is_published'] == true || row['isPublished'] == true)) {
            continue;
          }
          if (_currentUser?.staffScope != null &&
              !allowedEmployeeIds.contains(employeeId)) {
            continue;
          }
          payroll.add(_payrollFromSupabase(row));
        } catch (_) {
          // Skip malformed records without logging payroll data.
        }
      }
      payroll.sort((a, b) {
        final byPeriod = b.period.compareTo(a.period);
        return byPeriod != 0 ? byPeriod : a.employeeId.compareTo(b.employeeId);
      });
      notifyListeners();
    } catch (_) {
      rethrow;
    }
  }

  /// Refresh payroll for the signed-in employee without downloading company history.
  /// Other dashboard records remain in memory, and only this employee is replaced.
  Future<void> loadCurrentEmployeePayrollFromSupabase(String employeeId) async {
    final normalizedId = employeeId.trim();
    if (normalizedId.isEmpty) return;
    final data = await _getAuth(
        '/api/employees/${Uri.encodeComponent(normalizedId)}/payroll');
    if (data['ok'] != true || data['payroll'] is! List) {
      throw Exception(data['message']?.toString() ??
          'Unable to load employee payroll from Neon.');
    }
    final refreshed = <PayrollRecord>[];
    for (final raw in data['payroll'] as List) {
      if (raw is! Map) continue;
      try {
        refreshed.add(_payrollFromSupabase(Map<String, dynamic>.from(raw)));
      } catch (_) {
        // Skip malformed records without exposing payroll values.
      }
    }
    payroll.removeWhere((record) =>
        record.employeeId.trim().toUpperCase() == normalizedId.toUpperCase());
    payroll.addAll(refreshed);
    payroll.sort((a, b) => b.period.compareTo(a.period));
    notifyListeners();
  }

  /// Refreshes only one generated payroll month instead of downloading the
  /// complete payroll history after every batch generation.
  Future<void> loadPayrollMonthFromSupabase(DateTime month) async {
    final data = await _getAuth(
      '/api/payroll?year=${month.year}&month=${month.month}',
    );
    if (data['ok'] != true || data['payroll'] is! List) {
      throw Exception(data['message']?.toString() ??
          'Unable to refresh monthly payroll from Neon.');
    }
    payroll.removeWhere((record) =>
        record.period.year == month.year && record.period.month == month.month);
    final allowedEmployeeIds = employees
        .map((employee) => employee.employeeId.trim().toUpperCase())
        .toSet();
    for (final raw in data['payroll'] as List) {
      if (raw is! Map) continue;
      try {
        final row = Map<String, dynamic>.from(raw);
        final employeeId = (row['employee_id'] ?? row['employeeId'] ?? '')
            .toString()
            .trim()
            .toUpperCase();
        if (_currentUser?.staffScope != null &&
            !allowedEmployeeIds.contains(employeeId)) {
          continue;
        }
        payroll.add(_payrollFromSupabase(row));
      } catch (_) {
        // Skip malformed records without exposing payroll data.
      }
    }
    payroll.sort((a, b) {
      final byPeriod = b.period.compareTo(a.period);
      return byPeriod != 0 ? byPeriod : a.employeeId.compareTo(b.employeeId);
    });
    notifyListeners();
  }

  // ==========================================================================
  // PAYROLL FROM SUPABASE
  // ==========================================================================

  PayrollRecord _payrollFromSupabase(
    Map<String, dynamic> data,
  ) {
    final employeeId =
        data['employee_id']?.toString() ?? data['employeeId']?.toString() ?? '';

    final period = _supabaseDate(
          data['period'],
        ) ??
        DateTime.now();

    final amounts = SavedPayrollAmounts.fromRow(data);
    return PayrollRecord(
      id: data['id']?.toString() ??
          'PAY-$employeeId-${period.year}-${period.month}',
      employeeId: employeeId,
      period: period,
      basicSalary: _doubleValue(
        data['basic_salary'] ?? data['basicSalary'],
      ),
      fwSalary: _doubleValue(
        data['fw_salary'] ?? data['fwSalary'],
      ),
      elaunKedatangan: _doubleValue(
        data['elaun_kedatangan'] ?? data['elaunKedatangan'],
      ),
      elaunPerkhidmatan: _doubleValue(
        data['elaun_perkhidmatan'] ??
            data['elaunPerkhidmatan'] ??
            data['other_allowance'] ??
            data['otherAllowance'],
      ),
      elaunKerajinan: _doubleValue(
        data['elaun_kerajinan'] ?? data['elaunKerajinan'],
      ),
      elaunMakanan: _doubleValue(
        data['elaun_makanan'] ??
            data['elaunMakanan'] ??
            data['food_allowance'] ??
            data['foodAllowance'],
      ),
      overtime: _doubleValue(
        data['overtime'],
      ),
      bonus: _doubleValue(
        data['bonus'],
      ),
      commission: _doubleValue(
        data['commission'],
      ),
      otherEarnings: _doubleValue(
        data['other_earnings'] ?? data['otherEarnings'],
      ),
      housingAllowance: _doubleValue(
        data['housing_allowance'] ?? data['housingAllowance'],
      ),
      travelAllowance: _doubleValue(
        data['travel_allowance'] ?? data['travelAllowance'],
      ),
      cutiUmum: _doubleValue(
        data['cuti_umum'] ?? data['cutiUmum'],
      ),
      epfEmployee: _doubleValue(
        data['epf_employee'] ?? data['epfEmployee'],
      ),
      socsoEmployee: _doubleValue(
        data['socso_employee'] ?? data['socsoEmployee'],
      ),
      eisEmployee: _doubleValue(
        data['eis_employee'] ?? data['eisEmployee'],
      ),
      pcb: _doubleValue(
        data['pcb'],
      ),
      zakat: _doubleValue(
        data['zakat'],
      ),
      advanceDeduction: _doubleValue(
        data['advance'] ??
            data['advance_deduction'] ??
            data['advanceDeduction'],
      ),
      loanDeduction: _doubleValue(
        data['loan_deduction'] ?? data['loanDeduction'],
      ),
      unpaidLeave: _doubleValue(
        data['unpaid_leave'] ??
            data['unpaidLeave'] ??
            data['unpaid_deduction'] ??
            data['unpaidDeduction'],
      ),
      lateDeduction: _doubleValue(
        data['late_deduction'] ?? data['lateDeduction'],
      ),
      otherDeductionAmount: _doubleValue(
        data['other_deduction'] ?? data['otherDeduction'],
      ),
      epfEmployer: _doubleValue(
        data['epf_employer'] ?? data['epfEmployer'],
      ),
      socsoEmployer: _doubleValue(
        data['socso_employer'] ?? data['socsoEmployer'],
      ),
      eisEmployer: _doubleValue(
        data['eis_employer'] ?? data['eisEmployer'],
      ),
      newIcNo:
          data['new_ic_no']?.toString() ?? data['newIcNo']?.toString() ?? '',
      bankCode:
          data['bank_code']?.toString() ?? data['bankCode']?.toString() ?? '',
      bankAccount: data['bank_account']?.toString() ??
          data['bankAccount']?.toString() ??
          '',
      bankName:
          data['bank_name']?.toString() ?? data['bankName']?.toString() ?? '',
      storedGrossSalary: amounts.gross,
      storedNetSalary: amounts.unroundedNet,
      storedTotalDeductions: amounts.deductions,
      isPaid: _supabaseBool(data['is_paid'] ?? data['isPaid']),
      paidAt: _supabaseDate(data['paid_at'] ?? data['paidAt']),
      paymentReference: data['payment_reference']?.toString() ??
          data['paymentReference']?.toString() ??
          '',
      isPublished: _supabaseBool(
        data['is_published'] ?? data['isPublished'],
      ),
      publishedAt: _supabaseDate(
        data['published_at'] ?? data['publishedAt'],
      ),
      publishedBy: data['published_by']?.toString() ??
          data['publishedBy']?.toString() ??
          '',
      remarks: data['remarks']?.toString(),
      createdAt: _supabaseDate(
        data['created_at'] ?? data['createdAt'],
      ),
      updatedAt: _supabaseDate(
        data['updated_at'] ?? data['updatedAt'],
      ),
    );
  }

  // ==========================================================================
  // LOAD ATTENDANCE
  // ==========================================================================

  Future<void>? _attendanceLoadInFlight;

  // Share simultaneous refreshes instead of issuing duplicate REST requests.
  Future<void> loadAttendanceFromSupabase() {
    final existing = _attendanceLoadInFlight;
    if (existing != null) return existing;
    final pending = _loadAttendanceFromSupabaseInternal();
    _attendanceLoadInFlight = pending;
    return pending.whenComplete(() {
      if (identical(_attendanceLoadInFlight, pending)) {
        _attendanceLoadInFlight = null;
      }
    });
  }

  Future<void> _loadAttendanceFromSupabaseInternal() async {
    try {
      // Use the authenticated Neon Node API, not legacy Supabase PostgREST.
      // The API enforces employee and branch scope from the signed session.
      final response = await loadNeonAttendance();

      attendance.clear();

      final allowedEmployeeIds = employees
          .map((employee) => employee.employeeId.trim().toUpperCase())
          .toSet();

      for (final row in response) {
        try {
          final employeeId = (row['employee_id'] ?? row['employeeId'] ?? '')
              .toString()
              .trim()
              .toUpperCase();
          if (_currentUser?.staffScope != null &&
              !allowedEmployeeIds.contains(employeeId)) {
            continue;
          }
          attendance.add(
            _attendanceFromSupabase(
              Map<String, dynamic>.from(
                row,
              ),
            ),
          );
        } catch (_) {
          // Skip malformed attendance rows without exposing row details.
        }
      }

      notifyListeners();
    } catch (_) {
      rethrow;
    }
  }

  // ==========================================================================
  // ATTENDANCE FROM SUPABASE
  // ==========================================================================

  AttendanceRecord _attendanceFromSupabase(
    Map<String, dynamic> data,
  ) {
    return AttendanceRecord(
      id: data['id']?.toString() ?? '',
      employeeId: data['employee_id']?.toString() ??
          data['employeeId']?.toString() ??
          '',
      branchId:
          data['branch_id']?.toString() ?? data['branchId']?.toString() ?? '',
      date: _supabaseDate(
            data['date'] ?? data['attendance_date'],
          ) ??
          DateTime.now(),
      checkIn: data['working_in']?.toString() ??
          data['check_in']?.toString() ??
          data['checkIn']?.toString() ??
          '-',
      checkOut: data['working_out']?.toString() ??
          data['check_out']?.toString() ??
          data['checkOut']?.toString() ??
          '-',
      status: data['status']?.toString() ?? 'Present',
      morningIn: data['morning_in']?.toString() ?? '',
      morningOut: data['morning_out']?.toString() ?? '',
      afternoonIn: data['afternoon_in']?.toString() ?? '',
      afternoonOut: data['afternoon_out']?.toString() ?? '',
      overtimeIn: data['overtime_in']?.toString() ?? '',
      overtimeOut: data['overtime_out']?.toString() ?? '',
      isUnpaid: data['is_unpaid'] == true,
      otAuthorized: data['ot_authorized'] == true,
      approvedOtMinutes: data['approved_ot_minutes'] == null
          ? null
          : _doubleValue(data['approved_ot_minutes']).round(),
      overtimeMinutes: _doubleValue(data['overtime_minutes']).round(),
    );
  }

  // ==========================================================================
  // LOGIN WITH SUPABASE AUTH COMPATIBILITY
  // ==========================================================================

  Future<String?> loginWithSupabaseAuth(
    String username,
    String password,
  ) async {
    return login(
      username,
      password,
    );
  }

  // ==========================================================================
  // LOGIN
  // ==========================================================================

  Future<String?> login(
    String username,
    String password,
  ) async {
    final enteredUsername = username.trim();
    final enteredPassword = password.trim();

    if (enteredUsername.isEmpty) {
      return 'Please enter your username or employee ID.';
    }
    if (enteredPassword.isEmpty) {
      return 'Please enter your password.';
    }

    try {
      final data = await _postAuth(
        '/api/auth/login',
        {
          'username': enteredUsername,
          'password': enteredPassword,
        },
      );

      if (data['ok'] != true) {
        return data['message']?.toString() ?? 'Invalid username or password.';
      }

      final userData = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'])
          : <String, dynamic>{};

      final firstLogin = data['firstLogin'] == true ||
          data['requiresOtp'] == true ||
          userData['firstLogin'] == true ||
          userData['requiresOtp'] == true;

      final employeeId = userData['employeeId']?.toString() ??
          data['employeeId']?.toString() ??
          enteredUsername.toUpperCase();

      final email =
          userData['email']?.toString() ?? data['email']?.toString() ?? '';

      final role =
          userData['role']?.toString().trim().toLowerCase() ?? 'employee';

      if (firstLogin && (role == 'employee' || data['requiresPasswordChange'] == true)) {
        _firstLoginOtpState = FirstLoginOtpState(
          employeeId: employeeId,
          email: email,
          username: userData['username']?.toString() ??
              userData['email']?.toString() ??
              enteredUsername,
          verificationId: data['verificationId']?.toString(),
        );

        notifyListeners();
        return 'FIRST_LOGIN_PASSWORD_REQUIRED';
      }

      final backendEmployee = userData['employee'] is Map
          ? Map<String, dynamic>.from(userData['employee'])
          : <String, dynamic>{};

      String? branchId = userData['branchId']?.toString() ??
          userData['branch_id']?.toString() ??
          backendEmployee['branchId']?.toString() ??
          backendEmployee['branch_id']?.toString();

      if (role == 'branch' && (branchId == null || branchId.trim().isEmpty)) {
        final backendUsername = userData['username']?.toString().trim() ?? '';
        final backendEmail = userData['email']?.toString().trim() ?? '';

        branchId = backendUsername.isNotEmpty
            ? backendUsername
            : backendEmail.isNotEmpty
                ? backendEmail
                : enteredUsername;
      }

      final isReviewer = userData['isReviewer'] == true;
      String? displayName = backendEmployee['name']?.toString() ?? userData['displayName']?.toString();

      final responseUsername = userData['username']?.toString().trim() ?? '';
      final responseEmail = userData['email']?.toString().trim() ?? '';
      final accountUsername = responseUsername.isNotEmpty
          ? responseUsername
          : responseEmail.isNotEmpty
              ? responseEmail
              : enteredUsername;

      if (role == 'employee' && !isReviewer) {
        try {
          if (!_employeesLoaded) {
            await loadEmployeesFromSupabase();
          }
          final localEmployee = findEmployee(employeeId);
          if (localEmployee != null) {
            branchId ??= localEmployee.branchId;
            displayName ??= localEmployee.name;
          }
        } catch (_) {
          // Compatibility lookup is best-effort.
        }
      }

      _currentUser = app_user(
        username: accountUsername,
        role: role,
        branchId: branchId,
        employeeId: employeeId,
        displayName: isReviewer ? 'Google Play Reviewer' : displayName ?? email,
        staffScope: userData['staffScope']?.toString() ??
            userData['staff_scope']?.toString(),
        isReviewer: isReviewer,
        adminAccess: AdminOperationalAccess.from(userData['adminScope']),
      );
      _accessToken = data['accessToken']?.toString();
      if (_accessToken == null || _accessToken!.isEmpty) {
        _currentUser = null;
        return 'The server did not issue a valid session.';
      }
      _dataAccessToken = data['dataAccessToken']?.toString();
      _portalPermissions = _readPortalPermissions(userData['permissions']);
      _applyDatabaseSession();

      _firstLoginOtpState = null;
      await _persistCurrentUser();
      notifyListeners();
      await _loadDataForCurrentUser();
      await _recordEmployeeGardenVisit();

      if (_currentUser?.isBranch == true) {
        try {
          final resolvedBranch =
              getBranch(_currentUser?.branchId ?? enteredUsername)?.id ??
                  _currentUser?.branchId ??
                  enteredUsername;
          final response = await _database
              .from('branch_activity_logs')
              .insert({
                'branch_id': resolvedBranch,
                'action': 'BRANCH_LOGIN',
                'opened_at': DateTime.now().toUtc().toIso8601String(),
                'details': {'username': accountUsername},
              })
              .select('id')
              .single();
          _branchLoginActivityId = response['id']?.toString();
        } catch (_) {
          // Activity logging must never block a successful login.
        }
      }

      return null;
    } on http.ClientException {
      return 'Cannot connect to the payroll server. Make sure the Node.js backend is running.';
    } catch (_) {
      return 'Login failed. Please try again.';
    }
  }

  Future<String?> requestFirstLoginOtp() async {
    final state = _firstLoginOtpState;

    if (state == null) {
      return 'No first-login session found. Please login again.';
    }

    final username = state.username?.trim();

    if (username == null || username.isEmpty) {
      return 'No username found. Please login again.';
    }

    try {
      final data = await _postAuth(
        '/api/auth/send-otp',
        {
          'username': username,
        },
      );

      if (data['ok'] != true) {
        return data['message']?.toString() ?? 'Unable to generate OTP.';
      }

      _firstLoginOtpState = state.copyWith(
        otpId: data['otpId']?.toString(),
      );

      notifyListeners();

      return null;
    } catch (_) {
      return 'Unable to request OTP. Please try again.';
    }
  }

  Future<String?> requestOtp() => requestFirstLoginOtp();

  Future<String?> verifyFirstLoginOtp(String otp) async {
    final state = _firstLoginOtpState;

    if (state == null) {
      return 'No first-login session found. Please login again.';
    }

    final username = state.username?.trim();

    if (username == null || username.isEmpty) {
      return 'No username found. Please login again.';
    }

    final code = otp.trim();

    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      return 'Please enter the 6-digit OTP.';
    }

    try {
      final data = await _postAuth(
        '/api/auth/verify-otp',
        {
          'username': username,
          'otp': code,
        },
      );

      if (data['ok'] != true) {
        return data['message']?.toString() ?? 'OTP verification failed.';
      }

      _firstLoginOtpState = state.copyWith(
        verificationId: data['verificationId']?.toString(),
      );

      notifyListeners();

      return null;
    } catch (_) {
      return 'OTP verification failed. Please try again.';
    }
  }

  Future<String?> verifyOtp(String otp) => verifyFirstLoginOtp(otp);

  Future<String?> completeFirstLogin(String newPassword) async {
    final state = _firstLoginOtpState;
    if (state == null ||
        state.verificationId == null ||
        state.verificationId!.isEmpty) {
      return 'Your first-login session has expired. Please login again.';
    }

    final password = newPassword.trim();
    if (password.length < 8) {
      return 'Password must contain at least 8 characters.';
    }

    try {
      final data = await _postAuth(
        '/api/auth/set-password',
        {
          'verificationId': state.verificationId,
          'newPassword': password,
        },
      );

      if (data['ok'] != true) {
        return data['message']?.toString() ??
            'Unable to create the new password.';
      }

      final userData = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'])
          : <String, dynamic>{};

      final employeeId = userData['employeeId']?.toString() ?? state.employeeId;
      final isReviewer = userData['isReviewer'] == true;

      final employee = userData['employee'] is Map
          ? Map<String, dynamic>.from(userData['employee'])
          : <String, dynamic>{};

      String? branchId =
          employee['branchId']?.toString() ?? employee['branch_id']?.toString();

      String? displayName = employee['name']?.toString();

      if (!isReviewer) {
        try {
          if (!_employeesLoaded) {
            await loadEmployeesFromSupabase();
          }
          final localEmployee = findEmployee(employeeId);
          if (localEmployee != null) {
            branchId ??= localEmployee.branchId;
            displayName ??= localEmployee.name;
          }
        } catch (_) {
          // Compatibility lookup is best-effort.
        }
      }

      _currentUser = app_user(
        username: userData['username']?.toString() ??
            userData['email']?.toString() ??
            employeeId,
        role: userData['role']?.toString() ?? 'employee',
        branchId: branchId,
        employeeId: employeeId,
        displayName: displayName ?? userData['email']?.toString(),
        staffScope: userData['staffScope']?.toString() ??
            userData['staff_scope']?.toString(),
        isReviewer: isReviewer,
        adminAccess: AdminOperationalAccess.from(userData['adminScope']),
      );
      _accessToken = data['accessToken']?.toString();
      if (_accessToken == null || _accessToken!.isEmpty) {
        _currentUser = null;
        return 'The server did not issue a valid session.';
      }
      _dataAccessToken = data['dataAccessToken']?.toString();
      _portalPermissions = _readPortalPermissions(userData['permissions']);
      _applyDatabaseSession();

      _firstLoginOtpState = null;
      await _persistCurrentUser();
      notifyListeners();
      await _loadDataForCurrentUser();
      await _recordEmployeeGardenVisit();
      return null;
    } catch (_) {
      return 'Unable to complete first login. Please try again.';
    }
  }

  Future<String?> setNewPassword(String newPassword) =>
      completeFirstLogin(newPassword);

  void cancelFirstLoginOtp() {
    _firstLoginOtpState = null;
    notifyListeners();
  }

  // ==========================================================================
  // LOAD CURRENT USER DATA
  // ==========================================================================

  Future<void> _loadDataForCurrentUser() async {
    if (isReviewer || _currentUser?.isRequestAdmin == true || _currentUser?.adminAccess != null) {
      employees.clear();
      payroll.clear();
      attendance.clear();
      users.clear();
      _employeesLoaded = false;
      notifyListeners();
      return;
    }

    if (_currentUser?.isBranch == true) {
      employees.clear();
      payroll.clear();
      attendance.clear();
      if (hasPortalPermission('branch_dashboard') || hasPortalPermission('branch_attendance_view')) {
        await loadEmployeesFromSupabase();
      }
      if (hasPortalPermission('branch_attendance_view')) {
        await loadAttendanceFromSupabase();
      }
      notifyListeners();
      return;
    }

    try {
      await loadEmployeesFromSupabase();
      // Employees only need their own published payroll. Admin and branch
      // dashboards retain complete history for reports and exports.
      final signedInEmployeeId = _currentUser?.employeeId?.trim() ?? '';
      // Payroll and attendance are independent after employees have loaded.
      // Fetch both concurrently to shorten admin/branch dashboard startup.
      final payrollLoad =
          _currentUser?.isEmployee == true && signedInEmployeeId.isNotEmpty
              ? loadCurrentEmployeePayrollFromSupabase(signedInEmployeeId)
              : loadPayrollFromSupabase();
      await Future.wait<void>([
        payrollLoad,
        loadAttendanceFromSupabase(),
      ]);
    } catch (_) {}

    notifyListeners();
  }

  // ==========================================================================
  // LOGOUT
  // ==========================================================================

  Future<void> logout() async {
    final activityId = _branchLoginActivityId;
    _branchLoginActivityId = null;

    if (activityId != null) {
      try {
        await _database
            .from('branch_activity_logs')
            .update({'closed_at': DateTime.now().toUtc().toIso8601String()}).eq(
                'id', activityId);
      } catch (_) {
        // Activity logging must never block logout.
      }
    }

    if (_accessToken != null) {
      try {
        await NeonApi.jsonRequest('/api/auth/logout').timeout(const Duration(seconds: 5));
      } catch (_) {
        // Clear the local session even when the server cannot be reached.
      }
    }

    _currentUser = null;
    _accessToken = null;
    _portalPermissions = const {};
    _employeeGardenProgress = const EmployeeGardenProgress();
    SupabaseService.setDatabaseAuth(null);
    _dataAccessToken = null;

    await _clearStoredUser();

    notifyListeners();
  }

  // ==========================================================================
  // NORMALISATION
  // ==========================================================================

  String _normalise(
    String value,
  ) {
    return value.trim().toUpperCase();
  }

  // ==========================================================================
  // BRANCH LOOKUP
  // ==========================================================================

  Branch? getBranch(
    String branchId,
  ) {
    var id = _normalise(branchId);

    const branchLoginAliases = <String, String>{};

    id = branchLoginAliases[id] ?? id;

    if (id.isEmpty) {
      return null;
    }

    for (final branch in branches) {
      if (_normalise(branch.id) == id ||
          _normalise(branch.name) == id ||
          _normalise(branch.username) == id) {
        return branch;
      }
    }

    return null;
  }

  Branch? branchById(
    String branchId,
  ) {
    return getBranch(branchId);
  }

  // ==========================================================================
  // EMPLOYEE LOOKUP
  // ==========================================================================

  Employee? findEmployee(
    String employeeId,
  ) {
    final id = _normalise(employeeId);

    if (id.isEmpty) {
      return null;
    }

    for (final employee in employees) {
      if (_normalise(
            employee.employeeId,
          ) ==
          id) {
        return employee;
      }
    }

    return null;
  }

  Employee? employeeById(
    String employeeId,
  ) {
    return findEmployee(employeeId);
  }

  // ==========================================================================
  // EMPLOYEE USER LOOKUP
  // ==========================================================================

  app_user? _findEmployeeUser(
    String employeeId,
  ) {
    final id = _normalise(employeeId);

    for (final user in users) {
      if (user.isEmployee &&
          _normalise(
                user.employeeId ?? user.username,
              ) ==
              id) {
        return user;
      }
    }

    return null;
  }

  // ==========================================================================
  // EMPLOYEE -> BRANCH
  // ==========================================================================

  String? branchIdForEmployee(
    String employeeId,
  ) {
    final employee = findEmployee(employeeId);

    if (employee != null && employee.branchId.trim().isNotEmpty) {
      final branch = getBranch(
        employee.branchId,
      );

      return branch?.id ?? employee.branchId.trim();
    }

    final user = _findEmployeeUser(
      employeeId,
    );

    if (user != null &&
        user.branchId != null &&
        user.branchId!.trim().isNotEmpty) {
      return user.branchId;
    }

    return null;
  }

  // ==========================================================================
  // ALL EMPLOYEES
  // ==========================================================================

  bool _employeeAllowedByStaffScope(Employee employee) {
    final scope = _currentUser?.staffScope?.trim().toLowerCase();
    if (scope == null || scope.isEmpty) return true;
    final foreign = employee.address.toUpperCase().contains('FRN');
    if (scope == 'foreign') return foreign;
    if (scope == 'local') return !foreign;
    return false;
  }

  List<Employee> get allEmployees {
    return List<Employee>.from(
      employees,
    );
  }

  // ==========================================================================
  // EMPLOYEES FOR BRANCH
  // ==========================================================================

  List<Employee> branchEmployees(
    String branchId,
  ) {
    final branch = getBranch(branchId);

    if (branch == null) {
      return [];
    }

    final id = _normalise(branch.id);

    final result = employees
        .where(
          (employee) =>
              !employee.isManagementStaff &&
              !employee.isTempStaff &&
              !employee.isSupportStaff &&
              _normalise(
                    employee.branchId,
                  ) ==
                  id,
        )
        .toList();

    result.sort(
      (a, b) => a.name.toLowerCase().compareTo(
            b.name.toLowerCase(),
          ),
    );

    return result;
  }

  List<Employee> get currentBranchEmployees {
    final branchId = currentBranchId;

    if (branchId == null || branchId.trim().isEmpty) {
      return [];
    }

    return branchEmployees(
      branchId,
    );
  }

  Branch? get currentBranch {
    final id = currentBranchId;

    if (id == null) {
      return null;
    }

    return getBranch(id);
  }

  // ==========================================================================
  // ADD EMPLOYEE
  // ==========================================================================

  Future<String> addEmployee(
    Employee employee, {
    required String branchId,
    required Map<String, dynamic> salaryDefaults,
    String employmentStatus = 'active',
    String? payrollBranchId,
  }) async {
    final cleanId = employee.employeeId.trim();

    if (cleanId.isEmpty) {
      return 'Employee ID is required.';
    }

    if (findEmployee(cleanId) != null) {
      return 'Employee ID $cleanId already exists.';
    }

    final branch = getBranch(branchId);

    if (branch == null) {
      return 'Invalid branch ID: $branchId';
    }

    final employeeWithBranch = employee.copyWith(
      branchId: branch.id,
    );

    try {
      final employeePayload = _employeeToSupabase(employeeWithBranch)
        ..['employment_status'] = employmentStatus
        ..['payroll_branch_id'] = payrollBranchId;
      await _database.from('employees').insert(employeePayload);

      try {
        final salaryPayload = <String, dynamic>{
          'employee_id': cleanId,
          ...salaryDefaults,
        };
        try {
          await _database
              .from('employee_salary_defaults')
              .insert(salaryPayload);
        } catch (error) {
          final text = error.toString().toLowerCase();
          final addressColumnMissing = text.contains('pgrst204') &&
              text.contains("'address'") &&
              text.contains('employee_salary_defaults');
          if (!addressColumnMissing) rethrow;

          // Compatibility for deployments where the address migration has
          // not run yet. The employee table still retains the address, and
          // statutory exports already use it as their fallback.
          salaryPayload.remove('address');
          await _database
              .from('employee_salary_defaults')
              .insert(salaryPayload);
        }
      } catch (salaryError) {
        try {
          await _database.from('employees').delete().eq('employee_id', cleanId);
        } catch (rollbackError) {
          return 'Employee $cleanId was added, but salary defaults failed: '
              '$salaryError. Employee rollback also failed: $rollbackError';
        }
        return 'Failed to add employee salary defaults: $salaryError. '
            'Employee creation was rolled back.';
      }

      final accountError = await _provisionEmployeeLogin(
        cleanId,
        email: employeeWithBranch.email,
        isActive: employeeWithBranch.isActive,
      );
      await loadEmployeesFromSupabase();

      if (accountError != null) {
        return 'Employee $cleanId and salary defaults were added, but login '
            'setup failed: $accountError';
      }
      return 'Employee $cleanId added successfully with salary defaults and '
          'login access.';
    } catch (_) {
      return 'Failed to add employee. Please try again.';
    }
  }

  // ==========================================================================
  // UPDATE EMPLOYEE
  // ==========================================================================

  Future<String> updateEmployee(
    Employee updatedEmployee,
  ) async {
    final branch = getBranch(
      updatedEmployee.branchId,
    );

    if (branch == null) {
      return 'Invalid branch: ${updatedEmployee.branchId}';
    }

    try {
      await _database
          .from('employees')
          .update(
            _employeeToSupabase(
              updatedEmployee.copyWith(
                branchId: branch.id,
              ),
            ),
          )
          .eq(
            'employee_id',
            updatedEmployee.employeeId,
          );

      final accountError = await _provisionEmployeeLogin(
        updatedEmployee.employeeId,
        email: updatedEmployee.email,
        isActive: updatedEmployee.isActive,
      );
      if (accountError != null) {
        return 'Employee details were updated, but login setup failed: $accountError';
      }

      await loadEmployeesFromSupabase();
      await loadUsersFromSupabase();

      return 'Employee updated successfully.';
    } catch (_) {
      return 'Failed to update employee. Please try again.';
    }
  }

  // ==========================================================================
  // DELETE EMPLOYEE
  // ==========================================================================

  Future<String> deleteEmployee(
    String employeeId,
  ) async {
    final employee = findEmployee(employeeId);

    if (employee == null) {
      return 'Employee not found.';
    }

    try {
      await _database.from('attendance').delete().eq(
            'employee_id',
            employee.employeeId,
          );

      await _database.from('payroll').delete().eq(
            'employee_id',
            employee.employeeId,
          );

      await NeonApi.jsonRequest(
        '/api/admin/employees/${Uri.encodeComponent(employee.employeeId)}/account',
        method: 'DELETE',
      );

      await _database.from('employees').delete().eq(
            'employee_id',
            employee.employeeId,
          );

      await loadUsersFromSupabase();
      await loadEmployeesFromSupabase();
      await loadPayrollFromSupabase();
      await loadAttendanceFromSupabase();

      return 'Employee deleted successfully.';
    } catch (_) {
      return 'Failed to delete employee. Please try again.';
    }
  }

  // ==========================================================================
  Future<void> updateEmployeeActiveStatus({
    required dynamic employeeId,
    required bool isActive,
  }) async {
    final id = employeeId.toString().trim();
    if (id.isEmpty) throw Exception('Employee ID was not found.');

    await _database.rpc(
      'set_employee_active_status',
      params: {
        'p_employee_id': id,
        'p_is_active': isActive,
      },
    );

    final employee = findEmployee(id);
    if (employee != null) {
      final index = employeesDemo.indexOf(employee);
      if (index >= 0) {
        employeesDemo[index] = employee.copyWith(isActive: isActive);
      }
    }
    notifyListeners();
  }

  // ==========================================================================
  // CREATE / UPDATE EMPLOYEE LOGIN
  // ==========================================================================

  Future<String> createOrResetEmployeeLogin(
    String employeeId, {
    required String email,
    required bool isActive,
  }) async {
    final error = await _provisionEmployeeLogin(
      employeeId,
      email: email,
      isActive: isActive,
      resetPassword: true,
    );
    return error ??
        'Application login is ready. User ID: employee email, default password: 112233.';
  }

  Future<String?> _provisionEmployeeLogin(
    String employeeId, {
    required String email,
    required bool isActive,
    bool resetPassword = false,
  }) async {
    try {
      final data = await _postAuth(
        '/api/admin/employees/${Uri.encodeComponent(employeeId.trim())}/account'
        '?email=${Uri.encodeQueryComponent(email.trim())}'
        '&isActive=$isActive',
        {
          'email': email.trim(),
          'isActive': isActive,
          'resetPassword': resetPassword,
        },
        authenticated: true,
      );
      if (data['ok'] == true) return null;
      return data['message']?.toString() ??
          'Unable to create the employee login account.';
    } catch (_) {
      return 'Unable to contact the payroll server.';
    }
  }

  // ==========================================================================
  // IMPORT EMPLOYEE CSV
  // ==========================================================================

  Future<String> importEmployeesCsv() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) {
        return 'No employee CSV file selected.';
      }

      final file = result.files.first;

      if (file.bytes == null) {
        return 'Unable to read the employee CSV file.';
      }

      final csvText = utf8.decode(
        file.bytes!,
        allowMalformed: true,
      );

      return await importEmployeesCsvText(
        csvText,
      );
    } catch (e) {
      return 'Employee CSV import failed: $e';
    }
  }

  // ==========================================================================
  // IMPORT EMPLOYEE CSV TEXT
  // ==========================================================================

  Future<String> importEmployeesCsvText(
    String csvText,
  ) async {
    final lines = csvText
        .replaceAll(
          '\r\n',
          '\n',
        )
        .replaceAll(
          '\r',
          '\n',
        )
        .split('\n')
        .where(
          (line) => line.trim().isNotEmpty,
        )
        .toList();

    if (lines.isEmpty) {
      return 'Employee CSV file is empty.';
    }

    final headers = _parseCsvLine(
      lines.first,
    )
        .map(
          _normaliseHeader,
        )
        .toList();

    if (!_hasRequiredEmployeeColumns(
      headers,
    )) {
      return '''
Invalid employee CSV.

Required columns:

employeeId,name,designation,department,email,newIcNo,bankCode,bankAccount,phone,address,joiningDate,isActive,branchId
''';
    }

    int imported = 0;
    int updated = 0;
    int skipped = 0;

    final errors = <String>[];

    for (int lineIndex = 1; lineIndex < lines.length; lineIndex++) {
      try {
        final values = _parseCsvLine(
          lines[lineIndex],
        );

        final row = <String, String>{};

        for (int i = 0; i < headers.length; i++) {
          row[headers[i]] = i < values.length ? values[i].trim() : '';
        }

        final employeeId = _csvValue(
          row,
          [
            'employeeid',
            'employee_id',
            'id',
          ],
        );

        final name = _csvValue(
          row,
          [
            'name',
            'employee_name',
            'employeename',
          ],
        );

        final branchId = _csvValue(
          row,
          [
            'branchid',
            'branch_id',
            'branch',
          ],
        );

        if (employeeId.isEmpty) {
          skipped++;

          errors.add(
            'Line ${lineIndex + 1}: Employee ID is missing.',
          );

          continue;
        }

        if (name.isEmpty) {
          skipped++;

          errors.add(
            'Line ${lineIndex + 1}: Employee name is missing.',
          );

          continue;
        }

        if (branchId.isEmpty) {
          skipped++;

          errors.add(
            'Line ${lineIndex + 1}: Branch ID is missing.',
          );

          continue;
        }

        final branch = getBranch(branchId);

        if (branch == null) {
          skipped++;

          errors.add(
            'Line ${lineIndex + 1}: Invalid branch "$branchId".',
          );

          continue;
        }

        final joiningDate = _parseDate(
          _csvValue(
            row,
            [
              'joiningdate',
              'joining_date',
              'datejoined',
              'date_joined',
            ],
          ),
        );

        if (joiningDate == null) {
          skipped++;

          errors.add(
            'Line ${lineIndex + 1}: Invalid joining date.',
          );

          continue;
        }

        final employee = Employee(
          employeeId: employeeId,
          name: name,
          designation: _csvValue(
            row,
            [
              'designation',
              'position',
              'jobtitle',
              'job_title',
            ],
          ),
          department: _csvValue(
            row,
            [
              'department',
              'dept',
            ],
          ),
          email: _csvValue(
            row,
            [
              'email',
              'emailaddress',
              'email_address',
            ],
          ),
          newIcNo: _csvValue(
            row,
            [
              'newicno',
              'new_ic_no',
              'icno',
              'ic_no',
              'ic',
            ],
          ),
          bankCode: _csvValue(
            row,
            [
              'bankcode',
              'bank_code',
              'bank',
            ],
          ),
          bankAccount: _csvValue(
            row,
            [
              'bankaccount',
              'bank_account',
              'accountnumber',
              'account_number',
            ],
          ),
          phone: _csvValue(
            row,
            [
              'phone',
              'mobile',
              'telephone',
              'contact',
            ],
          ),
          address: _csvValue(
            row,
            [
              'address',
              'homeaddress',
              'home_address',
            ],
          ),
          joiningDate: joiningDate,
          isActive: _parseBool(
            _csvValue(
              row,
              [
                'isactive',
                'is_active',
                'active',
                'status',
              ],
            ),
          ),
          branchId: branch.id,
        );

        final existing = findEmployee(
          employeeId,
        );

        if (existing != null) {
          await _database
              .from('employees')
              .update(
                _employeeToSupabase(
                  employee,
                ),
              )
              .eq(
                'employee_id',
                employeeId,
              );

          final accountError = await _provisionEmployeeLogin(
            employeeId,
            email: employee.email,
            isActive: employee.isActive,
          );
          if (accountError != null) throw Exception(accountError);

          updated++;
        } else {
          await _database.from('employees').insert(
                _employeeToSupabase(
                  employee,
                ),
              );

          final accountError = await _provisionEmployeeLogin(
            employeeId,
            email: employee.email,
            isActive: employee.isActive,
          );
          if (accountError != null) throw Exception(accountError);

          imported++;
        }
      } catch (e) {
        skipped++;

        errors.add(
          'Line ${lineIndex + 1}: $e',
        );
      }
    }

    await loadEmployeesFromSupabase();
    await loadUsersFromSupabase();

    final message = StringBuffer();

    message.writeln(
      'Employee CSV import completed.',
    );

    message.writeln(
      'Imported: $imported',
    );

    message.writeln(
      'Updated: $updated',
    );

    message.writeln(
      'Skipped: $skipped',
    );

    if (errors.isNotEmpty) {
      message.writeln();
      message.writeln(
        'Errors:',
      );

      for (final error in errors.take(10)) {
        message.writeln(
          '• $error',
        );
      }

      if (errors.length > 10) {
        message.writeln(
          '...and ${errors.length - 10} more.',
        );
      }
    }

    return message.toString();
  }

  // ==========================================================================
  // PAYROLL CSV IMPORT
  // ==========================================================================

  Future<String> importPayrollCsv() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) {
        return 'No payroll CSV file selected.';
      }

      final file = result.files.first;

      if (file.bytes == null) {
        return 'Unable to read the payroll CSV file.';
      }

      final csvText = utf8.decode(
        file.bytes!,
        allowMalformed: true,
      );

      return await importPayrollCsvText(
        csvText,
      );
    } catch (e) {
      return 'Payroll CSV import failed: $e';
    }
  }

  // ==========================================================================
  // PAYROLL CSV TEXT
  // ==========================================================================

  Future<String> importPayrollCsvText(
    String csvText,
  ) async {
    final lines = csvText
        .replaceAll(
          '\r\n',
          '\n',
        )
        .replaceAll(
          '\r',
          '\n',
        )
        .split('\n')
        .where(
          (line) => line.trim().isNotEmpty,
        )
        .toList();

    if (lines.isEmpty) {
      return 'Payroll CSV file is empty.';
    }

    final headers = _parseCsvLine(
      lines.first,
    )
        .map(
          _normalisePayrollHeader,
        )
        .toList();

    if (!_hasRequiredPayrollColumns(
      headers,
    )) {
      return '''
Invalid payroll CSV.

Required columns:

employeeId,period,basicSalary,ELAUN KEDATANGAN,ELAUN PERKHIDMATAN,ELAUN KERAJINAN,OVERTIME,bonus,commission,otherEarnings,CUTI UMUM,epfEmployee,socsoEmployee,eisEmployee,pcb,zakat,epfEmployer,socsoEmployer,eisEmployer
''';
    }

    int imported = 0;
    int updated = 0;
    int skipped = 0;

    final errors = <String>[];

    for (int lineIndex = 1; lineIndex < lines.length; lineIndex++) {
      try {
        final values = _parseCsvLine(
          lines[lineIndex],
        );

        final row = <String, String>{};

        for (int i = 0; i < headers.length; i++) {
          row[headers[i]] = i < values.length ? values[i].trim() : '';
        }

        final employeeId = _csvValue(
          row,
          [
            'employeeid',
            'employee_id',
            'id',
          ],
        );

        if (employeeId.isEmpty) {
          skipped++;

          errors.add(
            'Line ${lineIndex + 1}: Employee ID is missing.',
          );

          continue;
        }

        final employee = findEmployee(
          employeeId,
        );

        if (employee == null) {
          skipped++;

          errors.add(
            'Line ${lineIndex + 1}: Employee $employeeId does not exist. Import employee CSV first.',
          );

          continue;
        }

        final period = _parsePayrollPeriod(
          _csvValue(
            row,
            [
              'period',
              'payrollperiod',
              'pay_period',
              'payperiod',
            ],
          ),
        );

        if (period == null) {
          skipped++;

          errors.add(
            'Line ${lineIndex + 1}: Invalid payroll period.',
          );

          continue;
        }

        final payrollId =
            'PAY-${employee.employeeId}-${period.year}-${period.month.toString().padLeft(2, '0')}';

        final record = PayrollRecord(
          id: payrollId,
          employeeId: employee.employeeId,
          period: period,
          basicSalary: _csvMoney(
            row,
            [
              'basicsalary',
              'basic_salary',
            ],
          ),
          elaunKedatangan: _csvMoney(
            row,
            [
              'elaunkedatangan',
            ],
          ),
          elaunPerkhidmatan: _csvMoney(
            row,
            [
              'elaunperkhidmatan',
              'elauanperkhidmatan',
            ],
          ),
          elaunKerajinan: _csvMoney(
            row,
            [
              'elaunkerajinan',
            ],
          ),
          elaunMakanan: _csvMoney(
            row,
            [
              'elaunmakanan',
              'foodallowance',
            ],
          ),
          overtime: _csvMoney(
            row,
            [
              'overtime',
              'ot',
            ],
          ),
          bonus: _csvMoney(
            row,
            [
              'bonus',
            ],
          ),
          commission: _csvMoney(
            row,
            [
              'commission',
            ],
          ),
          otherEarnings: _csvMoney(
            row,
            [
              'otherearnings',
              'other_earnings',
            ],
          ),
          cutiUmum: _csvMoney(
            row,
            [
              'cutiumum',
            ],
          ),
          epfEmployee: _csvMoney(
            row,
            [
              'epfemployee',
              'epf_employee',
            ],
          ),
          socsoEmployee: _csvMoney(
            row,
            [
              'socsoemployee',
              'socso_employee',
            ],
          ),
          eisEmployee: _csvMoney(
            row,
            [
              'eisemployee',
              'eis_employee',
            ],
          ),
          pcb: _csvMoney(
            row,
            [
              'pcb',
            ],
          ),
          zakat: _csvMoney(
            row,
            [
              'zakat',
            ],
          ),
          epfEmployer: _csvMoney(
            row,
            [
              'epfemployer',
              'epf_employer',
            ],
          ),
          socsoEmployer: _csvMoney(
            row,
            [
              'socsoemployer',
              'socso_employer',
            ],
          ),
          eisEmployer: _csvMoney(
            row,
            [
              'eisemployer',
              'eis_employer',
            ],
          ),
          newIcNo: employee.newIcNo,
          bankCode: employee.bankCode,
          bankAccount: employee.bankAccount,
          remarks: null,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        final existing = findPayroll(
          employee.employeeId,
          period,
        );

        final data = _payrollToSupabase(
          record,
        );

        if (existing != null) {
          await _database.from('payroll').update(data).eq(
                'id',
                existing.id,
              );

          updated++;
        } else {
          await _database.from('payroll').upsert(data);

          imported++;
        }
      } catch (e) {
        skipped++;

        errors.add(
          'Line ${lineIndex + 1}: $e',
        );
      }
    }

    await loadPayrollFromSupabase();

    final message = StringBuffer();

    message.writeln(
      'Payroll CSV import completed.',
    );

    message.writeln(
      'Imported: $imported',
    );

    message.writeln(
      'Updated: $updated',
    );

    message.writeln(
      'Skipped: $skipped',
    );

    if (errors.isNotEmpty) {
      message.writeln();
      message.writeln(
        'Errors:',
      );

      for (final error in errors.take(10)) {
        message.writeln(
          '• $error',
        );
      }

      if (errors.length > 10) {
        message.writeln(
          '...and ${errors.length - 10} more.',
        );
      }
    }

    return message.toString();
  }

  // ==========================================================================
  // PAYROLL COLUMN VALIDATION
  // ==========================================================================

  bool _hasRequiredPayrollColumns(
    List<String> headers,
  ) {
    const required = <String>[
      'employeeid',
      'period',
      'basicsalary',
      'elaunkedatangan',
      'elaunperkhidmatan',
      'elaunkerajinan',
      'overtime',
      'bonus',
      'commission',
      'otherearnings',
      'cutiumum',
      'epfemployee',
      'socsoemployee',
      'eisemployee',
      'pcb',
      'zakat',
      'epfemployer',
      'socsoemployer',
      'eisemployer',
    ];

    return required.every(
      headers.contains,
    );
  }

  // ==========================================================================
  // PAYROLL HEADER
  // ==========================================================================

  String _normalisePayrollHeader(
    String value,
  ) {
    return value
        .replaceFirst(
          RegExp(r'^\uFEFF'),
          '',
        )
        .trim()
        .toLowerCase()
        .replaceAll(
          RegExp(r'[\s_\-]+'),
          '',
        );
  }

  // ==========================================================================
  // PAYROLL MONEY
  // ==========================================================================

  double _csvMoney(
    Map<String, String> row,
    List<String> keys,
  ) {
    final value = _csvValue(
      row,
      keys,
    );

    if (value.trim().isEmpty) {
      return 0;
    }

    var text = value.trim();

    bool negative = false;

    if (text.startsWith('(') && text.endsWith(')')) {
      negative = true;

      text = text.substring(
        1,
        text.length - 1,
      );
    }

    text = text
        .replaceAll(
          RegExp('rm', caseSensitive: false),
          '',
        )
        .replaceAll(
          ',',
          '',
        )
        .trim();

    final parsed = double.tryParse(text);

    if (parsed == null) {
      return 0;
    }

    return negative ? -parsed : parsed;
  }

  // ==========================================================================
  // PAYROLL PERIOD
  // ==========================================================================

  DateTime? _parsePayrollPeriod(
    String value,
  ) {
    final text = value.trim();

    if (text.isEmpty) {
      return null;
    }

    final yearMonth = RegExp(
      r'^(\d{4})[-/](\d{1,2})$',
    ).firstMatch(text);

    if (yearMonth != null) {
      final year = int.tryParse(
        yearMonth.group(1)!,
      );

      final month = int.tryParse(
        yearMonth.group(2)!,
      );

      if (year != null && month != null && month >= 1 && month <= 12) {
        return DateTime(
          year,
          month,
          1,
        );
      }
    }

    final monthYear = RegExp(
      r'^(\d{1,2})[-/](\d{4})$',
    ).firstMatch(text);

    if (monthYear != null) {
      final month = int.tryParse(
        monthYear.group(1)!,
      );

      final year = int.tryParse(
        monthYear.group(2)!,
      );

      if (year != null && month != null && month >= 1 && month <= 12) {
        return DateTime(
          year,
          month,
          1,
        );
      }
    }

    final fullDate = RegExp(
      r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$',
    ).firstMatch(text);

    if (fullDate != null) {
      final year = int.tryParse(
        fullDate.group(1)!,
      );

      final month = int.tryParse(
        fullDate.group(2)!,
      );

      final day = int.tryParse(
        fullDate.group(3)!,
      );

      if (year != null && month != null && day != null) {
        final result = DateTime(
          year,
          month,
          day,
        );

        if (result.year == year && result.month == month && result.day == day) {
          return result;
        }
      }
    }

    final parsed = DateTime.tryParse(text);

    if (parsed != null) {
      return DateTime(
        parsed.year,
        parsed.month,
        parsed.day,
      );
    }

    return null;
  }

  // ==========================================================================
  // PAYROLL LOOKUP
  // ==========================================================================

  PayrollRecord? findPayroll(
    String employeeId,
    DateTime period,
  ) {
    for (final record in payroll) {
      if (_normalise(
                record.employeeId,
              ) ==
              _normalise(
                employeeId,
              ) &&
          _sameMonth(
            record.period,
            period,
          )) {
        return record;
      }
    }

    return null;
  }

  PayrollRecord? payrollByEmployeeAndPeriod(
    String employeeId,
    DateTime period,
  ) {
    return findPayroll(
      employeeId,
      period,
    );
  }

  // ==========================================================================
  // BRANCH PAYROLL
  // ==========================================================================

  List<PayrollRecord> branchPayroll(
    String branchId,
  ) {
    final branch = getBranch(branchId);

    if (branch == null) {
      return [];
    }

    final ids = employees
        .where(
          (employee) =>
              _normalise(
                employee.branchId,
              ) ==
              _normalise(
                branch.id,
              ),
        )
        .map(
          (employee) => _normalise(
            employee.employeeId,
          ),
        )
        .toSet();

    final result = payroll
        .where(
          (record) => ids.contains(
            _normalise(
              record.employeeId,
            ),
          ),
        )
        .toList();

    result.sort(
      (a, b) => b.period.compareTo(
        a.period,
      ),
    );

    return result;
  }

  List<PayrollRecord> get currentBranchPayroll {
    final branchId = currentBranchId;

    if (branchId == null) {
      return [];
    }

    return branchPayroll(
      branchId,
    );
  }

  // ==========================================================================
  // EMPLOYEE PAYROLL
  // ==========================================================================

  List<PayrollRecord> employeePayroll(
    String employeeId,
  ) {
    final result = payroll
        .where(
          (record) =>
              _normalise(
                record.employeeId,
              ) ==
              _normalise(
                employeeId,
              ),
        )
        .toList();

    result.sort(
      (a, b) => b.period.compareTo(
        a.period,
      ),
    );

    return result;
  }

  List<PayrollRecord> get currentEmployeePayroll {
    final employeeId = currentEmployeeId;

    if (employeeId == null) {
      return [];
    }

    return employeePayroll(
      employeeId,
    );
  }

  // ==========================================================================
  // CURRENT EMPLOYEE
  // ==========================================================================

  Employee? get currentEmployee {
    if (isReviewer) {
      return const Employee(
        employeeId: 'PLAY_REVIEWER',
        name: 'Google Play Reviewer',
        designation: 'App Reviewer',
        department: 'Demonstration',
        email: '',
        newIcNo: '',
        bankCode: '',
        bankAccount: '',
      );
    }

    final id = currentEmployeeId;

    if (id == null || id.trim().isEmpty) {
      return null;
    }

    return findEmployee(id);
  }

  // ==========================================================================
  // ADD PAYROLL
  // ==========================================================================

  Future<void> addPayroll(
    PayrollRecord record,
  ) async {
    try {
      await _database.from('payroll').upsert(
            _payrollToSupabase(
              record,
            ),
          );

      await loadPayrollMonthFromSupabase(record.period);
    } catch (_) {
      rethrow;
    }
  }

  // ==========================================================================
  // DELETE PAYROLL
  // ==========================================================================

  Future<String> deletePayroll(
    String payrollId,
  ) async {
    try {
      await _database.from('payroll').delete().eq(
            'id',
            payrollId,
          );

      await loadPayrollFromSupabase();

      return 'Payroll deleted successfully.';
    } catch (_) {
      return 'Failed to delete payroll. Please try again.';
    }
  }

  // ==========================================================================
  // OLD PAYROLL IMPORT
  // ==========================================================================

  Future<String> importCsv() async {
    return importPayrollCsv();
  }

  // ==========================================================================
  // BRANCH ATTENDANCE
  // ==========================================================================

  List<AttendanceRecord> branchAttendance(
    String branchId,
  ) {
    final branch = getBranch(branchId);

    if (branch == null) {
      return [];
    }

    final id = _normalise(branch.id);

    final result = attendance
        .where(
          (record) =>
              _normalise(
                record.branchId,
              ) ==
              id,
        )
        .toList();

    result.sort(
      (a, b) => b.date.compareTo(
        a.date,
      ),
    );

    return result;
  }

  List<AttendanceRecord> get currentBranchAttendance {
    final branchId = currentBranchId;

    if (branchId == null) {
      return [];
    }

    return branchAttendance(
      branchId,
    );
  }

  // ==========================================================================
  // EMPLOYEE ATTENDANCE
  // ==========================================================================

  List<AttendanceRecord> employeeAttendance(
    String employeeId,
  ) {
    final result = attendance
        .where(
          (record) =>
              _normalise(
                record.employeeId,
              ) ==
              _normalise(
                employeeId,
              ),
        )
        .toList();

    result.sort(
      (a, b) => b.date.compareTo(
        a.date,
      ),
    );

    return result;
  }

  List<AttendanceRecord> get currentEmployeeAttendance {
    final employeeId = currentEmployeeId;

    if (employeeId == null) {
      return [];
    }

    return employeeAttendance(
      employeeId,
    );
  }

  // ==========================================================================
  // ATTENDANCE BY DATE
  // ==========================================================================

  AttendanceRecord? attendanceForDate(
    String employeeId,
    DateTime date,
  ) {
    for (final record in attendance) {
      if (_normalise(
                record.employeeId,
              ) ==
              _normalise(
                employeeId,
              ) &&
          _sameDate(
            record.date,
            date,
          )) {
        return record;
      }
    }

    return null;
  }

  // ==========================================================================
  // SAVE ATTENDANCE
  // ==========================================================================

  Future<AttendanceRecord> saveAttendance({
    required String employeeId,
    required String branchId,
    required DateTime date,
    required String checkIn,
    required String checkOut,
    required String status,
  }) async {
    final normalizedDate = DateTime(
      date.year,
      date.month,
      date.day,
    );

    final actualBranch = getBranch(branchId)?.id ?? branchId.trim();

    final newRecord = AttendanceRecord(
      id: 'ATT-$employeeId-${normalizedDate.year}-${normalizedDate.month}-${normalizedDate.day}',
      employeeId: employeeId.trim(),
      branchId: actualBranch,
      date: normalizedDate,
      checkIn: checkIn.trim().isEmpty ? '-' : checkIn.trim(),
      checkOut: checkOut.trim().isEmpty ? '-' : checkOut.trim(),
      status: status.trim().isEmpty ? 'Present' : status.trim(),
    );

    try {
      await _database.from('attendance').upsert(
            _attendanceToSupabase(
              newRecord,
            ),
          );

      await loadAttendanceFromSupabase();

      return newRecord;
    } catch (_) {
      rethrow;
    }
  }

  // ==========================================================================
  // ADD ATTENDANCE
  // ==========================================================================

  Future<void> addAttendance(
    AttendanceRecord record,
  ) async {
    await saveAttendance(
      employeeId: record.employeeId,
      branchId: record.branchId,
      date: record.date,
      checkIn: record.checkIn,
      checkOut: record.checkOut,
      status: record.status,
    );
  }

  // ==========================================================================
  // DELETE ATTENDANCE
  // ==========================================================================

  Future<String> deleteAttendance(
    String employeeId,
    DateTime date,
  ) async {
    try {
      await _database
          .from('attendance')
          .delete()
          .eq(
            'employee_id',
            employeeId,
          )
          .eq(
            'date',
            _dateOnlyString(date),
          );

      await loadAttendanceFromSupabase();

      return 'Attendance deleted successfully.';
    } catch (_) {
      return 'Failed to delete attendance. Please try again.';
    }
  }

  // ==========================================================================
  // CHECK IN
  // ==========================================================================

  Future<AttendanceRecord> checkInEmployee(
    String employeeId, {
    String? branchId,
  }) async {
    final now = DateTime.now();

    final actualBranchId = branchId ??
        branchIdForEmployee(
          employeeId,
        ) ??
        '';

    final existing = attendanceForDate(
      employeeId,
      now,
    );

    return saveAttendance(
      employeeId: employeeId,
      branchId: actualBranchId,
      date: now,
      checkIn: _formatTime(now),
      checkOut: existing?.checkOut ?? '-',
      status: _isLate(now) ? 'Late' : 'Present',
    );
  }

  // ==========================================================================
  // CHECK OUT
  // ==========================================================================

  Future<AttendanceRecord?> checkOutEmployee(
    String employeeId,
  ) async {
    final now = DateTime.now();

    final existing = attendanceForDate(
      employeeId,
      now,
    );

    if (existing == null) {
      return null;
    }

    return saveAttendance(
      employeeId: employeeId,
      branchId: existing.branchId,
      date: existing.date,
      checkIn: existing.checkIn,
      checkOut: _formatTime(now),
      status: existing.status,
    );
  }

  // ==========================================================================
  // TODAY ATTENDANCE
  // ==========================================================================

  List<AttendanceRecord> branchTodayAttendance(
    String branchId,
  ) {
    final today = DateTime.now();

    return branchAttendance(
      branchId,
    )
        .where(
          (record) => _sameDate(
            record.date,
            today,
          ),
        )
        .toList();
  }

  // ==========================================================================
  // ATTENDANCE SUMMARY
  // ==========================================================================

  int presentCount(
    String branchId,
  ) {
    return branchTodayAttendance(
      branchId,
    )
        .where(
          (record) => record.status.trim().toLowerCase() == 'present',
        )
        .length;
  }

  int lateCount(
    String branchId,
  ) {
    return branchTodayAttendance(
      branchId,
    )
        .where(
          (record) => record.status.trim().toLowerCase() == 'late',
        )
        .length;
  }

  int absentCount(
    String branchId,
  ) {
    return branchTodayAttendance(
      branchId,
    )
        .where(
          (record) => record.status.trim().toLowerCase() == 'absent',
        )
        .length;
  }

  // ==========================================================================
  // CSV HELPERS
  // ==========================================================================

  bool _hasRequiredEmployeeColumns(
    List<String> headers,
  ) {
    final hasId = headers.contains(
          'employeeid',
        ) ||
        headers.contains(
          'employee_id',
        ) ||
        headers.contains(
          'id',
        );

    final hasName = headers.contains(
          'name',
        ) ||
        headers.contains(
          'employee_name',
        ) ||
        headers.contains(
          'employeename',
        );

    final hasBranch = headers.contains(
          'branchid',
        ) ||
        headers.contains(
          'branch_id',
        ) ||
        headers.contains(
          'branch',
        );

    final hasJoiningDate = headers.contains(
          'joiningdate',
        ) ||
        headers.contains(
          'joining_date',
        ) ||
        headers.contains(
          'datejoined',
        ) ||
        headers.contains(
          'date_joined',
        );

    return hasId && hasName && hasBranch && hasJoiningDate;
  }

  String _normaliseHeader(
    String value,
  ) {
    return value
        .replaceFirst(
          RegExp(r'^\uFEFF'),
          '',
        )
        .trim()
        .toLowerCase()
        .replaceAll(
          RegExp(r'[\s_\-]+'),
          '',
        );
  }

  String _csvValue(
    Map<String, String> row,
    List<String> keys,
  ) {
    for (final key in keys) {
      final normalisedKey = _normaliseHeader(key);

      final value = row[normalisedKey];

      if (value != null && value.trim().isNotEmpty) {
        return value.trim();
      }

      final directValue = row[key];

      if (directValue != null && directValue.trim().isNotEmpty) {
        return directValue.trim();
      }
    }

    return '';
  }

  // ==========================================================================
  // CSV LINE PARSER
  // ==========================================================================

  List<String> _parseCsvLine(
    String line,
  ) {
    final values = <String>[];

    final buffer = StringBuffer();

    bool insideQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];

      if (char == '"') {
        if (insideQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          insideQuotes = !insideQuotes;
        }
      } else if (char == ',' && !insideQuotes) {
        values.add(
          buffer.toString().trim(),
        );

        buffer.clear();
      } else {
        buffer.write(char);
      }
    }

    values.add(
      buffer.toString().trim(),
    );

    return values;
  }

  // ==========================================================================
  // DATE PARSER
  // ==========================================================================

  DateTime? _parseDate(
    String value,
  ) {
    final text = value.trim();

    if (text.isEmpty) {
      return null;
    }

    final parsed = DateTime.tryParse(text);

    if (parsed != null) {
      return DateTime(
        parsed.year,
        parsed.month,
        parsed.day,
      );
    }

    final slash = RegExp(
      r'^(\d{1,2})/(\d{1,2})/(\d{4})$',
    ).firstMatch(text);

    if (slash != null) {
      final day = int.tryParse(
        slash.group(1)!,
      );

      final month = int.tryParse(
        slash.group(2)!,
      );

      final year = int.tryParse(
        slash.group(3)!,
      );

      if (day != null && month != null && year != null) {
        final result = DateTime(
          year,
          month,
          day,
        );

        if (result.year == year && result.month == month && result.day == day) {
          return result;
        }
      }
    }

    final dash = RegExp(
      r'^(\d{1,2})-(\d{1,2})-(\d{4})$',
    ).firstMatch(text);

    if (dash != null) {
      final day = int.tryParse(
        dash.group(1)!,
      );

      final month = int.tryParse(
        dash.group(2)!,
      );

      final year = int.tryParse(
        dash.group(3)!,
      );

      if (day != null && month != null && year != null) {
        final result = DateTime(
          year,
          month,
          day,
        );

        if (result.year == year && result.month == month && result.day == day) {
          return result;
        }
      }
    }

    return null;
  }

  // ==========================================================================
  // BOOLEAN PARSER
  // ==========================================================================

  bool _parseBool(
    String value,
  ) {
    final text = value.trim().toLowerCase();

    if (text.isEmpty) {
      return true;
    }

    return text == 'true' ||
        text == '1' ||
        text == 'yes' ||
        text == 'y' ||
        text == 'active';
  }

  // ==========================================================================
  // DATE HELPERS
  // ==========================================================================

  bool _sameDate(
    DateTime a,
    DateTime b,
  ) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool _sameMonth(
    DateTime a,
    DateTime b,
  ) {
    return a.year == b.year && a.month == b.month;
  }

  // ==========================================================================
  // TIME FORMAT
  // ==========================================================================

  String _formatTime(
    DateTime date,
  ) {
    final hour = date.hour == 0
        ? 12
        : date.hour > 12
            ? date.hour - 12
            : date.hour;

    final minute = date.minute.toString().padLeft(
          2,
          '0',
        );

    final suffix = date.hour >= 12 ? 'PM' : 'AM';

    return '$hour:$minute $suffix';
  }

  // ==========================================================================
  // LATE CHECK
  // ==========================================================================

  bool _isLate(
    DateTime date,
  ) {
    final nineAm = DateTime(
      date.year,
      date.month,
      date.day,
      9,
      0,
    );

    return date.isAfter(
      nineAm,
    );
  }

  // ==========================================================================
  // SUPABASE DATE
  // ==========================================================================

  DateTime? _supabaseDate(
    dynamic value,
  ) {
    if (value == null) {
      return null;
    }

    if (value is DateTime) {
      return value;
    }

    return DateTime.tryParse(
      value.toString(),
    );
  }

  // ==========================================================================
  // REQUIRED DATE
  // ==========================================================================

  DateTime _requiredDate(
    DateTime? value, {
    DateTime? fallback,
  }) {
    return value ?? fallback ?? DateTime.now();
  }

  // ==========================================================================
  // SUPABASE BOOLEAN
  // ==========================================================================

  bool _supabaseBool(
    dynamic value,
  ) {
    if (value == null) {
      return true;
    }

    if (value is bool) {
      return value;
    }

    final text = value.toString().trim().toLowerCase();

    return text == 'true' || text == '1' || text == 'yes' || text == 'active';
  }

  // ==========================================================================
  // DOUBLE VALUE
  // ==========================================================================

  double _doubleValue(
    dynamic value,
  ) {
    if (value == null) {
      return 0;
    }

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(
          value.toString(),
        ) ??
        0;
  }

  // ==========================================================================
  // DATE STRING
  // ==========================================================================

  String _dateOnlyString(
    DateTime date,
  ) {
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  // ==========================================================================
  // EMPLOYEE -> SUPABASE
  // ==========================================================================

  Map<String, dynamic> _employeeToSupabase(
    Employee employee,
  ) {
    final joiningDate = _requiredDate(
      employee.joiningDate,
    );

    return {
      'employee_id': employee.employeeId,
      'name': employee.name,
      'designation': employee.designation,
      'department': employee.department,
      'email': employee.email,
      'photo_url': employee.photoUrl,
      'new_ic_no': employee.newIcNo,
      'bank_code': employee.bankCode,
      'bank_account': employee.bankAccount,
      'salary_transfer_method': employee.salaryTransferMethod.isEmpty
          ? null
          : employee.salaryTransferMethod,
      'epf_no': employee.epfNo,
      'socso_no': employee.socsoNo,
      'phone': employee.phone,
      'address': employee.address,
      'joining_date': _dateOnlyString(
        joiningDate,
      ),
      'birthday': employee.birthday == null
          ? null
          : _dateOnlyString(employee.birthday!),
      'is_active': employee.isActive,
      'employment_status': employee.employmentStatus,
      'is_management_staff': employee.isManagementStaff,
      'is_temp_staff': employee.isTempStaff,
      'is_support_staff': employee.isSupportStaff,
      'is_other_staff': employee.isOtherStaff,
      'branch_id': employee.branchId,
    };
  }

  // ==========================================================================
  // PAYROLL -> SUPABASE
  // ==========================================================================

  Map<String, dynamic> _payrollToSupabase(
    PayrollRecord record,
  ) {
    final createdAt = _requiredDate(
      record.createdAt,
    );

    final updatedAt = _requiredDate(
      record.updatedAt,
    );

    return {
      'id': record.id,
      'employee_id': record.employeeId,
      'period': _dateOnlyString(
        record.period,
      ),
      'basic_salary': record.basicSalary,
      'elaun_kedatangan': record.elaunKedatangan,
      'elaun_perkhidmatan': record.elaunPerkhidmatan,
      'elaun_kerajinan': record.elaunKerajinan,
      'elaun_makanan': record.elaunMakanan,
      'overtime': record.overtime,
      'bonus': record.bonus,
      'commission': record.commission,
      'other_earnings': record.otherEarnings,
      'cuti_umum': record.cutiUmum,
      'late_deduction': record.lateDeduction,
      'unpaid_deduction': record.unpaidLeave,
      'epf_employee': record.epfEmployee,
      'socso_employee': record.socsoEmployee,
      'eis_employee': record.eisEmployee,
      'pcb': record.pcb,
      'zakat': record.zakat,
      'advance': record.advanceDeduction,
      'epf_employer': record.epfEmployer,
      'socso_employer': record.socsoEmployer,
      'eis_employer': record.eisEmployer,
      'new_ic_no': record.newIcNo,
      'bank_code': record.bankCode,
      'bank_account': record.bankAccount,
      'is_published': record.isPublished,
      'published_at': record.publishedAt?.toIso8601String(),
      'published_by': record.publishedBy.isEmpty ? null : record.publishedBy,
      'remarks': record.remarks,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  // ==========================================================================
  // ATTENDANCE -> SUPABASE
  // ==========================================================================

  Map<String, dynamic> _attendanceToSupabase(
    AttendanceRecord record,
  ) {
    return {
      'id': record.id,
      'employee_id': record.employeeId,
      'branch_id': record.branchId,
      'date': _dateOnlyString(
        record.date,
      ),
      'check_in': record.checkIn,
      'check_out': record.checkOut,
      'status': record.status,
    };
  }
}
