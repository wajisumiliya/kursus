import '../services/app_service.dart';
// lib/screens/supabase_service.dart

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:postgrest/postgrest.dart';
import '../services/neon_api.dart';
import '../widgets/employee_photo.dart' show invalidateEmployeePhoto;

class SupabaseService {
  // Diagnostics are debug-only and must not include payroll or identity data.
  static void _debugLog(String message) {
    if (!kDebugMode) return;

    final normalized = message.trim();
    final upper = normalized.toUpperCase();
    final containsSensitivePayload = normalized.startsWith('URL:') ||
        normalized.startsWith('#') ||
        upper.contains('EXCEPTION') ||
        upper.contains('STACKTRACE') ||
        upper.contains('POSTGREST') ||
        upper.contains('AUTHRETRYABLE') ||
        upper.contains('SOCKETEXCEPTION') ||
        upper.contains('CLIENTEXCEPTION') ||
        RegExp(r'ERROR:\\s+\\S').hasMatch(upper);

    if (containsSensitivePayload) return;
    debugPrint(normalized);
  }

  static Future<List<Map<String, dynamic>>> getMonthlyRosters({
    required String branchId,
    required int year,
    required int month,
    String? employeeId,
  }) async {
    var query = database
        .from('monthly_rosters')
        .select()
        .eq('branch_id', branchId)
        .eq('roster_year', year)
        .eq('roster_month', month);
    if (employeeId != null) query = query.eq('employee_id', employeeId);
    final response = await query.order('employee_id').order('week_number');
    return _mapList(response);
  }

  static Future<void> saveMonthlyRoster(Map<String, dynamic> roster) async {
    await database.from('monthly_rosters').upsert(roster,
        onConflict:
            'branch_id,employee_id,roster_year,roster_month,week_number');
  }

  static Future<List<Map<String, dynamic>>> getDailyRosters({
    required String branchId,
    required String employeeId,
    required DateTime start,
    required DateTime end,
  }) async {
    final response = await database
        .from('daily_rosters')
        .select()
        .eq('branch_id', branchId)
        .eq('employee_id', employeeId)
        .gte('roster_date', _dateOnlyText(start))
        .lt('roster_date', _dateOnlyText(end))
        .order('roster_date');
    return _mapList(response);
  }

  static Future<void> saveDailyRosters(
    List<Map<String, dynamic>> rosters,
  ) async {
    if (rosters.isEmpty) return;
    await database.from('daily_rosters').upsert(
          rosters,
          onConflict: 'branch_id,employee_id,roster_date',
        );
  }
  // ============================================================
  // SUPABASE CONFIGURATION
  // ============================================================

  // Retain this class name for existing screens. Every query now goes to the
  // authenticated Node/Neon backend; there is no legacy endpoint fallback.
  static final PostgrestClient database = NeonApi.createDatabaseClient();

  static bool get usesNeonDatabase => true;

  static void setDatabaseSession({
    required String? accessToken,
    required String? dataAccessToken,
  }) {
    NeonApi.setAccessToken(accessToken);
    database.setAuth(accessToken);
  }

  static void setDatabaseAuth(String? token) {
    NeonApi.setAccessToken(token);
    database.setAuth(token);
  }

  static Future<void> initialize() async {}

  static Future<String> uploadEmployeePhoto({
    required String employeeId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    await NeonApi.photoRequest(
      employeeId,
      method: 'PUT',
      bytes: bytes,
      contentType: contentType,
    );
    invalidateEmployeePhoto(employeeId);
    return 'neon-photo/$employeeId';
  }

  static Future<void> removeEmployeePhoto(String employeeId) async {
    await NeonApi.photoRequest(employeeId, method: 'DELETE');
    invalidateEmployeePhoto(employeeId);
  }

  static Future<String?> startBranchActivity({
    required String branchId,
    required String action,
    String? employeeId,
    String? employeeName,
    Map<String, dynamic>? details,
  }) async {
    try {
      final response = await database
          .from('branch_activity_logs')
          .insert({
            'branch_id': branchId.trim(),
            'action': action.trim(),
            'employee_id': employeeId?.trim(),
            'employee_name': employeeName?.trim(),
            'opened_at': DateTime.now().toUtc().toIso8601String(),
            'details': details ?? <String, dynamic>{},
          })
          .select('id')
          .single();

      return response['id']?.toString();
    } catch (e) {
      _debugLog('START BRANCH ACTIVITY ERROR');
      return null;
    }
  }

  static Future<void> closeBranchActivity(String? activityId) async {
    if (activityId == null || activityId.trim().isEmpty) return;

    try {
      await database
          .from('branch_activity_logs')
          .update({'closed_at': DateTime.now().toUtc().toIso8601String()}).eq(
              'id', activityId);
    } catch (e) {
      _debugLog('CLOSE BRANCH ACTIVITY ERROR');
    }
  }

  static Future<List<Map<String, dynamic>>> getBranchActivityLogs({
    String? branchId,
    DateTime? date,
    int limit = 500,
  }) async {
    try {
      String? start;
      String? end;
      if (date != null) {
        start =
            DateTime(date.year, date.month, date.day).toUtc().toIso8601String();
        end = DateTime(date.year, date.month, date.day + 1)
            .toUtc()
            .toIso8601String();
      }

      final response =
          await database.rpc('admin_branch_activity_logs', params: {
        'p_branch_id': branchId?.trim(),
        'p_start': start,
        'p_end': end,
        'p_limit': limit,
      });
      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET BRANCH ACTIVITY LOGS ERROR');
      rethrow;
    }
  }

  // ============================================================
  // AUTH
  // ============================================================

  // ============================================================
  // CONNECTION TEST
  // ============================================================

  static Future<bool> testConnection() async {
    try {
      await database.from('employees').select('employee_id').limit(1);

      _debugLog('SUPABASE CONNECTION: OK');
      return true;
    } catch (e, stackTrace) {
      _debugLog('SUPABASE CONNECTION ERROR');
      return false;
    }
  }

  static Future<bool> testEmployeesTable() async {
    try {
      await database.from('employees').select('employee_id').limit(1);

      _debugLog('EMPLOYEES TABLE OK');
      return true;
    } catch (e, stackTrace) {
      _debugLog('EMPLOYEES TABLE ERROR');
      return false;
    }
  }

  static Future<bool> testPayrollTable() async {
    try {
      await database.from('payroll').select('id').limit(1);

      _debugLog('PAYROLL TABLE OK');
      return true;
    } catch (e, stackTrace) {
      _debugLog('PAYROLL TABLE ERROR');
      return false;
    }
  }

  // ============================================================
  // NORMALIZATION
  // ============================================================

  static List<Map<String, dynamic>> _mapList(dynamic response) {
    if (response == null || response is! List) {
      return <Map<String, dynamic>>[];
    }

    return response
        .map<Map<String, dynamic>>(
          (item) => Map<String, dynamic>.from(item as Map),
        )
        .toList();
  }

  static Map<String, dynamic> _map(dynamic response) {
    return Map<String, dynamic>.from(response as Map);
  }

  // ============================================================
  // DATE
  // ============================================================

  static String _dateOnlyText(DateTime date) {
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  // ============================================================
  // BRANCH NORMALIZATION
  // ============================================================

  static String _normaliseBranchValue(String value) {
    final normalized = value
        .toLowerCase()
        .replaceAll('branch', '')
        .replaceAll(RegExp(r'[^a-z0-9]'), '')
        .trim();

    const branchLoginAliases = <String, String>{};

    return branchLoginAliases[normalized] ?? normalized;
  }

  // ============================================================
  // EMPLOYEES
  // ============================================================

  static Future<List<Map<String, dynamic>>> getEmployees() async {
    try {
      final response = await database
          .from('employees')
          .select()
          .order('name', ascending: true);

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET EMPLOYEES ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getActiveEmployees() async {
    try {
      final response = await database
          .from('employees')
          .select()
          .eq('is_active', true)
          .neq('employment_status', 'vacation')
          .order('name', ascending: true);

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET ACTIVE EMPLOYEES ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getInactiveEmployees() async {
    try {
      final response = await database
          .from('employees')
          .select()
          .eq('is_active', false)
          .order('name', ascending: true);

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET INACTIVE EMPLOYEES ERROR');
      rethrow;
    }
  }

  static Future<Map<String, dynamic>?> getEmployee(
    dynamic employeeId,
  ) async {
    try {
      final response = await database
          .from('employees')
          .select()
          .eq('employee_id', employeeId.toString())
          .maybeSingle();

      if (response == null) {
        return null;
      }

      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('GET EMPLOYEE ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getEmployeesByBranch(
    String? branchId, {
    Iterable<String?> aliases = const [],
    bool? frnOnly,
    bool activeOnly = false,
  }) async {
    try {
      final wanted = <String>{
        if (branchId != null && branchId.trim().isNotEmpty)
          _normaliseBranchValue(branchId),
        ...aliases
            .whereType<String>()
            .where((v) => v.trim().isNotEmpty)
            .map(_normaliseBranchValue),
      }..remove('');

      // Attendance employee lists must use the authenticated Neon backend.
      // Supabase PostgREST may be unavailable after the database cutover.
      final response = await AppService.instance.fetchEmployeeRowsFromNeon();
      return response.where((employee) {
        if (activeOnly) {
          if (employee['is_active'] != true ||
              employee['employment_status']?.toString().toLowerCase() ==
                  'vacation') {
            return false;
          }
        }
        final management = employee['is_management_staff'];
        if (management == true ||
            management?.toString().toLowerCase() == 'true') {
          return false;
        }
        final temporary = employee['is_temp_staff'];
        if (temporary == true ||
            temporary?.toString().toLowerCase() == 'true') {
          return false;
        }
        final support = employee['is_support_staff'];
        if (support == true || support?.toString().toLowerCase() == 'true') {
          return false;
        }
        final isFrn =
            employee['address']?.toString().toUpperCase().contains('FRN') ==
                true;
        if (frnOnly == true && !isFrn) return false;
        if (frnOnly == false && isFrn) return false;

        final values = <dynamic>[
          employee['branch_id'],
          employee['branch_name'],
          employee['branch'],
          employee['branchName'],
          employee['payroll_branch_id'],
        ];

        if (wanted.isEmpty) return true;
        return values.any((value) {
          final actual = _normaliseBranchValue(
            value?.toString() ?? '',
          );

          if (actual.isEmpty) {
            return false;
          }

          return wanted.any(
            (target) =>
                actual == target ||
                actual.contains(target) ||
                target.contains(actual),
          );
        });
      }).toList();
    } catch (e, stackTrace) {
      _debugLog('GET EMPLOYEES BY BRANCH ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getActiveEmployeesByBranch(
    String? branchId,
  ) async {
    try {
      if (branchId == null || branchId.trim().isEmpty) {
        return await getActiveEmployees();
      }

      final response = await database
          .from('employees')
          .select()
          .eq('branch_id', branchId.trim())
          .eq('is_active', true)
          .neq('employment_status', 'vacation')
          .neq('is_management_staff', true)
          .neq('is_temp_staff', true)
          .neq('is_support_staff', true)
          .order('name', ascending: true);

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET ACTIVE BRANCH EMPLOYEES ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getEmployeesByDepartment(
    String department,
  ) async {
    try {
      final response = await database
          .from('employees')
          .select()
          .eq('department', department.trim())
          .order('name', ascending: true);

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET EMPLOYEES BY DEPARTMENT ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getActiveEmployeesByDepartment(
    String department,
  ) async {
    try {
      final response = await database
          .from('employees')
          .select()
          .eq('department', department.trim())
          .eq('is_active', true)
          .neq('employment_status', 'vacation')
          .order('name', ascending: true);

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET ACTIVE DEPARTMENT EMPLOYEES ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getEmployeesByBranchAndDepartment({
    String? branchId,
    String? department,
    bool? activeOnly,
  }) async {
    try {
      var query = database.from('employees').select();

      if (branchId != null && branchId.trim().isNotEmpty) {
        query = query.eq('branch_id', branchId.trim());
      }

      if (department != null && department.trim().isNotEmpty) {
        query = query.eq('department', department.trim());
      }

      if (activeOnly == true) {
        query =
            query.eq('is_active', true).neq('employment_status', 'vacation');
      }

      final response = await query.order(
        'name',
        ascending: true,
      );

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET BRANCH/DEPARTMENT EMPLOYEES ERROR');
      rethrow;
    }
  }

  // ============================================================
  // NEW JOINERS
  // ============================================================

  static Future<List<Map<String, dynamic>>> getNewJoiners({
    String? branchId,
  }) async {
    try {
      final now = DateTime.now();

      final sixMonthsAgo = DateTime(
        now.year,
        now.month - 6,
        now.day,
      );

      var query = database
          .from('employees')
          .select()
          .gte('joining_date', _dateOnlyText(sixMonthsAgo))
          .lte('joining_date', _dateOnlyText(now));

      if (branchId != null && branchId.trim().isNotEmpty) {
        query = query.eq('branch_id', branchId.trim());
      }

      final response = await query.order(
        'joining_date',
        ascending: false,
      );

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET NEW JOINERS ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getActiveNewJoiners({
    String? branchId,
  }) async {
    try {
      final now = DateTime.now();

      final sixMonthsAgo = DateTime(
        now.year,
        now.month - 6,
        now.day,
      );

      var query = database
          .from('employees')
          .select()
          .eq('is_active', true)
          .gte('joining_date', _dateOnlyText(sixMonthsAgo))
          .lte('joining_date', _dateOnlyText(now));

      if (branchId != null && branchId.trim().isNotEmpty) {
        query = query.eq('branch_id', branchId.trim());
      }

      final response = await query.order(
        'joining_date',
        ascending: false,
      );

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET ACTIVE NEW JOINERS ERROR');
      rethrow;
    }
  }

  // ============================================================
  // EMPLOYEE COUNTS
  // ============================================================

  static Future<int> getTotalEmployeeCount({
    String? branchId,
  }) async {
    try {
      var query = database.from('employees').select('employee_id');

      if (branchId != null && branchId.trim().isNotEmpty) {
        query = query.eq('branch_id', branchId.trim());
      }

      final response = await query;

      return (response as List).length;
    } catch (e, stackTrace) {
      _debugLog('TOTAL EMPLOYEE COUNT ERROR');
      rethrow;
    }
  }

  static Future<int> getActiveEmployeeCount({
    String? branchId,
  }) async {
    try {
      var query = database
          .from('employees')
          .select('employee_id')
          .eq('is_active', true);

      if (branchId != null && branchId.trim().isNotEmpty) {
        query = query.eq('branch_id', branchId.trim());
      }

      final response = await query;

      return (response as List).length;
    } catch (e, stackTrace) {
      _debugLog('ACTIVE EMPLOYEE COUNT ERROR');
      rethrow;
    }
  }

  static Future<int> getNewJoinerCount({
    String? branchId,
  }) async {
    final employees = await getNewJoiners(
      branchId: branchId,
    );

    return employees.length;
  }

  // ============================================================
  // DEPARTMENTS
  // ============================================================

  static Future<List<String>> getDepartments({
    String? branchId,
  }) async {
    try {
      var query = database.from('employees').select('department');

      if (branchId != null && branchId.trim().isNotEmpty) {
        query = query.eq('branch_id', branchId.trim());
      }

      final response = await query;

      final values = <String>{};

      for (final item in response as List) {
        final map = Map<String, dynamic>.from(item as Map);
        final value = map['department']?.toString().trim();

        if (value != null && value.isNotEmpty) {
          values.add(value);
        }
      }

      final departments = values.toList()..sort();

      return departments;
    } catch (e, stackTrace) {
      _debugLog('GET DEPARTMENTS ERROR');
      rethrow;
    }
  }

  // ============================================================
  // BRANCHES
  // ============================================================

  static Future<List<Map<String, dynamic>>> getBranches() async {
    return AppService.instance.loadNeonBranches();
  }

  static Future<List<Map<String, dynamic>>> getAllBranches() async {
    try {
      final response = await database.from('employees').select();

      final seen = <String>{};
      final result = <Map<String, dynamic>>[];

      for (final row in _mapList(response)) {
        for (final key in [
          'branch_id',
          'branch',
          'branch_name',
          'branchName',
        ]) {
          final value = row[key]?.toString().trim();

          if (value != null &&
              value.isNotEmpty &&
              seen.add(value.toLowerCase())) {
            result.add({
              'value': value,
            });
          }
        }
      }

      result.sort(
        (a, b) => a['value'].toString().toLowerCase().compareTo(
              b['value'].toString().toLowerCase(),
            ),
      );

      return result;
    } catch (e, stackTrace) {
      _debugLog('GET ALL BRANCHES ERROR');
      rethrow;
    }
  }

  // ============================================================
  // ADD EMPLOYEE
  // ============================================================

  static Future<Map<String, dynamic>> addEmployee(
    Map<String, dynamic> employee,
  ) async {
    try {
      final response =
          await database.from('employees').insert(employee).select().single();

      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('ADD EMPLOYEE ERROR');
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> addEmployeeForBranch({
    required String branchId,
    required Map<String, dynamic> employee,
  }) async {
    final payload = Map<String, dynamic>.from(employee)
      ..['branch_id'] = branchId.trim();
    return addEmployee(payload);
  }

  static Future<Map<String, dynamic>> submitEmployeeRequest({
    required String branchId,
    required Map<String, dynamic> employee,
  }) async {
    try {
      final payload = Map<String, dynamic>.from(employee)
        ..remove('employee_id')
        ..remove('is_active')
        ..['branch_id'] = branchId.trim()
        ..['status'] = 'PENDING';
      final response = await database
          .from('employee_requests')
          .insert(payload)
          .select()
          .single();
      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('SUBMIT EMPLOYEE REQUEST ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getEmployeeRequests({
    String? status,
  }) async {
    try {
      var query = database.from('employee_requests').select();
      if (status != null && status.trim().isNotEmpty) {
        query = query.eq('status', status.trim().toUpperCase());
      }
      final response = await query.order('requested_at', ascending: false);
      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET EMPLOYEE REQUESTS ERROR');
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> updateEmployeeRequest({
    required String requestId,
    required Map<String, dynamic> changes,
  }) async {
    final response = await database
        .from('employee_requests')
        .update(changes)
        .eq('id', requestId)
        .eq('status', 'PENDING')
        .select()
        .single();
    return _map(response);
  }

  static Future<Map<String, dynamic>> approveEmployeeRequest({
    required String requestId,
    required String employeeId,
  }) async {
    try {
      final response = await database.rpc(
        'approve_employee_request',
        params: {
          'request_id': requestId,
          'new_employee_id': employeeId.trim().toUpperCase(),
        },
      );
      if (response is List && response.isNotEmpty) {
        return _map(response.first);
      }
      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('APPROVE EMPLOYEE REQUEST ERROR');
      rethrow;
    }
  }

  static Future<void> rejectEmployeeRequest({
    required String requestId,
    String? note,
  }) async {
    try {
      await database
          .from('employee_requests')
          .update({
            'status': 'REJECTED',
            'admin_note': note?.trim(),
            'reviewed_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', requestId)
          .eq('status', 'PENDING');
    } catch (e, stackTrace) {
      _debugLog('REJECT EMPLOYEE REQUEST ERROR');
      rethrow;
    }
  }

  // ============================================================
  // UPDATE EMPLOYEE
  // ============================================================

  static Future<Map<String, dynamic>> updateEmployee(
    dynamic employeeId,
    Map<String, dynamic> employee,
  ) async {
    try {
      final response = await database
          .from('employees')
          .update(employee)
          .eq('employee_id', employeeId.toString())
          .select()
          .single();

      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('UPDATE EMPLOYEE ERROR');
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> transferStaff({
    required String employeeId,
    required String toBranchId,
    required DateTime effectiveDate,
    String? reason,
  }) async {
    final response = await database.rpc('transfer_staff', params: {
      'p_employee_id': employeeId.trim(),
      'p_to_branch_id': toBranchId.trim(),
      'p_effective_date': effectiveDate.toIso8601String().split('T').first,
      'p_reason': reason?.trim(),
    });
    return _map(response);
  }

  static Future<List<Map<String, dynamic>>> getStaffTransferHistory(
      String employeeId) async {
    final response = await database
        .from('staff_transfer_history')
        .select()
        .eq('employee_id', employeeId.trim())
        .order('transferred_at', ascending: false);
    return _mapList(response);
  }

  static Future<Map<String, dynamic>> updateEmployeeForBranch({
    required String employeeId,
    required String branchId,
    required Map<String, dynamic> changes,
  }) async {
    try {
      final response = await database
          .from('employees')
          .update(changes)
          .eq('employee_id', employeeId.trim())
          .eq('branch_id', branchId.trim())
          .select()
          .maybeSingle();

      if (response == null) {
        throw Exception('Employee does not belong to this branch.');
      }
      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('BRANCH UPDATE EMPLOYEE ERROR');
      rethrow;
    }
  }

  // ============================================================
  // UPDATE EMPLOYEE STATUS
  // ============================================================

  static Future<void> updateEmployeeStatus({
    required dynamic employeeId,
    required bool isActive,
  }) async {
    try {
      await database
          .from('employees')
          .update({
            'is_active': isActive,
          })
          .eq(
            'employee_id',
            employeeId.toString(),
          )
          .select('employee_id');
    } catch (e, stackTrace) {
      _debugLog('UPDATE EMPLOYEE STATUS ERROR');
      rethrow;
    }
  }

  // ============================================================
  // DELETE EMPLOYEE
  // ============================================================

  static Future<void> deleteEmployee(
    dynamic employeeId,
  ) async {
    try {
      await database.from('employees').delete().eq(
            'employee_id',
            employeeId.toString(),
          );
    } catch (e, stackTrace) {
      _debugLog('DELETE EMPLOYEE ERROR');
      rethrow;
    }
  }

  // ============================================================
  // PAYROLL
  // ============================================================

  static Future<List<Map<String, dynamic>>> getPayroll() async {
    try {
      const pageSize = 1000;
      final payrollRows = <Map<String, dynamic>>[];
      var offset = 0;

      while (true) {
        final response = await database
            .from('payroll')
            .select()
            .order('period', ascending: false)
            .order('employee_id', ascending: true)
            .range(offset, offset + pageSize - 1);
        final page = _mapList(response);
        payrollRows.addAll(page);

        if (page.length < pageSize) break;
        offset += pageSize;
      }

      return payrollRows;
    } catch (e, stackTrace) {
      _debugLog('GET PAYROLL ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getPayrollForYear(int year) async {
    try {
      const pageSize = 1000;
      final payrollRows = <Map<String, dynamic>>[];
      final start = '${year.toString().padLeft(4, '0')}-01-01';
      final end = '${(year + 1).toString().padLeft(4, '0')}-01-01';
      var offset = 0;

      while (true) {
        final response = await database
            .from('payroll')
            .select()
            .gte('period', start)
            .lt('period', end)
            .order('period', ascending: true)
            .order('employee_id', ascending: true)
            .range(offset, offset + pageSize - 1);
        final page = _mapList(response);
        payrollRows.addAll(page);

        if (page.length < pageSize) break;
        offset += pageSize;
      }

      return payrollRows;
    } catch (e, stackTrace) {
      _debugLog('GET YEARLY PAYROLL ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getPayrollForMonth(
    DateTime month,
  ) async {
    try {
      final start = DateTime(month.year, month.month, 1);
      final end = DateTime(month.year, month.month + 1, 1);
      String dateText(DateTime value) =>
          '${value.year.toString().padLeft(4, '0')}-'
          '${value.month.toString().padLeft(2, '0')}-'
          '${value.day.toString().padLeft(2, '0')}';
      final response = await database
          .from('payroll')
          .select()
          .gte('period', dateText(start))
          .lt('period', dateText(end))
          .order('employee_id', ascending: true);
      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET MONTHLY PAYROLL ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getPayrollByEmployee(
    dynamic employeeId,
  ) async {
    try {
      final response = await database
          .from('payroll')
          .select()
          .eq(
            'employee_id',
            employeeId.toString(),
          )
          .order(
            'period',
            ascending: false,
          );

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET EMPLOYEE PAYROLL ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getPayrollByBranch(
    String? branchId,
  ) async {
    try {
      if (branchId == null || branchId.trim().isEmpty) {
        return await getPayroll();
      }

      final employees = await getEmployeesByBranch(branchId);

      final employeeIds = employees
          .map((e) => e['employee_id']?.toString())
          .whereType<String>()
          .toSet();

      if (employeeIds.isEmpty) {
        return <Map<String, dynamic>>[];
      }

      final payroll = await getPayroll();

      return payroll.where((record) {
        final employeeId = record['employee_id']?.toString();

        return employeeId != null && employeeIds.contains(employeeId);
      }).toList();
    } catch (e, stackTrace) {
      _debugLog('GET PAYROLL BY BRANCH ERROR');
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> addPayroll(
    Map<String, dynamic> payroll,
  ) async {
    try {
      final response =
          await database.from('payroll').insert(payroll).select().single();

      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('ADD PAYROLL ERROR');
      rethrow;
    }
  }

  static Future<Map<String, dynamic>> updatePayroll(
    dynamic payrollId,
    Map<String, dynamic> payroll,
  ) async {
    try {
      final response = await database
          .from('payroll')
          .update(payroll)
          .eq(
            'id',
            payrollId.toString(),
          )
          .select()
          .single();

      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('UPDATE PAYROLL ERROR');
      rethrow;
    }
  }

  static Future<void> deletePayroll(
    dynamic payrollId,
  ) async {
    try {
      await database.from('payroll').delete().eq(
            'id',
            payrollId.toString(),
          );
    } catch (e, stackTrace) {
      _debugLog('DELETE PAYROLL ERROR');
      rethrow;
    }
  }

  // ============================================================
  // ATTENDANCE - ALL
  // ============================================================

  static Future<List<Map<String, dynamic>>> getAttendance() async {
    try {
      final response = await database.from('attendance').select().order(
            'attendance_date',
            ascending: false,
          );

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET ATTENDANCE ERROR');
      rethrow;
    }
  }

  // ============================================================
  // ATTENDANCE BY BRANCH
  // ============================================================

  static Future<List<Map<String, dynamic>>> getAttendanceByBranch(
    String? branchId,
  ) async {
    try {
      if (branchId == null || branchId.trim().isEmpty) {
        return await getAttendance();
      }

      final response = await database
          .from('attendance')
          .select()
          .eq(
            'branch_id',
            branchId.trim(),
          )
          .order(
            'attendance_date',
            ascending: false,
          );

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET BRANCH ATTENDANCE ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getAttendanceByBranchMonth({
    required String branchId,
    required int year,
    required int month,
  }) async {
    return AppService.instance.loadNeonAttendance(
      branchId: branchId,
      year: year,
      month: month,
    );
  }

  /// Returns every attendance submission row for the selected employees/month.
  ///
  /// Payroll readiness can exceed the Data API's per-request row limit, so the
  /// result is fetched in stable pages instead of relying on one truncated
  /// response.
  static Future<List<Map<String, dynamic>>>
      getAttendanceSubmissionsForEmployeesMonth({
    required Iterable<String> employeeIds,
    required DateTime month,
  }) async {
    final ids = employeeIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (ids.isEmpty) return <Map<String, dynamic>>[];

    final response = await AppService.instance.loadNeonAttendance(
      year: month.year,
      month: month.month,
    );
    final allowed = ids.toSet();
    return response
        .where((row) => allowed.contains(row['employee_id']?.toString().trim()))
        .map((row) => <String, dynamic>{
              'employee_id': row['employee_id'],
              'attendance_date': row['attendance_date'],
              'is_submitted': row['is_submitted'],
            })
        .toList();
  }

  static Future<List<Map<String, dynamic>>> getAttendanceByBranchDate({
    required String branchId,
    required DateTime date,
  }) async {
    return AppService.instance.loadNeonAttendance(
      branchId: branchId,
      date: _dateOnlyText(date),
    );
  }

  static Future<List<Map<String, dynamic>>> getPendingOtRequests() async {
    try {
      final response = await database
          .from('overtime_requests')
          .select()
          .order('submitted_at', ascending: false);
      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET OT REQUESTS ERROR');
      rethrow;
    }
  }

  static Future<void> reviewOtRequest({
    required String requestId,
    required bool approve,
    int? approvedOtMinutes,
  }) async {
    try {
      final updated = await database
          .from('overtime_requests')
          .update({
            'status': approve ? 'approved' : 'rejected',
            'approved_minutes': approve ? approvedOtMinutes : null,
            'reviewed_at': DateTime.now().toUtc().toIso8601String(),
            'reviewed_by': null,
            'admin_approved_at':
                approve ? DateTime.now().toUtc().toIso8601String() : null,
            'admin_approved_by': approve ? null : null,
          })
          .eq('id', requestId)
          .select('id,status,approved_minutes');
      if (updated.isEmpty) {
        throw StateError(
          'The selected OT request was not updated. Refresh and try again.',
        );
      }
    } catch (e, stackTrace) {
      _debugLog('REVIEW OT REQUEST ERROR');
      rethrow;
    }
  }

  static Future<List<Map<String, dynamic>>> getBranchOtRequests(
      String branchId) async {
    final rows = await AppService.instance.fetchOtRequestsFromNeon();
    return rows
        .where((row) =>
            row['branch_id']?.toString().trim().toUpperCase() ==
            branchId.trim().toUpperCase())
        .toList();
  }

  static Future<void> reviewBranchOtRequest({
    required String requestId,
    required bool approve,
    String? approvedByName,
  }) async {
    await AppService.instance.reviewBranchOtOnNeon(
      requestId: requestId,
      approve: approve,
      approvedByName: approvedByName,
    );
  }

  static Future<List<Map<String, dynamic>>> getEmployeeOtRequests(
      String employeeId) async {
    final rows = await AppService.instance.fetchOtRequestsFromNeon();
    return rows
        .where((row) =>
            row['employee_id']?.toString().trim().toUpperCase() ==
            employeeId.trim().toUpperCase())
        .toList();
  }

  static Future<void> submitOtRequest(Map<String, dynamic> request) async {
    await database.from('overtime_requests').insert(request);
  }

  static Future<void> submitLeaveRequest(Map<String, dynamic> request) async {
    await database.from('leave_requests').insert(request);
  }

  static Future<List<Map<String, dynamic>>> getEmployeeLeaveRequests(
      String employeeId) async {
    final rows = await AppService.instance.fetchLeaveRequestsFromNeon();
    return rows
        .where((row) =>
            row['employee_id']?.toString().trim().toUpperCase() ==
            employeeId.trim().toUpperCase())
        .toList();
  }

  static Future<List<Map<String, dynamic>>> getBranchLeaveRequests(
      String branchId) async {
    final rows = await AppService.instance.fetchLeaveRequestsFromNeon();
    return rows
        .where((row) =>
            row['branch_id']?.toString().trim().toUpperCase() ==
            branchId.trim().toUpperCase())
        .toList();
  }

  static Future<List<Map<String, dynamic>>> getAllLeaveRequests() async {
    return AppService.instance.fetchLeaveRequestsFromNeon();
  }

  static Future<void> reviewBranchLeaveRequest({
    required String requestId,
    required bool approve,
    required String approverName,
    String? remarks,
  }) async {
    await AppService.instance.reviewLeaveRequestOnNeon(
      requestId: requestId,
      approve: approve,
      approverName: approverName,
      remarks: remarks ?? '',
    );
  }

  static Future<void> reviewAdminLeaveRequest({
    required String requestId,
    required bool approve,
    String? remarks,
  }) async {
    await AppService.instance.reviewLeaveRequestOnNeon(
      requestId: requestId,
      approve: approve,
      remarks: remarks ?? '',
    );
  }

  static Future<List<Map<String, dynamic>>> getEmployeeNotifications(
      String employeeId) async {
    final notifications = _mapList(await database
        .from('app_notifications')
        .select()
        .eq('audience', 'employee')
        .eq('employee_id', employeeId.trim())
        .order('created_at', ascending: false)
        .limit(50));
    final reads = _mapList(await database
        .from('notification_reads')
        .select('notification_id')
        .eq('employee_id', employeeId.trim()));
    final readIds =
        reads.map((row) => row['notification_id']?.toString()).toSet();
    return notifications
        .map((row) =>
            {...row, 'is_read': readIds.contains(row['id']?.toString())})
        .toList();
  }

  static Future<void> markEmployeeNotificationRead({
    required String notificationId,
    required String employeeId,
  }) async {
    await database.from('notification_reads').upsert({
      'notification_id': notificationId,
      'employee_id': employeeId.trim(),
    }, onConflict: 'notification_id,employee_id');
  }

  static Future<List<Map<String, dynamic>>> getDailyReports({
    String? branchId,
    DateTime? reportDate,
  }) async {
    var query = database.from('daily_reports').select();
    if (branchId != null && branchId.trim().isNotEmpty) {
      query = query.ilike('branch_id', branchId.trim());
    }
    if (reportDate != null) {
      query =
          query.eq('report_date', DateFormat('yyyy-MM-dd').format(reportDate));
    }
    return _mapList(await query.order('report_date', ascending: false));
  }

  static Future<void> submitDailyReport(Map<String, dynamic> report) async {
    await AppService.instance.submitDailyReportToNeon(report);
  }

  static Future<Map<String, dynamic>> verifyDailyReportPin(String pin) {
    return AppService.instance.verifyDailyReportPinOnNeon(pin);
  }

  static Future<void> changeDailyReportPin({
    required String currentPin,
    required String newPin,
  }) {
    return AppService.instance.changeDailyReportPinOnNeon(
      currentPin: currentPin,
      newPin: newPin,
    );
  }

  static Future<void> reviewDailyReport({
    required String id,
    required String comment,
    required String reviewer,
  }) async {
    await AppService.instance.reviewDailyReportOnNeon(
      id: id,
      comment: comment,
      reviewer: reviewer,
    );
  }

  // ============================================================
  // ATTENDANCE BY EMPLOYEE
  // ============================================================

  static Future<List<Map<String, dynamic>>> getAttendanceByEmployee(
    dynamic employeeId,
  ) async {
    try {
      final response = await database
          .from('attendance')
          .select()
          .eq(
            'employee_id',
            employeeId.toString(),
          )
          .order(
            'attendance_date',
            ascending: false,
          );

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog('GET EMPLOYEE ATTENDANCE ERROR');
      rethrow;
    }
  }

  // ============================================================
  // ATTENDANCE BY EMPLOYEE + MONTH
  // ============================================================

  static Future<List<Map<String, dynamic>>> getAttendanceByEmployeeMonth(
    dynamic employeeId,
    int year,
    int month,
  ) async {
    final id = employeeId.toString().trim();
    if (id.isEmpty) return <Map<String, dynamic>>[];
    final rows = await AppService.instance.loadNeonAttendance(
      employeeId: id,
      year: year,
      month: month,
    );
    return rows
        .where((row) => (row['employee_id']?.toString().trim() ?? '') == id)
        .toList()
      ..sort((a, b) => (a['attendance_date']?.toString() ?? '')
          .compareTo(b['attendance_date']?.toString() ?? ''));
  }

  // ============================================================
  // ATTENDANCE BY DATE
  // ============================================================

  static Future<List<Map<String, dynamic>>> getAttendanceByDate(
    String date, {
    String? branchId,
  }) async {
    return AppService.instance.loadNeonAttendance(
      date: date,
      branchId: branchId,
    );
  }

  // ============================================================
  // ADD ATTENDANCE
  // ============================================================

  static Future<Map<String, dynamic>> addAttendance(
    Map<String, dynamic> attendance,
  ) async {
    try {
      final response = await database
          .from('attendance')
          .insert(attendance)
          .select()
          .single();

      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('ADD ATTENDANCE ERROR');
      rethrow;
    }
  }

  // ============================================================
  // UPDATE ATTENDANCE
  // ============================================================

  static Future<Map<String, dynamic>> updateAttendance(
    dynamic id,
    Map<String, dynamic> attendance,
  ) async {
    try {
      final response = await database
          .from('attendance')
          .update(attendance)
          .eq(
            'id',
            id.toString(),
          )
          .select()
          .single();

      return _map(response);
    } catch (e, stackTrace) {
      _debugLog('UPDATE ATTENDANCE ERROR');
      rethrow;
    }
  }

  // ============================================================
  // UPDATE OT AUTHORIZATION
  // ============================================================

  static Future<void> updateAttendanceOtAuthorization({
    required String employeeId,
    required DateTime date,
    required bool otAuthorized,
  }) async {
    try {
      await database
          .from('attendance')
          .update({
            'ot_authorized': otAuthorized,
          })
          .eq(
            'employee_id',
            employeeId.trim(),
          )
          .eq(
            'attendance_date',
            _dateOnlyText(date),
          );
    } catch (e, stackTrace) {
      _debugLog(
        'UPDATE ATTENDANCE OT AUTHORIZATION ERROR: $e',
      );
      rethrow;
    }
  }

  // ============================================================
  // MONTHLY ATTENDANCE
  //
  // WORK:
  //   workingIn -> workingOut
  //
  // BREAK:
  //   morningIn -> morningOut
  //   +
  //   afternoonIn -> afternoonOut
  //   +
  //   eveningIn -> eveningOut
  //
  // OT:
  //   overtimeIn -> overtimeOut
  //
  // NET:
  //   work - break
  // ============================================================

  // ============================================================
  // SAVE MONTHLY ATTENDANCE ROW
  // ============================================================
  //
  // Supports both:
  //
  // 1. Existing dashboard calls that provide:
  //    workMinutes
  //    breakMinutes
  //    overtimeMinutes
  //    netWorkingMinutes
  //
  // 2. Calls that only provide clock-in/out times.
  //
  // If the minute values are supplied, they are used.
  // Otherwise they are calculated from the time fields.
  //
  // ============================================================

  // ============================================================
// MONTHLY ATTENDANCE
//
// BUSINESS RULES
//
// 1. Working time:
//      workingIn -> workingOut
//
// 2. Break time:
//      morningIn   -> morningOut
//      afternoonIn -> afternoonOut
//      eveningIn   -> eveningOut
//
// 3. OT time:
//      overtimeIn -> overtimeOut is STORED ONLY.
//      It does NOT automatically calculate OT.
//
// 4. Net working:
//      gross working - all breaks
//
// 5. Daily allocated working time:
//      7 hours 30 minutes = 450 minutes
//
// 6. Automatic OT:
//      max(net working - 450, 0)
//
// Example:
//
//      08:30 -> 17:00 = 510 min
//      Break = 60 min
//      Net = 450 min
//      OT = 0
//
//      08:30 -> 18:00 = 570 min
//      Break = 60 min
//      Net = 510 min
//      OT = 60 min
//
// ============================================================

  // ============================================================
// MONTHLY ATTENDANCE
//
// WORK:
//   workingIn -> workingOut
//
// BREAK:
//   morningIn -> morningOut
//   afternoonIn -> afternoonOut
//   eveningIn -> eveningOut
//
// NET:
//   work - all breaks
//
// NORMAL DAILY TARGET:
//   7 hours 30 minutes = 450 minutes
//
// OVERTIME:
//   net working minutes above 450
//
// IMPORTANT:
//   eveningIn/eveningOut are BREAK.
//   They are NOT overtime.
//
//   overtimeIn/overtimeOut are retained as optional display/
//   reference fields, but they DO NOT determine overtime.
//
//   OT is automatically calculated from NET WORKING TIME.
// ============================================================

  static Future<Map<String, dynamic>> saveMonthlyAttendanceRow({
    required String employeeId,
    required String branchId,
    required DateTime date,
    String workingIn = '',
    String workingOut = '',
    String morningIn = '',
    String morningOut = '',
    String afternoonIn = '',
    String afternoonOut = '',
    String eveningIn = '',
    String eveningOut = '',

    // Kept for compatibility with branch_dashboard.dart.
    // These DO NOT calculate OT.
    String overtimeIn = '',
    String overtimeOut = '',

    // Kept for compatibility with existing calls.
    bool otAuthorized = false,

    // Branch OT request. Admin approval is required before OT is payable.
    bool otRequested = false,

    // Daily attendance status selected by Branch/Admin.
    String status = '',

    // Kept for compatibility with existing branch_dashboard.dart.
    // The service recalculates these and DOES NOT trust them.
    int? workMinutes,
    int? breakMinutes,
    int? overtimeMinutes,
    int? netWorkingMinutes,
  }) async {
    try {
      // ==========================================================
      // DAILY NORMAL WORKING TARGET
      // 7 HOURS 30 MINUTES
      // ==========================================================

      const int normalWorkingMinutes = 450;

      // ==========================================================
      // HH:mm -> MINUTES
      // ==========================================================

      int? parseTime(String value) {
        final text = value.trim();

        if (text.isEmpty || text == '-') {
          return null;
        }

        final parts = text.split(':');

        if (parts.length != 2) {
          return null;
        }

        final hour = int.tryParse(parts[0]);
        final minute = int.tryParse(parts[1]);

        if (hour == null || minute == null) {
          return null;
        }

        if (hour < 0 || hour > 23) {
          return null;
        }

        if (minute < 0 || minute > 59) {
          return null;
        }

        return hour * 60 + minute;
      }

      // ==========================================================
      // TIME DIFFERENCE
      // ==========================================================

      int difference(
        String start,
        String end,
      ) {
        final startMinutes = parseTime(start);
        final endMinutes = parseTime(end);

        if (startMinutes == null || endMinutes == null) {
          return 0;
        }

        var result = endMinutes - startMinutes;

        // Overnight support.
        if (result < 0) {
          result += 1440;
        }

        return result;
      }

      // ==========================================================
      // MINUTES -> H:MM
      // ==========================================================

      String duration(int minutes) {
        if (minutes <= 0) {
          return '0:00';
        }

        final hours = minutes ~/ 60;
        final mins = minutes % 60;

        return '$hours:${mins.toString().padLeft(2, '0')}';
      }

      // ==========================================================
      // CLEAN TIME
      // ==========================================================

      String? cleanTime(String value) {
        final text = value.trim();

        if (text.isEmpty || text == '-') {
          return null;
        }

        return text;
      }

      // ==========================================================
      // 1. WORKING TIME
      //
      // Example:
      // 08:55 -> 20:55 = 720 minutes
      // ==========================================================

      final calculatedWorkMinutes = difference(
        workingIn,
        workingOut,
      );

      // ==========================================================
      // 2. BREAKS
      //
      // Morning = BREAK
      // Afternoon = BREAK
      // Evening = BREAK
      //
      // Evening is NOT OT.
      // ==========================================================

      final morningBreakMinutes = difference(
        morningIn,
        morningOut,
      );

      final afternoonBreakMinutes = difference(
        afternoonIn,
        afternoonOut,
      );

      final eveningBreakMinutes = difference(
        eveningIn,
        eveningOut,
      );

      // ==========================================================
      // 3. TOTAL BREAK
      // ==========================================================

      final calculatedBreakMinutes =
          morningBreakMinutes + afternoonBreakMinutes + eveningBreakMinutes;

      // ==========================================================
      // 4. NET WORKING TIME
      //
      // WORK - BREAK
      // ==========================================================

      var calculatedNetWorkingMinutes =
          calculatedWorkMinutes - calculatedBreakMinutes;

      if (calculatedNetWorkingMinutes < 0) {
        calculatedNetWorkingMinutes = 0;
      }

      // ==========================================================
      // 5. AUTOMATIC OT
      //
      // ONLY NET WORKING ABOVE 7:30 IS OT.
      //
      // 7:30 = 450 minutes
      // ==========================================================

      // OT is populated only by the approved overtime-request workflow.

      final int calculatedOvertimeMinutes = 0;

      // ==========================================================
      // 7. DATE
      // ==========================================================

      final dateString = _dateOnlyText(date);

      // ==========================================================
      // 8. ATTENDANCE ID
      //
      // employee + date is unique.
      // ==========================================================

      final attendanceId = '${employeeId.trim()}_$dateString';

      // ==========================================================
      // 9. STATUS
      // ==========================================================

      final bool hasWorkingTime = workingIn.trim().isNotEmpty &&
          workingIn.trim() != '-' &&
          workingOut.trim().isNotEmpty &&
          workingOut.trim() != '-';

      // Never send an empty/unsupported status. The attendance table uses
      // these business statuses: Present, Late, OFF, MC, PL, AL, EL, PH,
      // PH-OFF, PH-SPL, PH-GANTI, UNPAID.
      String attendanceStatus =
          status.trim().replaceAll('PH-GUNTI', 'PH-GANTI');
      if (attendanceStatus.toUpperCase() == 'UL') {
        attendanceStatus = 'UL-UNPAID';
      }

      if (attendanceStatus.isEmpty) {
        if (hasWorkingTime) {
          final checkIn = parseTime(workingIn);
          attendanceStatus =
              (checkIn != null && checkIn > 480) ? 'Late' : 'Present';
        } else {
          attendanceStatus = 'OFF';
        }
      }

      const allowedStatuses = {
        'Present',
        'Late',
        'Early Out',
        'Late + Early Out',
        'Absent',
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

      if (!allowedStatuses.contains(attendanceStatus)) {
        throw Exception(
          'Invalid attendance status: $attendanceStatus',
        );
      }

      // ==========================================================
      // 10. DATABASE DATA
      // ==========================================================

      final data = <String, dynamic>{
        // --------------------------------------------------------
        // PRIMARY KEY
        // --------------------------------------------------------

        'id': attendanceId,

        // --------------------------------------------------------
        // EMPLOYEE
        // --------------------------------------------------------

        'employee_id': employeeId.trim(),

        // --------------------------------------------------------
        // BRANCH
        // --------------------------------------------------------

        'branch_id': branchId.trim(),

        // --------------------------------------------------------
        // DATE
        // --------------------------------------------------------

        'attendance_date': dateString,

        // --------------------------------------------------------
        // CHECK IN / OUT
        //
        // IMPORTANT:
        // These columns are NOT NULL.
        // Therefore NEVER send null.
        // --------------------------------------------------------

        'check_in': workingIn.trim().isEmpty ? '-' : workingIn.trim(),

        'check_out': workingOut.trim().isEmpty ? '-' : workingOut.trim(),

        // --------------------------------------------------------
        // STATUS
        // --------------------------------------------------------

        'status': attendanceStatus,

        // --------------------------------------------------------
        // MORNING BREAK
        // --------------------------------------------------------

        'morning_in': cleanTime(morningIn),
        'morning_out': cleanTime(morningOut),

        // --------------------------------------------------------
        // AFTERNOON BREAK
        // --------------------------------------------------------

        'afternoon_in': cleanTime(afternoonIn),
        'afternoon_out': cleanTime(afternoonOut),

        // --------------------------------------------------------
        // EVENING BREAK
        // --------------------------------------------------------

        'evening_in': cleanTime(eveningIn),
        'evening_out': cleanTime(eveningOut),

        // --------------------------------------------------------
        // OPTIONAL OT TIME
        //
        // These fields are informational only.
        // They DO NOT calculate overtime.
        // --------------------------------------------------------

        'overtime_in': cleanTime(overtimeIn),
        'overtime_out': cleanTime(overtimeOut),

        // --------------------------------------------------------
        // OT AUTHORIZATION
        // --------------------------------------------------------

        'ot_authorized': otAuthorized,
        'ot_requested': otRequested,

        // --------------------------------------------------------
        // CALCULATIONS
        // --------------------------------------------------------

        'work_minutes': calculatedWorkMinutes,

        'break_minutes': calculatedBreakMinutes,

        'overtime_minutes': calculatedOvertimeMinutes,

        'net_working_minutes': calculatedNetWorkingMinutes,

        // --------------------------------------------------------
        // DISPLAY DURATIONS
        // --------------------------------------------------------

        'work_duration': duration(calculatedWorkMinutes),

        'break_duration': duration(calculatedBreakMinutes),

        'overtime_duration': duration(calculatedOvertimeMinutes),

        'net_working_duration': duration(calculatedNetWorkingMinutes),
      };

      // Keep attendance diagnostics free of employee, branch, date, and time data.
      _debugLog('SAVING MONTHLY ATTENDANCE');

      // ==========================================================
      // UPSERT
      // ==========================================================

      final response = await database
          .from('attendance')
          .upsert(
            data,
            onConflict: 'employee_id,attendance_date',
          )
          .select()
          .single();

      return _map(response);
    } catch (e, stackTrace) {
      _debugLog(
        'SAVE MONTHLY ATTENDANCE ERROR: $e',
      );

      rethrow;
    }
  }
  // ============================================================
  // DELETE ATTENDANCE
  // ============================================================

  static Future<void> deleteAttendance(
    dynamic id,
  ) async {
    try {
      await database.from('attendance').delete().eq(
            'id',
            id.toString(),
          );
    } catch (e, stackTrace) {
      _debugLog('DELETE ATTENDANCE ERROR');
      rethrow;
    }
  }

  // ============================================================
  // GET APPLICATION USER
  // ============================================================

  static Future<Map<String, dynamic>?> getApplicationUser(
      String username) async {
    final response = await NeonApi.jsonRequest(
      '/api/auth/user/${Uri.encodeComponent(username.trim())}',
      method: 'GET',
    );
    return response['user'] is Map
        ? Map<String, dynamic>.from(response['user'] as Map)
        : null;
  }

  // ============================================================
  // DASHBOARD EMPLOYEES
  // ============================================================

  static Future<List<Map<String, dynamic>>> getDashboardEmployees({
    String? branchId,
    bool activeOnly = false,
  }) async {
    try {
      var query = database.from('employees').select();

      if (branchId != null && branchId.trim().isNotEmpty) {
        query = query.eq(
          'branch_id',
          branchId.trim(),
        );
      }

      if (activeOnly) {
        query = query.eq(
          'is_active',
          true,
        );
      }

      final response = await query.order(
        'name',
        ascending: true,
      );

      return _mapList(response);
    } catch (e, stackTrace) {
      _debugLog(
        'GET DASHBOARD EMPLOYEES ERROR: $e',
      );
      rethrow;
    }
  }

  // ============================================================
  // DASHBOARD SUMMARY
  // ============================================================

  static Future<Map<String, dynamic>> getDashboardSummary({
    String? branchId,
  }) async {
    try {
      final employees = await getDashboardEmployees(
        branchId: branchId,
      );

      final activeEmployees = employees
          .where(
            (e) => e['is_active'] == true,
          )
          .toList();

      final now = DateTime.now();

      final sixMonthsAgo = DateTime(
        now.year,
        now.month - 6,
        now.day,
      );

      final newJoiners = employees.where(
        (employee) {
          final raw = employee['joining_date'];

          if (raw == null) {
            return false;
          }

          final date = DateTime.tryParse(
            raw.toString(),
          );

          if (date == null) {
            return false;
          }

          return !date.isBefore(
                sixMonthsAgo,
              ) &&
              !date.isAfter(now);
        },
      ).toList();

      final departments = <String>{};

      for (final employee in employees) {
        final department = employee['department']?.toString().trim();

        if (department != null && department.isNotEmpty) {
          departments.add(department);
        }
      }

      final branches = <String>{};

      for (final employee in employees) {
        final branch = employee['branch_id']?.toString().trim();

        if (branch != null && branch.isNotEmpty) {
          branches.add(branch);
        }
      }

      return <String, dynamic>{
        'totalEmployees': employees.length,
        'activeEmployees': activeEmployees.length,
        'newJoiners': newJoiners.length,
        'departments': departments.length,
        'branches': branches.length,
        'employees': employees,
      };
    } catch (e, stackTrace) {
      _debugLog(
        'GET DASHBOARD SUMMARY ERROR: $e',
      );
      rethrow;
    }
  }

  // ============================================================
  // SEARCH EMPLOYEES
  // ============================================================

  static Future<List<Map<String, dynamic>>> searchEmployees(
    String search, {
    String? branchId,
  }) async {
    try {
      final value = search.trim();

      if (value.isEmpty) {
        return await getDashboardEmployees(
          branchId: branchId,
        );
      }

      var query = database.from('employees').select();

      if (branchId != null && branchId.trim().isNotEmpty) {
        query = query.eq(
          'branch_id',
          branchId.trim(),
        );
      }

      final responseById = await query
          .ilike(
            'employee_id',
            '%$value%',
          )
          .order(
            'name',
            ascending: true,
          );

      final results = _mapList(
        responseById,
      );

      if (results.isNotEmpty) {
        return results;
      }

      var nameQuery = database.from('employees').select();

      if (branchId != null && branchId.trim().isNotEmpty) {
        nameQuery = nameQuery.eq(
          'branch_id',
          branchId.trim(),
        );
      }

      final responseByName = await nameQuery
          .ilike(
            'name',
            '%$value%',
          )
          .order(
            'name',
            ascending: true,
          );

      return _mapList(
        responseByName,
      );
    } catch (e, stackTrace) {
      _debugLog('SEARCH EMPLOYEES ERROR');
      rethrow;
    }
  }
}
