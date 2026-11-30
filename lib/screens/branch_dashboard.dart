import '../services/company_config.dart';
// ignore_for_file: unused_element

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/payroll.dart';
import '../services/app_service.dart';
import '../theme/daily_portal_theme.dart';
import 'login_screen.dart';
import 'supabase_service.dart';
import 'attendance_dialog.dart';
import '../services/neon_api.dart';
import 'branch_ot_requests_page.dart';
import 'leave_requests_approval_page.dart';
import '../widgets/app_reload_button.dart';
import '../widgets/employee_photo.dart';
import '../widgets/employee_profile_details.dart';
import '../widgets/portal_penguin_companion.dart';
import '../services/mystery_egg_hatch_controller.dart';
import '../widgets/garden_ambience.dart';
import '../widgets/premium_portal_sidebar.dart';

// ============================================================================
// BRANCH PORTAL
// ============================================================================

class BranchPortal extends StatefulWidget {
  const BranchPortal({super.key});

  @override
  State<BranchPortal> createState() => _BranchPortalState();
}

class _BranchPortalState extends State<BranchPortal>
    with SingleTickerProviderStateMixin {
  final AppService service = AppService.instance;

  DailyPortalTheme get _portalTheme => DailyPortalTheme.today();

  int selectedPage = 0;
  Timer? _permissionRefresh;

  bool get _canViewDashboard => service.hasPortalPermission('branch_dashboard');
  bool get _canRegisterEmployees => service.hasPortalPermission('branch_employee_register');
  bool get _canEditEmployees => service.hasPortalPermission('branch_employee_edit');
  bool get _canViewEmployees => service.hasPortalPermission('branch_employee_view') || _canEditEmployees;
  bool get _canOpenEmployees => _canViewEmployees || _canRegisterEmployees;
  bool get _canSubmitOvertime => service.hasPortalPermission('branch_overtime_submit');
  bool get _canViewPayroll => service.hasPortalPermission('branch_payroll_view');
  bool get _canViewPayslips => service.hasPortalPermission('branch_payslip_access');
  bool get _canViewReports => service.hasPortalPermission('branch_report_access');
  bool get _canSubmitLeave => service.hasPortalPermission('branch_leave_apply');
  bool get _canReviewOvertime => service.hasPortalPermission('branch_overtime_approve');
  bool get _canReviewLeave => service.hasPortalPermission('branch_leave_approve');
  bool get _canViewAttendance => service.hasPortalPermission('branch_attendance_view');
  bool get _canEditAttendance => service.hasPortalPermission('branch_attendance_entry') ||
      service.hasPortalPermission('branch_attendance_edit');
  bool get _canSubmitAttendance => service.hasPortalPermission('branch_attendance_submit');

  Future<void> _refreshPermissions() async {
    try {
      await service.refreshPortalPermissions();
    } catch (_) {
      // The server independently checks permissions on every request.
    }
  }

  DateTime attendanceMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
  );
  DateTime selectedAttendanceDate = DateTime.now();

  Future<List<Map<String, dynamic>>>? _employeesFuture;
  Future<List<Map<String, dynamic>>>? _allEmployeesFuture;
  String? _employeesFutureBranchId;
  Future<List<Map<String, dynamic>>>? _attendanceMonthFuture;
  String? _attendanceMonthFutureKey;
  Future<List<Map<String, dynamic>>>? _attendanceDateFuture;
  String? _attendanceDateFutureKey;
  final TextEditingController _employeeSearchController =
      TextEditingController();
  final TextEditingController _attendanceSearchController =
      TextEditingController();
  String _employeeSearch = '';
  String _attendanceSearch = '';
  String _employeeStatusFilter = 'all';
  late final AnimationController _celebrationController;
  Offset _gardenPointer = Offset.zero;

  @override
  void initState() {
    super.initState();
    _celebrationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
    _permissionRefresh = Timer.periodic(const Duration(seconds: 30), (_) => _refreshPermissions());
  }

  @override
  void dispose() {
    _permissionRefresh?.cancel();
    _celebrationController.dispose();
    _employeeSearchController.dispose();
    _attendanceSearchController.dispose();
    super.dispose();
  }

  String get branchId {
    final user = service.currentUser;
    final assignedBranch = user?.branchId?.trim() ?? '';

    if (assignedBranch.isNotEmpty) {
      return assignedBranch;
    }

    return user?.username.trim() ?? '';
  }

  Branch? get branch => service.branchById(branchId);

  bool get isFrnSession {
    final user = service.currentUser;
    return [user?.branchId, user?.username].any(
      (value) => value?.trim().toUpperCase().endsWith('FRN') == true,
    );
  }

  String get branchDisplayName => isFrnSession
      ? '${branch?.branchName ?? 'SP-EDAR'} FRN'
      : branch?.branchName ?? branchId;

  List<Employee> get employees =>
      service.branchEmployees(branchId).where((employee) {
        if (!employee.isActive) return false;
        if (employee.employmentStatus == 'vacation') return false;
        final isFrn = employee.address.toUpperCase().contains('FRN');
        return isFrnSession ? isFrn : !isFrn;
      }).toList();

  Set<String> get _visibleEmployeeIds => employees
      .map((employee) => employee.employeeId.trim().toUpperCase())
      .toSet();

  List<AttendanceRecord> get attendance => service
      .branchAttendance(branchId)
      .where((record) =>
          _visibleEmployeeIds.contains(record.employeeId.trim().toUpperCase()))
      .toList();

  List<AttendanceRecord> get todayAttendance => service
      .branchTodayAttendance(branchId)
      .where((record) =>
          _visibleEmployeeIds.contains(record.employeeId.trim().toUpperCase()))
      .toList();

  // ==========================================================================
  // EMPLOYEE FUTURE
  // ==========================================================================

  Future<List<Map<String, dynamic>>> _liveBranchEmployees() {
    final resolvedBranchId = branch?.branchId ?? branchId;

    if (_employeesFuture == null ||
        _employeesFutureBranchId != resolvedBranchId) {
      _employeesFutureBranchId = resolvedBranchId;

      _employeesFuture = SupabaseService.getEmployeesByBranch(
        resolvedBranchId,
        frnOnly: isFrnSession,
        activeOnly: true,
        aliases: [
          branch?.branchName,
          service.currentUser?.displayName,
          service.currentUser?.username,
        ],
      );
    }

    return _employeesFuture!;
  }

  Future<List<Map<String, dynamic>>> _liveAllBranchEmployees() {
    final resolvedBranchId = branch?.branchId ?? branchId;
    return _allEmployeesFuture ??= SupabaseService.getEmployeesByBranch(
      resolvedBranchId,
      frnOnly: isFrnSession,
      aliases: [
        branch?.branchName,
        service.currentUser?.displayName,
        service.currentUser?.username,
      ],
    );
  }

  Future<List<Map<String, dynamic>>> _branchMonthAttendance() {
    final resolvedBranchId = branch?.branchId ?? branchId;
    final key =
        '$resolvedBranchId|${attendanceMonth.year}|${attendanceMonth.month}';
    if (_attendanceMonthFuture == null || _attendanceMonthFutureKey != key) {
      _attendanceMonthFutureKey = key;
      _attendanceMonthFuture = SupabaseService.getAttendanceByBranchMonth(
        branchId: resolvedBranchId,
        year: attendanceMonth.year,
        month: attendanceMonth.month,
      );
    }
    return _attendanceMonthFuture!;
  }

  Future<List<Map<String, dynamic>>> _branchDateAttendance() {
    final resolvedBranchId = branch?.branchId ?? branchId;
    final key =
        '$resolvedBranchId|${DateFormat('yyyy-MM-dd').format(selectedAttendanceDate)}';
    if (_attendanceDateFuture == null || _attendanceDateFutureKey != key) {
      _attendanceDateFutureKey = key;
      _attendanceDateFuture = SupabaseService.getAttendanceByBranchDate(
        branchId: resolvedBranchId,
        date: selectedAttendanceDate,
      );
    }
    return _attendanceDateFuture!;
  }

  void _refreshAttendanceCache() {
    _attendanceMonthFuture = null;
    _attendanceMonthFutureKey = null;
    _attendanceDateFuture = null;
    _attendanceDateFutureKey = null;
  }

  void _refreshEmployees() {
    _employeesFuture = null;
    _allEmployeesFuture = null;
    _employeesFutureBranchId = null;

    if (mounted) {
      setState(() {});
    }
  }

  // ==========================================================================
  // LOGOUT
  // ==========================================================================

  Future<void> logout() async {
    await service.logout();

    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => const LoginScreen(),
      ),
      (route) => false,
    );
  }

  // ==========================================================================
  // BUILD
  // ==========================================================================

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        return Scaffold(
          body: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 850) {
                return _desktop();
              }

              return _mobile();
            },
          ),
        );
      },
    );
  }

  // ==========================================================================
  // DESKTOP
  // ==========================================================================

  Widget _desktop() {
    return DecoratedBox(
      decoration: const BoxDecoration(color: Color(0xFFF7F8FC)),
      child: Row(
        children: [
          _sidebar(),
          Expanded(
            child: Column(
              children: [
                _topBar(),
                Expanded(child: _portalPage(_currentPage())),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _portalPage(Widget child) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(color: Color(0xFFF7F8FC)),
        ),
        Center(
          child: IgnorePointer(
            child: Opacity(
              opacity: .025,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image(
                    image: AssetImage((BranchBrand.of(branchDisplayName).logo.isEmpty ? 'assets/hasani_management.png' : BranchBrand.of(branchDisplayName).logo)),
                    width: 540,
                  ),
                  SizedBox(height: 16),
                  Text(
                    branchDisplayName.toUpperCase(),
                    style: const TextStyle(
                      color: Color(0xFF243B8F),
                      fontSize: 42,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }

  // ==========================================================================
  // MOBILE
  // ==========================================================================

  Widget _mobile() {
    return Scaffold(
      appBar: AppBar(
        foregroundColor: Colors.white,
        flexibleSpace: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: _portalTheme.header),
          ),
        ),
        title: Text(_pageTitle()),
        actions: [
          const AppReloadButton(color: Colors.white),
          IconButton(
            onPressed: logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              _mobileHeader(),
              Expanded(
                child: ListView(
                  children: [
                    if (_canViewDashboard)
                      _drawerItem('Dashboard', Icons.dashboard_outlined, 0),
                    if (_canViewAttendance)
                      _drawerItem('Attendance', Icons.fact_check_outlined, 1),
                    if (_canOpenEmployees) _drawerItem('Employees', Icons.groups_outlined, 2),
                    if (_canReviewOvertime) _drawerItem('Overtime', Icons.more_time, 3),
                    if (_canReviewLeave) _drawerItem('Leave', Icons.flight_takeoff, 4),
                    if (_canSubmitOvertime) _drawerItem('Submit overtime', Icons.more_time, 6),
                    if (_canSubmitLeave) _drawerItem('Submit leave', Icons.event_note, 7),
                    if (_canViewPayroll) _drawerItem('Payroll', Icons.payments_outlined, 8),
                    if (_canViewPayslips) _drawerItem('Payslips', Icons.receipt_long_outlined, 9),
                    if (_canViewReports) _drawerItem('Attendance reports', Icons.bar_chart, 10),
                  ],
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(
                  Icons.logout,
                  color: Colors.red,
                ),
                title: const Text(
                  'Logout',
                  style: TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onTap: logout,
              ),
            ],
          ),
        ),
      ),
      body: _portalPage(_currentPage()),
    );
  }

  // ==========================================================================
  // SIDEBAR
  // ==========================================================================

  Widget _sidebar() {
    PremiumPortalSidebarItem item(String label, IconData icon, int page) =>
        PremiumPortalSidebarItem(
          label: label,
          icon: icon,
          selected: selectedPage == page,
          onTap: () => setState(() => selectedPage = page),
        );
    return PremiumPortalSidebar(
      portalLabel: 'Branch Portal',
      profileName: branchDisplayName,
      profileDetail: service.currentUser?.displayName ?? 'Branch account',
      profileIcon: Icons.storefront_rounded,
      profileImageAsset: (BranchBrand.of(branchDisplayName).logo.isEmpty ? 'assets/hasani_management.png' : BranchBrand.of(branchDisplayName).logo),
      items: [
        if (_canViewDashboard)
          item('Dashboard', Icons.grid_view_rounded, 0),
        if (_canViewAttendance)
          item('Attendance', Icons.event_available_rounded, 1),
        if (_canOpenEmployees) item('Employees', Icons.groups_outlined, 2),
        if (_canReviewOvertime) item('Overtime', Icons.more_time, 3),
        if (_canReviewLeave) item('Leave', Icons.flight_takeoff, 4),
        if (_canSubmitOvertime) item('Submit overtime', Icons.more_time, 6),
        if (_canSubmitLeave) item('Submit leave', Icons.event_note, 7),
        if (_canViewPayroll) item('Payroll', Icons.payments_outlined, 8),
        if (_canViewPayslips) item('Payslips', Icons.receipt_long_outlined, 9),
        if (_canViewReports) item('Attendance reports', Icons.bar_chart, 10),
      ],
      onLogout: logout,
    );

    // Legacy sidebar retained below temporarily for safe source comparison.
    return Container(
      width: 264,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: Color(0xFFD7DDEA))),
        boxShadow: [
          BoxShadow(
            color: Color(0x100D1B3E),
            blurRadius: 18,
            offset: Offset(5, 0),
          ),
        ],
      ),
      child: Column(
        children: [
          _sidebarHeader(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 18, 12, 10),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Text(
                    'WORKSPACE',
                    style: TextStyle(
                      color: Color(0xFF98A2B3),
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.3,
                    ),
                  ),
                ),
                _sidebarItem(
                  'Dashboard',
                  Icons.dashboard_outlined,
                  0,
                ),
                _sidebarItem(
                  'Attendance',
                  Icons.fact_check_outlined,
                  1,
                ),
                _sidebarItem(
                  'Employees',
                  Icons.people_outline,
                  2,
                ),
                _sidebarItem('OT Requests', Icons.more_time_outlined, 3),
                _sidebarItem(
                    'Leave Requests', Icons.flight_takeoff_outlined, 4),
                _sidebarItem('Daily Report', Icons.assignment_outlined, 5),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            decoration: BoxDecoration(
              color: const Color(0xFF69BFFF).withValues(alpha: .08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFF69BFFF).withValues(alpha: .28),
              ),
            ),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              leading: const Icon(Icons.logout, color: Color(0xFF399EE8)),
              title: const Text(
                'Logout',
                style: TextStyle(
                  color: Color(0xFF399EE8),
                  fontWeight: FontWeight.w800,
                ),
              ),
              trailing: const Icon(Icons.arrow_forward_ios_rounded,
                  size: 13, color: Color(0xFF399EE8)),
              onTap: logout,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              '© 2026 '+BranchBrand.of(branchDisplayName).name,
              style: TextStyle(
                fontSize: 11,
                color: Colors.black45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebarHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF7F9FF), Colors.white],
        ),
        border: Border(bottom: BorderSide(color: Color(0xFFE4E7EC))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: const Color(0xFFDDE3F0)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D000000),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Image.asset(
              (BranchBrand.of(branchDisplayName).logo.isEmpty ? 'assets/hasani_management.png' : BranchBrand.of(branchDisplayName).logo),
              width: 158,
              errorBuilder: (context, error, stackTrace) => Text(
                BranchBrand.of(branchDisplayName).name,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF243B8F),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF15965D).withValues(alpha: .08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF15965D).withValues(alpha: .25),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Image.asset((BranchBrand.of(branchDisplayName).logo.isEmpty ? 'assets/hasani_management.png' : BranchBrand.of(branchDisplayName).logo),
                      fit: BoxFit.contain),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'BRANCH PORTAL',
                        style: TextStyle(
                          color: Color(0xFF15965D),
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: .8,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        branchDisplayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF344054),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.circle, color: Color(0xFF73D6AE), size: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      color: const Color(0xFF15965D),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.business,
            color: Colors.white,
            size: 35,
          ),
          const SizedBox(height: 10),
          const Text(
            'BRANCH PORTAL',
            style: TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            branchDisplayName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebarItem(
    String title,
    IconData icon,
    int page,
  ) {
    final selected = selectedPage == page;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 2,
        vertical: 4,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          gradient: selected
              ? const LinearGradient(
                  colors: [Color(0xFF243B8F), Color(0xFF315AD9)],
                )
              : null,
          borderRadius: BorderRadius.circular(14),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x26243B8F),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          leading: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: selected
                  ? Colors.white.withValues(alpha: .16)
                  : const Color(0xFFF2F4F7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 19,
              color: selected ? Colors.white : const Color(0xFF667085),
            ),
          ),
          title: Text(
            title,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? Colors.white : const Color(0xFF344054),
            ),
          ),
          trailing: selected
              ? const Icon(Icons.chevron_right, color: Colors.white, size: 18)
              : null,
          onTap: () => setState(() => selectedPage = page),
        ),
      ),
    );
  }

  Widget _drawerItem(
    String title,
    IconData icon,
    int page,
  ) {
    return ListTile(
      selected: selectedPage == page,
      selectedTileColor: _portalTheme.accent.withValues(alpha: .18),
      leading: Icon(icon),
      title: Text(title),
      onTap: () {
        Navigator.pop(context);

        setState(() {
          selectedPage = page;
        });
      },
    );
  }

  // ==========================================================================
  // TOP BAR
  // ==========================================================================

  Widget _topBar() {
    final theme = _portalTheme;
    return Container(
      height: 78,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          stops: [0, .48, .58, 1],
          colors: [
            Color(0xFF123C8C),
            Color(0xFF2368C4),
            Color(0xFF72C7FF),
            Color(0xFF2D8FE8),
          ],
        ),
        boxShadow: [
          const BoxShadow(
            color: Color(0x22000000),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
        border: Border(
          bottom: const BorderSide(color: Color(0x22FFFFFF)),
        ),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: 28,
      ),
      child: Row(
        children: [
          Text(
            _pageTitle().toUpperCase(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
          const Spacer(),
          const AppReloadButton(color: Colors.white),
          const SizedBox(width: 8),
          PortalDayIndicator(theme: theme),
          const SizedBox(width: 24),
          CircleAvatar(
            radius: 18,
            backgroundColor: theme.accent.withValues(alpha: .16),
            child: Icon(
              Icons.business,
              color: theme.accent,
            ),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                branchDisplayName,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                branchId,
                style: TextStyle(
                  fontSize: 11,
                  color: theme.mutedText,
                ),
              ),
            ],
          ),
          const SizedBox(width: 20),
          IconButton(
            onPressed: logout,
            icon: Icon(Icons.logout, color: theme.mutedText),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // PAGE
  // ==========================================================================

  String _pageTitle() {
    switch (selectedPage) {
      case 1:
        return 'Attendance';
      case 2:
        return 'Employees';
      case 3:
        return 'OT Requests';
      case 4:
        return 'Leave Requests';
      case 5:
        return 'Daily Report';
      case 6:
        return 'Submit overtime';
      case 7:
        return 'Submit leave';
      case 8:
        return 'Payroll';
      case 9:
        return 'Payslips';
      case 10:
        return 'Attendance reports';
      default:
        return 'Dashboard';
    }
  }

  Future<void> _submitBranchRequest({required bool leave}) async {
    final fields = <String, String>{
      'employee_id': 'Employee ID',
      if (leave) ...{
        'start_date': 'Start date (YYYY-MM-DD)',
        'end_date': 'End date (YYYY-MM-DD)',
      } else ...{
        'overtime_date': 'Date (YYYY-MM-DD)',
        'overtime_start': 'Start time (HH:MM)',
        'overtime_end': 'End time (HH:MM)',
      },
      'reason': 'Reason',
    };
    final form = GlobalKey<FormState>();
    final values = <String, String>{'leave_type': 'Unpaid Leave'};
    var sending = false;
    String? error;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(leave ? 'Submit leave request' : 'Submit overtime request'),
          content: SingleChildScrollView(child: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (leave) DropdownButtonFormField<String>(
                initialValue: values['leave_type'],
                decoration: const InputDecoration(labelText: 'Leave type'),
                items: [
                  for (final type in ['Unpaid Leave', 'Emergency Leave', 'Replacement Leave'])
                    DropdownMenuItem(value: type, child: Text(type)),
                ],
                onChanged: sending ? null : (value) => values['leave_type'] = value!,
              ),
              for (final field in fields.entries) TextFormField(
                enabled: !sending,
                decoration: InputDecoration(labelText: field.value),
                validator: (value) => value?.trim().isNotEmpty == true ? null : 'Required',
                onSaved: (value) => values[field.key] = value!.trim(),
              ),
              if (error != null) Text(error!),
            ]),
          )),
          actions: [
            TextButton(onPressed: sending ? null : () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(onPressed: sending ? null : () async {
              if (!form.currentState!.validate()) return;
              form.currentState!.save();
              update(() { sending = true; error = null; });
              try {
                final kind = leave ? 'leave' : 'overtime';
                await NeonApi.jsonRequest('/api/branch-staff/$kind-requests', body: values);
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) ScaffoldMessenger.of(this.context).showSnackBar(
                  const SnackBar(content: Text('Request submitted for review.')),
                );
              } catch (failure) {
                if (dialogContext.mounted) update(() { sending = false; error = '$failure'; });
              }
            }, child: Text(sending ? 'Submitting…' : 'Submit')),
          ],
        ),
      ),
    );
  }

  Widget _currentPage() {
    if (selectedPage == 8 && _canViewPayroll) {
      return const _BranchMonthlyReport(key: ValueKey('payroll'), report: 'payroll', title: 'Branch payroll');
    }
    if (selectedPage == 9 && _canViewPayslips) {
      return const _BranchMonthlyReport(key: ValueKey('payslips'), report: 'payslips', title: 'Released payslips');
    }
    if (selectedPage == 10 && _canViewReports) {
      return const _BranchMonthlyReport(key: ValueKey('attendance'), report: 'attendance', title: 'Attendance report');
    }
    if ((selectedPage == 6 && _canSubmitOvertime) || (selectedPage == 7 && _canSubmitLeave)) {
      final leave = selectedPage == 7;
      return Center(child: FilledButton(
        onPressed: () => _submitBranchRequest(leave: leave),
        child: Text(leave ? 'New leave request' : 'New overtime request'),
      ));
    }
    if (selectedPage == 2 && _canOpenEmployees) {
      if (_canViewEmployees) return _employeesPage();
      return Center(child: FilledButton(
        onPressed: _showAddBranchEmployee, child: const Text('Request Employee'),
      ));
    }
    if (selectedPage == 3 && _canReviewOvertime) {
      return BranchOtRequestsPage(branchId: branch?.branchId ?? branchId, employeeIds: _visibleEmployeeIds);
    }
    if (selectedPage == 4 && _canReviewLeave) {
      return LeaveRequestsApprovalPage.branch(branchId: branch?.branchId ?? branchId, employeeIds: _visibleEmployeeIds);
    }
    if (_canViewAttendance && (selectedPage == 1 || !_canViewDashboard)) {
      return _attendancePage();
    }
    if (_canViewDashboard) return _dashboardPage();
    return const Center(child: Text('No branch modules are enabled for this account.'));
  }

  // ==========================================================================
  // DASHBOARD
  // ==========================================================================

  Widget _dashboardPage() {
    final monthlyAttendance = attendance
        .where((record) =>
            record.date.year == attendanceMonth.year &&
            record.date.month == attendanceMonth.month)
        .toList();
    final lateRecords = monthlyAttendance
        .where((record) => record.status.trim().toLowerCase() == 'late')
        .toList();
    final absentRecords = monthlyAttendance
        .where((record) => record.status.trim().toLowerCase() == 'absent')
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _branchCommandCentre(
            monthlyLate: lateRecords,
            monthlyAbsent: absentRecords,
          ),
          const SizedBox(height: 24),
          _branchCelebrationPanels(),
          const SizedBox(height: 24),
          PortalPenguinCompanion(
              controller: MysteryEggHatchController.branch,
              title: 'LITTLE PINGU',
              matchLoginScene: true),
          const SizedBox(height: 24),
          if (_canViewAttendance) _dashboardAttendanceRegister(),
        ],
      ),
    );
  }

  Widget _branchCommandCentre({
    required List<AttendanceRecord> monthlyLate,
    required List<AttendanceRecord> monthlyAbsent,
  }) {
    final today = todayAttendance;
    final total = employees.length;
    final presentIds = today
        .where((record) =>
            record.effectiveCheckIn.trim().isNotEmpty &&
            record.status.trim().toLowerCase() != 'absent')
        .map((record) => record.employeeId.toUpperCase())
        .toSet();
    final late = today
        .where((record) => record.status.trim().toLowerCase() == 'late')
        .length;
    final absent = math.max(0, total - presentIds.length);
    final payrollReady = service
        .branchPayroll(branchId)
        .where((record) =>
            record.period.year == attendanceMonth.year &&
            record.period.month == attendanceMonth.month)
        .map((record) => record.employeeId.toUpperCase())
        .toSet()
        .length;
    final attendanceRate = total == 0 ? 0.0 : presentIds.length / total;
    final punctualityRate = presentIds.isEmpty
        ? 0.0
        : ((presentIds.length - late).clamp(0, presentIds.length) /
            presentIds.length);
    final healthScore =
        ((attendanceRate * .65 + punctualityRate * .35) * 100).round();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF101F39), Color(0xFF193C64)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
              color: Color(0x22000000), blurRadius: 18, offset: Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('BRANCH COMMAND CENTRE',
                      style: TextStyle(
                          color: Color(0xFFFFD56A),
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.1)),
                  Text(
                      '$branchDisplayName · Live operations and payroll readiness',
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 12)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white24),
              ),
              child: Column(children: [
                Text('$healthScore%',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900)),
                const Text('HEALTH SCORE',
                    style: TextStyle(color: Colors.white60, fontSize: 9)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: _branchPeriodSelector(),
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 10, runSpacing: 10, children: [
            _commandMetric(Icons.how_to_reg_rounded, '${presentIds.length}',
                'Present today', const Color(0xFF59D39B)),
            _commandMetric(Icons.schedule_rounded, '$late', 'Late today',
                const Color(0xFFFFBC55)),
            _commandMetric(Icons.person_off_outlined, '$absent', 'Not in yet',
                const Color(0xFFFF7185)),
            _commandMetric(Icons.verified_outlined, '$payrollReady / $total',
                'Payroll ready', const Color(0xFF79A9FF)),
          ]),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: healthScore / 100,
              minHeight: 7,
              color: const Color(0xFFFFD56A),
              backgroundColor: Colors.white12,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 9, runSpacing: 9, children: [
            OutlinedButton.icon(
              onPressed: monthlyLate.isEmpty
                  ? null
                  : () => _showMonthlyAttendanceDetails(
                        title: 'Late Employees',
                        records: monthlyLate,
                        late: true,
                      ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFFD56A),
                side: const BorderSide(color: Colors.white24),
              ),
              icon: const Icon(Icons.schedule_rounded, size: 17),
              label: Text('Monthly late ${monthlyLate.length}'),
            ),
            OutlinedButton.icon(
              onPressed: monthlyAbsent.isEmpty
                  ? null
                  : () => _showMonthlyAttendanceDetails(
                        title: 'Absent Employees',
                        records: monthlyAbsent,
                        late: false,
                      ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFF8B9B),
                side: const BorderSide(color: Colors.white24),
              ),
              icon: const Icon(Icons.person_off_outlined, size: 17),
              label: Text('Monthly absent ${monthlyAbsent.length}'),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _commandMetric(
      IconData icon, String value, String label, Color color) {
    return Container(
      width: 168,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(children: [
        Icon(icon, color: color, size: 21),
        const SizedBox(width: 9),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900)),
          Text(label,
              style: const TextStyle(color: Colors.white60, fontSize: 10)),
        ]),
      ]),
    );
  }

  Widget _branchBotanicalPark() {
    final total = employees.length;
    final todayPresent = todayAttendance
        .where((record) =>
            record.effectiveCheckIn.trim().isNotEmpty &&
            record.status.trim().toLowerCase() != 'absent')
        .map((record) => record.employeeId.toUpperCase())
        .toSet()
        .length;
    final attendanceRate = total == 0 ? 0.0 : todayPresent / total;
    final healthScore = (attendanceRate * 100).round();
    final healthy = attendanceRate >= .65;
    final thriving = attendanceRate >= .85;
    final gardenZones = math.max(1, (total / 4).ceil());

    return MouseRegion(
      onHover: (event) => setState(() => _gardenPointer = Offset(
            ((event.localPosition.dx / 1100) - .5).clamp(-.5, .5),
            ((event.localPosition.dy / 390) - .5).clamp(-.5, .5),
          )),
      onExit: (_) => setState(() => _gardenPointer = Offset.zero),
      child: Container(
        width: double.infinity,
        height: 390,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFF55DDE0), width: 1.3),
          boxShadow: const [
            BoxShadow(
                color: Color(0x5534DDE1),
                blurRadius: 28,
                offset: Offset(0, 11)),
          ],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              transform: Matrix4.translationValues(
                  _gardenPointer.dx * -16, _gardenPointer.dy * -9, 0),
              child: Transform.scale(
                scale: 1.05,
                child: Image.asset('assets/employee_crystal_terrarium.png',
                    fit: BoxFit.cover),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 700),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: healthy
                      ? const [Color(0x18020D1B), Color(0xC9061524)]
                      : const [Color(0x70404A68), Color(0xE60A1322)],
                  stops: const [.36, 1],
                ),
              ),
            ),
            if (!healthy) Container(color: const Color(0x4048526E)),
            GardenAmbience(
              animation: _celebrationController,
              healthy: healthy,
              level: gardenZones.clamp(1, 6),
              streak: thriving ? 5 : (healthy ? 3 : 0),
            ),
            Positioned(
              left: 20,
              right: 20,
              top: 18,
              child: Row(children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xE8132D27),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: const Icon(Icons.diamond_rounded,
                      color: Color(0xFF75F4EF), size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('BRANCH CRYSTAL BIOSPHERE',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                              shadows: [Shadow(blurRadius: 8)])),
                      Text('$branchDisplayName · Shared living ecosystem',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              shadows: [Shadow(blurRadius: 6)])),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                  decoration: BoxDecoration(
                    color: const Color(0xDA102C28),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Column(children: [
                    Text('$healthScore%',
                        style: const TextStyle(
                            color: Color(0xFF75F4EF),
                            fontSize: 18,
                            fontWeight: FontWeight.w900)),
                    const Text('BIOSPHERE HEALTH',
                        style: TextStyle(color: Colors.white70, fontSize: 8)),
                  ]),
                ),
              ]),
            ),
            Positioned(
              left: 18,
              right: 18,
              bottom: 16,
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: const Color(0xE4071725),
                  borderRadius: BorderRadius.circular(17),
                  border: Border.all(color: Colors.white24),
                ),
                child: Column(children: [
                  Wrap(spacing: 10, runSpacing: 8, children: [
                    _gardenMetric(Icons.groups_rounded,
                        '$todayPresent / $total', 'Present today'),
                    _gardenMetric(
                        Icons.diamond_rounded, '$gardenZones', 'Crystal zones'),
                    _gardenMetric(Icons.cloud_rounded,
                        healthy ? 'Balanced' : 'Rain', 'Climate'),
                    _gardenMetric(Icons.pets_rounded,
                        thriving ? 'Awake' : 'Resting', 'Creatures'),
                  ]),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: LinearProgressIndicator(
                      value: attendanceRate.clamp(0.0, 1.0),
                      minHeight: 7,
                      color: const Color(0xFF62E9E4),
                      backgroundColor: Colors.white24,
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gardenMetric(IconData icon, String value, String label) => SizedBox(
        width: 145,
        child: Row(children: [
          Icon(icon, color: const Color(0xFF6CEBE7), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900)),
                Text(label,
                    style: const TextStyle(color: Colors.white60, fontSize: 9)),
              ],
            ),
          ),
        ]),
      );

  Widget _branchBookstoreNetwork() {
    final total = employees.length;
    final todayPresent = todayAttendance
        .where((record) => record.effectiveCheckIn.trim().isNotEmpty)
        .map((record) => record.employeeId)
        .toSet()
        .length;
    final stockedShelves = math.max(1, (total / 4).ceil());
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFFBF2), Color(0xFFF4E4BE)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE4C675)),
        boxShadow: const [
          BoxShadow(
              color: Color(0x12000000), blurRadius: 16, offset: Offset(0, 7)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFF183451),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.storefront_rounded,
                  color: Color(0xFFFFD56A)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('BRANCH BOOKSTORE NETWORK',
                      style: TextStyle(
                          color: Color(0xFF132D4A),
                          fontSize: 17,
                          fontWeight: FontWeight.w900)),
                  Text('$branchDisplayName · Team progress visualised',
                      style:
                          const TextStyle(color: Colors.black54, fontSize: 11)),
                ],
              ),
            ),
            _networkBadge('$todayPresent', 'CUSTOMERS'),
            const SizedBox(width: 8),
            _networkBadge('$total', 'TEAM BOOKS'),
          ]),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final visibleShelves = math.min(stockedShelves, 9);
              final width = math.max(
                  104.0,
                  (constraints.maxWidth - (visibleShelves - 1) * 9) /
                      visibleShelves);
              return Wrap(
                spacing: 9,
                runSpacing: 9,
                children: List.generate(
                  visibleShelves,
                  (index) => _networkShelf(width, index),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Text(
            '$stockedShelves active shelves earned from $total employees. Attendance brings customers into the branch store.',
            style: const TextStyle(
                color: Color(0xFF526272),
                fontSize: 11,
                fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _networkBadge(String value, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFD7BE82)),
        ),
        child: Column(children: [
          Text(value,
              style: const TextStyle(
                  color: Color(0xFF173957),
                  fontSize: 16,
                  fontWeight: FontWeight.w900)),
          Text(label,
              style: const TextStyle(
                  color: Color(0xFF6E7780),
                  fontSize: 8,
                  fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _networkShelf(double width, int index) {
    const colors = [
      Color(0xFFC95757),
      Color(0xFF315F91),
      Color(0xFFD19A38),
      Color(0xFF438166),
      Color(0xFF79518E),
    ];
    return Container(
      width: width,
      height: 72,
      padding: const EdgeInsets.fromLTRB(8, 9, 8, 7),
      decoration: BoxDecoration(
        color: const Color(0xFF8C572F),
        borderRadius: BorderRadius.circular(9),
        boxShadow: const [
          BoxShadow(
              color: Color(0x22000000), blurRadius: 5, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(
                6,
                (book) => Expanded(
                  child: Container(
                    height: 28.0 + ((index + book) % 4) * 4,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      color: colors[(index + book) % colors.length],
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(2)),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(height: 5, color: const Color(0xFF5E351D)),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _branchUpcomingEvents({
    required bool birthday,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final events = <Map<String, dynamic>>[];
    for (final employee in employees) {
      final original = birthday ? employee.birthday : employee.joiningDate;
      if (original == null || (!birthday && !original.isBefore(today))) {
        continue;
      }
      DateTime occurrence(int year) {
        final lastDay = DateTime(year, original.month + 1, 0).day;
        return DateTime(
            year, original.month, original.day.clamp(1, lastDay).toInt());
      }

      var next = occurrence(today.year);
      if (next.isBefore(today)) next = occurrence(today.year + 1);
      final days = next.difference(today).inDays;
      if (days <= 3) {
        events.add({
          'employee': employee,
          'date': next,
          'days': days,
          'years': birthday ? null : next.year - original.year,
        });
      }
    }
    events.sort((a, b) => (a['date'] as DateTime).compareTo(b['date']));
    return events;
  }

  Widget _branchCelebrationPanels() {
    final birthdays = _branchUpcomingEvents(birthday: true);
    final anniversaries = _branchUpcomingEvents(birthday: false);
    return LayoutBuilder(builder: (context, constraints) {
      final stacked = constraints.maxWidth < 760;
      final birthdayPanel = _celebrationPanel(
        title: 'Upcoming Birthdays',
        subtitle: 'Celebrations in the next 3 days',
        icon: Icons.cake_outlined,
        color: const Color(0xFF69BFFF),
        events: birthdays,
        birthday: true,
      );
      final anniversaryPanel = _celebrationPanel(
        title: 'Work Anniversaries',
        subtitle: 'Milestones in the next 3 days',
        icon: Icons.workspace_premium_outlined,
        color: const Color(0xFF243B8F),
        events: anniversaries,
        birthday: false,
      );
      if (stacked) {
        return Column(children: [
          birthdayPanel,
          const SizedBox(height: 14),
          anniversaryPanel,
        ]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: birthdayPanel),
        const SizedBox(width: 16),
        Expanded(child: anniversaryPanel),
      ]);
    });
  }

  Widget _celebrationPanel({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required List<Map<String, dynamic>> events,
    required bool birthday,
  }) {
    final content = Container(
      constraints: const BoxConstraints(minHeight: 154),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, color.withValues(alpha: .07)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: .45), width: 1.3),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0D000000), blurRadius: 14, offset: Offset(0, 5)),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 11),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w900)),
              Text(subtitle,
                  style: const TextStyle(fontSize: 11, color: Colors.black54)),
            ]),
          ),
          if (events.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text('${events.length}',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w900)),
            ),
        ]),
        const SizedBox(height: 12),
        if (events.isEmpty)
          const Text('No upcoming celebrations',
              style: TextStyle(color: Colors.black54))
        else
          ...events.map((event) {
            final employee = event['employee'] as Employee;
            final days = event['days'] as int;
            final timing = days == 0
                ? 'Today'
                : days == 1
                    ? 'Tomorrow'
                    : 'In $days days';
            return InkWell(
              onTap: () => _showCelebrationPopup(event, birthday: birthday),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Text(birthday ? '🎂' : '🎉',
                      style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(employee.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  Text(timing,
                      style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: FontWeight.w800)),
                ]),
              ),
            );
          }),
      ]),
    );
    if (events.isEmpty) return content;
    return AnimatedBuilder(
      animation: _celebrationController,
      child: content,
      builder: (context, child) => Transform.scale(
        scale: .995 +
            ((math.sin(_celebrationController.value * math.pi * 2) + 1) / 2) *
                .005,
        child: child,
      ),
    );
  }

  Future<void> _showCelebrationPopup(
    Map<String, dynamic> event, {
    required bool birthday,
  }) {
    final employee = event['employee'] as Employee;
    final years = event['years'] as int?;
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Celebration',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (context, animation, secondaryAnimation) => Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 390,
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 30,
                    offset: Offset(0, 12)),
              ],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(birthday ? '🎈  🎂  🎈' : '🎊  🏆  🎊',
                  style: const TextStyle(fontSize: 34)),
              const SizedBox(height: 18),
              Text(
                birthday ? 'Happy Birthday!' : 'Work Anniversary!',
                style: TextStyle(
                  color: birthday
                      ? const Color(0xFF69BFFF)
                      : const Color(0xFF243B8F),
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              Text(employee.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                birthday
                    ? 'Wishing you a wonderful celebration from everyone at NEW COMPANY.'
                    : 'Congratulations on ${years ?? ''} wonderful year${years == 1 ? '' : 's'} with NEW COMPANY!',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.black54, height: 1.45),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () {
                  Navigator.pop(context);
                  Future<void>.delayed(const Duration(milliseconds: 120), () {
                    if (mounted) {
                      _showFullScreenCelebration(
                        employee,
                        birthday: birthday,
                        years: years,
                      );
                    }
                  });
                },
                child: const Text('Celebrate'),
              ),
            ]),
          ),
        ),
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved =
            CurvedAnimation(parent: animation, curve: Curves.elasticOut);
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: curved, child: child),
        );
      },
    );
  }

  Future<void> _showFullScreenCelebration(
    Employee employee, {
    required bool birthday,
    int? years,
  }) {
    final colors = birthday
        ? const [Color(0xFF69BFFF), Color(0xFF94D6FF), Color(0xFFC8ECFF)]
        : const [Color(0xFF243B8F), Color(0xFF315AD9), Color(0xFF73D6AE)];
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close celebration',
      barrierColor: Colors.black87,
      transitionDuration: const Duration(milliseconds: 500),
      pageBuilder: (dialogContext, animation, secondaryAnimation) => Material(
        color: Colors.transparent,
        child: AnimatedBuilder(
          animation: _celebrationController,
          builder: (context, _) {
            final progress = _celebrationController.value;
            return LayoutBuilder(builder: (context, constraints) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        radius: 1.15,
                        colors: [
                          colors[1].withValues(alpha: .92),
                          colors[0].withValues(alpha: .96),
                          const Color(0xFF170B2B),
                        ],
                      ),
                    ),
                  ),
                  for (var index = 0; index < 36; index++)
                    Positioned(
                      left: ((index * 83.0) % constraints.maxWidth),
                      top: (((progress + (index * .071)) % 1) *
                              (constraints.maxHeight + 80)) -
                          50,
                      child: Transform.rotate(
                        angle: progress * math.pi * 2 + index,
                        child: Text(
                          const ['🎉', '✨', '🎊', '⭐', '🎈'][index % 5],
                          style: TextStyle(fontSize: 18.0 + (index % 4) * 5),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 24,
                    top: 24,
                    child: Transform.translate(
                      offset: Offset(0, math.sin(progress * math.pi * 2) * 12),
                      child: const Text('🎈', style: TextStyle(fontSize: 72)),
                    ),
                  ),
                  Positioned(
                    right: 24,
                    top: 50,
                    child: Transform.translate(
                      offset: Offset(
                          0, math.sin((progress * math.pi * 2) + 2) * 12),
                      child: const Text('🎈', style: TextStyle(fontSize: 72)),
                    ),
                  ),
                  Center(
                    child: Transform.scale(
                      scale: .98 +
                          ((math.sin(progress * math.pi * 2) + 1) / 2) * .02,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 720),
                        margin: const EdgeInsets.all(28),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 34, vertical: 38),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .94),
                          borderRadius: BorderRadius.circular(36),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: .8),
                              width: 2),
                          boxShadow: const [
                            BoxShadow(
                                color: Color(0x55000000),
                                blurRadius: 40,
                                offset: Offset(0, 18)),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(birthday ? '🎂' : '🏆',
                                style: const TextStyle(fontSize: 76)),
                            const SizedBox(height: 14),
                            Text(
                              birthday
                                  ? 'HAPPY BIRTHDAY'
                                  : 'HAPPY WORK ANNIVERSARY',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: colors[0],
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              employee.name.toUpperCase(),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFF20242D),
                                fontSize: 32,
                                height: 1.1,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              birthday
                                  ? 'Wishing you happiness, success and a wonderful year ahead!'
                                  : 'Celebrating ${years ?? ''} amazing year${years == 1 ? '' : 's'} together. Thank you for being part of NEW COMPANY!',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 16,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 24),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: colors[0],
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 24, vertical: 14),
                              ),
                              onPressed: () => Navigator.pop(dialogContext),
                              icon: const Icon(Icons.favorite),
                              label: const Text('Thank You'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 18,
                    top: 18,
                    child: IconButton.filledTonal(
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ],
              );
            });
          },
        ),
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved =
            CurvedAnimation(parent: animation, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: curved, child: child),
        );
      },
    );
  }

  Widget _branchPeriodSelector() {
    final currentYear = DateTime.now().year;
    final years = List.generate(8, (index) => currentYear + 1 - index);
    if (!years.contains(attendanceMonth.year)) years.add(attendanceMonth.year);
    years.sort((a, b) => b.compareTo(a));
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        SizedBox(
          width: 170,
          child: DropdownButtonFormField<int>(
            initialValue: attendanceMonth.month,
            decoration: const InputDecoration(
              labelText: 'Month',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: List.generate(
              12,
              (index) => DropdownMenuItem(
                value: index + 1,
                child:
                    Text(DateFormat('MMMM').format(DateTime(2000, index + 1))),
              ),
            ),
            onChanged: (value) {
              if (value != null) {
                setState(() =>
                    attendanceMonth = DateTime(attendanceMonth.year, value));
              }
            },
          ),
        ),
        SizedBox(
          width: 130,
          child: DropdownButtonFormField<int>(
            initialValue: attendanceMonth.year,
            decoration: const InputDecoration(
              labelText: 'Year',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: years
                .map((year) => DropdownMenuItem(
                      value: year,
                      child: Text(year.toString()),
                    ))
                .toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() =>
                    attendanceMonth = DateTime(value, attendanceMonth.month));
              }
            },
          ),
        ),
      ],
    );
  }

  int? _branchClockMinutes(String value) {
    final parts = value.trim().split(':');
    if (parts.length < 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return null;
    return hour * 60 + minute;
  }

  String _durationText(int minutes) {
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;
    return remainder == 0 ? '$hours hr' : '$hours hr $remainder min';
  }

  Future<void> _showMonthlyAttendanceDetails({
    required String title,
    required List<AttendanceRecord> records,
    required bool late,
  }) async {
    final rosterByEmployeeDate = <String, Map<String, dynamic>>{};
    if (late && records.isNotEmpty) {
      final ids = records.map((record) => record.employeeId).toSet();
      final start = DateTime(attendanceMonth.year, attendanceMonth.month);
      final end = DateTime(attendanceMonth.year, attendanceMonth.month + 1);
      final results = await Future.wait(ids.map((id) =>
          SupabaseService.getDailyRosters(
              branchId: branch?.branchId ?? branchId,
              employeeId: id,
              start: start,
              end: end)));
      for (final rows in results) {
        for (final row in rows) {
          final key = '${row['employee_id'].toString().toUpperCase()}|'
              '${row['roster_date'].toString().split('T').first}';
          rosterByEmployeeDate[key] = row;
        }
      }
    }
    if (!mounted) return;

    final grouped = <String, List<AttendanceRecord>>{};
    for (final record in records) {
      grouped.putIfAbsent(record.employeeId, () => []).add(record);
    }
    final ids = grouped.keys.toList()
      ..sort((a, b) {
        final aName = service.findEmployee(a)?.name ?? a;
        final bName = service.findEmployee(b)?.name ?? b;
        return aName.toLowerCase().compareTo(bName.toLowerCase());
      });

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: .72,
        minChildSize: .45,
        maxChildSize: .94,
        builder: (context, controller) => Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(children: [
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.black12,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 14),
            Row(children: [
              Icon(late ? Icons.schedule : Icons.cancel_outlined,
                  color: late ? Colors.orange : Colors.red),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$title · ${DateFormat('MMMM yyyy').format(attendanceMonth)}',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w900),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(sheetContext),
                icon: const Icon(Icons.close),
              ),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: ids.isEmpty
                  ? const Center(child: Text('No attendance records found.'))
                  : ListView.separated(
                      controller: controller,
                      itemCount: ids.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final id = ids[index];
                        final employeeRecords = grouped[id]!
                          ..sort((a, b) => a.date.compareTo(b.date));
                        final employee = service.findEmployee(id);
                        final name = employee?.name ?? id;
                        return ExpansionTile(
                          tilePadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          leading: EmployeePhoto(
                            name: name,
                            photoUrl: employee?.photoUrl,
                            radius: 18,
                          ),
                          title: Text(name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(late
                              ? '${employeeRecords.length} late occurrence${employeeRecords.length == 1 ? '' : 's'}'
                              : '${employeeRecords.length} absent day${employeeRecords.length == 1 ? '' : 's'}'),
                          children: employeeRecords.map((record) {
                            String detail;
                            if (late) {
                              final key = '${record.employeeId.toUpperCase()}|'
                                  '${DateFormat('yyyy-MM-dd').format(record.date)}';
                              final shiftStart = _branchClockMinutes(
                                  rosterByEmployeeDate[key]?['shift_start']
                                          ?.toString() ??
                                      '');
                              final actual =
                                  _branchClockMinutes(record.effectiveCheckIn);
                              final minutes =
                                  actual != null && shiftStart != null
                                      ? (actual - shiftStart).clamp(0, 1440)
                                      : null;
                              detail = minutes == null
                                  ? 'Check-in ${record.effectiveCheckIn.isEmpty ? 'not recorded' : record.effectiveCheckIn} · late duration unavailable'
                                  : 'Check-in ${record.effectiveCheckIn} · ${_durationText(minutes)} late';
                            } else {
                              detail = 'Absent';
                            }
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.calendar_today_outlined,
                                  size: 18),
                              title: Text(DateFormat('EEE, dd MMM yyyy')
                                  .format(record.date)),
                              trailing: Text(detail,
                                  style: TextStyle(
                                      color: late ? Colors.orange : Colors.red,
                                      fontWeight: FontWeight.w700)),
                            );
                          }).toList(),
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }

  // ==========================================================================
  // LIVE EMPLOYEES
  // ==========================================================================

  Widget _dashboardAttendanceRegister() {
    final resolvedBranchId = branch?.branchId ?? branchId;
    return FutureBuilder<List<dynamic>>(
      future: Future.wait<dynamic>(
          [_liveBranchEmployees(), _branchMonthAttendance()]),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
              height: 280, child: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return _panel(
              'Monthly Attendance Register',
              Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('Unable to load register: ${snapshot.error}')));
        }
        final staff = List<Map<String, dynamic>>.from(snapshot.data![0] as List)
          ..sort(
            (a, b) => _liveEmployeeId(a)
                .trim()
                .toUpperCase()
                .compareTo(_liveEmployeeId(b).trim().toUpperCase()),
          );
        final ids = staff
            .map(_liveEmployeeId)
            .map((id) => id.trim().toUpperCase())
            .toSet();
        final rows = List<Map<String, dynamic>>.from(snapshot.data![1] as List)
            .where((row) {
          final date =
              DateTime.tryParse(row['attendance_date']?.toString() ?? '');
          final id = row['employee_id']?.toString().trim().toUpperCase() ?? '';
          return date != null &&
              date.year == attendanceMonth.year &&
              date.month == attendanceMonth.month &&
              ids.contains(id);
        }).toList();
        return _panel(
            'Monthly Attendance Register',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(
                        '${DateFormat('MMMM yyyy').format(attendanceMonth)} • ${staff.length} employees',
                        style: const TextStyle(fontWeight: FontWeight.w600))),
                OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                          context: context,
                          initialDate: attendanceMonth,
                          firstDate: DateTime(2022),
                          lastDate: DateTime(DateTime.now().year + 2),
                          helpText: 'Select register month');
                      if (picked != null && mounted) {
                        setState(() {
                          attendanceMonth = DateTime(picked.year, picked.month);
                          _attendanceMonthFuture = null;
                          _attendanceMonthFutureKey = null;
                        });
                      }
                    },
                    icon: const Icon(Icons.calendar_month, size: 18),
                    label: const Text('Change Month')),
              ]),
              const SizedBox(height: 8),
              const Wrap(spacing: 12, runSpacing: 4, children: [
                Text('✓ = Present', style: TextStyle(fontSize: 10)),
                Text('L = Late', style: TextStyle(fontSize: 10)),
                Text('O = Off', style: TextStyle(fontSize: 10)),
                Text('MC = Medical', style: TextStyle(fontSize: 10)),
                Text('AL/PL/EL = Leave', style: TextStyle(fontSize: 10)),
                Text('PH = Public Holiday', style: TextStyle(fontSize: 10))
              ]),
              const SizedBox(height: 10),
              SizedBox(height: 350, child: _dashboardRegisterGrid(staff, rows)),
            ]));
      },
    );
  }

  Widget _dashboardRegisterGrid(
      List<Map<String, dynamic>> staff, List<Map<String, dynamic>> rows) {
    final days =
        DateUtils.getDaysInMonth(attendanceMonth.year, attendanceMonth.month);
    final records = <String, Map<int, Map<String, dynamic>>>{};
    for (final row in rows) {
      final id = row['employee_id']?.toString().trim().toUpperCase() ?? '';
      final date = DateTime.tryParse(row['attendance_date']?.toString() ?? '');
      if (id.isNotEmpty && date != null) {
        records.putIfAbsent(id, () => {})[date.day] = row;
      }
    }
    Widget cell(String value, double width,
            {bool header = false, Color? color}) =>
        Container(
            width: width,
            height: header ? 43 : 34,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
                color: header ? const Color(0xFFF0F1F3) : Colors.white,
                border: const Border(
                    right: BorderSide(color: Colors.black54, width: .5),
                    bottom: BorderSide(color: Colors.black54, width: .5))),
            child: Text(value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: header ? 8 : 9,
                    fontWeight: header ? FontWeight.w800 : FontWeight.w700,
                    color: color)));
    final header = Row(mainAxisSize: MainAxisSize.min, children: [
      cell('NAME', 155, header: true),
      cell('ID', 72, header: true),
      for (var day = 1; day <= days; day++)
        cell(
            '${DateFormat('E').format(DateTime(attendanceMonth.year, attendanceMonth.month, day))[0]}\n$day',
            28,
            header: true),
      cell('✓', 30, header: true),
      cell('L', 30, header: true),
      cell('O', 30, header: true),
      cell('LV', 30, header: true),
      cell('DS', 30, header: true)
    ]);
    return Container(
        decoration: BoxDecoration(border: Border.all(color: Colors.black87)),
        child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
                height: 348,
                child: Column(children: [
                  header,
                  Expanded(
                      child: SingleChildScrollView(
                          child: Column(
                              children: staff.map((employee) {
                    final id = _liveEmployeeId(employee).trim().toUpperCase();
                    final employeeRows =
                        records[id] ?? const <int, Map<String, dynamic>>{};
                    final codes = <String>[
                      for (var day = 1; day <= days; day++)
                        _dashboardStatusCode(employeeRows[day])
                    ];
                    final p = codes.where((c) => c == '✓').length;
                    final l = codes.where((c) => c == 'L' || c == 'L/E').length;
                    final o = codes.where((c) => c == 'O').length;
                    final lv = codes
                        .where((c) => const {
                              'MC',
                              'AL',
                              'PL',
                              'EL',
                              'PH',
                              'PH-OFF',
                              'PH-SPL',
                              'PH-GANTI',
                              'UL-UNPAID',
                              'U'
                            }.contains(c))
                        .length;
                    return InkWell(
                        onTap: () => setState(() => selectedPage = 1),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          cell(employee['name']?.toString() ?? id, 155),
                          cell(id, 72),
                          for (final code in codes)
                            cell(
                              code,
                              28,
                              color: code.isEmpty
                                  ? null
                                  : code == '✓'
                                      ? const Color(0xFF15965D)
                                      : const Color(0xFFD32F2F),
                            ),
                          cell('$p', 30),
                          cell('$l', 30),
                          cell('$o', 30),
                          cell('$lv', 30),
                          cell('${p + l}', 30)
                        ]));
                  }).toList())))
                ]))));
  }

  String _dashboardStatusCode(Map<String, dynamic>? row) {
    final status = row?['status']?.toString().trim().toUpperCase() ?? '';
    return const {
          'PRESENT': '✓',
          'LATE': 'L',
          'LATE + EARLY OUT': 'L/E',
          'EARLY OUT': 'EO',
          'OFF': 'O',
          'UL-UNPAID': 'UL-UNPAID',
          'UNPAID': 'U'
        }[status] ??
        status;
  }

  String _liveEmployeeId(
    Map<String, dynamic> employee,
  ) {
    return (employee['employee_id'] ?? employee['id'] ?? '').toString();
  }

  bool _liveIsActive(
    Map<String, dynamic> employee,
  ) {
    final value = employee['is_active'];

    if (value is bool) {
      return value;
    }

    return value?.toString().toLowerCase() == 'true';
  }

  String _liveEmploymentStatus(Map<String, dynamic> employee) {
    final status =
        employee['employment_status']?.toString().trim().toLowerCase();
    if (const {'active', 'vacation', 'transferred', 'resigned'}
        .contains(status)) {
      return status!;
    }
    return _liveIsActive(employee) ? 'active' : 'resigned';
  }

  String _liveEmploymentStatusLabel(Map<String, dynamic> employee) =>
      switch (_liveEmploymentStatus(employee)) {
        'vacation' => 'Vacation',
        'transferred' => 'Transferred',
        'resigned' => 'Resigned',
        _ => 'Active',
      };

  // ==========================================================================
  // ATTENDANCE PAGE
  // ==========================================================================

  Widget _attendancePage() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _liveBranchEmployees(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: Colors.red,
                    size: 45,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Unable to load employees:\n${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 15),
                  OutlinedButton.icon(
                    onPressed: _refreshEmployees,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }

        final allAttendanceEmployees = snapshot.data ?? [];
        final attendanceQuery = _attendanceSearch.trim().toLowerCase();
        final liveEmployees = attendanceQuery.isEmpty
            ? allAttendanceEmployees
            : allAttendanceEmployees.where((employee) {
                return [
                  employee['employee_id'],
                  employee['name'],
                  employee['department'],
                  employee['designation'],
                ].any((value) =>
                    value?.toString().toLowerCase().contains(attendanceQuery) ==
                    true);
              }).toList();

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Attendance',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${allAttendanceEmployees.length} attendance employees for $branchDisplayName',
                style: const TextStyle(
                  color: Colors.black54,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  const Text(
                    'Attendance Month: ',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: attendanceMonth,
                        firstDate: DateTime(2022),
                        lastDate: DateTime(
                          DateTime.now().year + 2,
                        ),
                        helpText: 'Select any date in the attendance month',
                      );

                      if (picked != null && mounted) {
                        setState(() {
                          attendanceMonth = DateTime(
                            picked.year,
                            picked.month,
                          );
                        });
                      }
                    },
                    icon: const Icon(
                      Icons.calendar_month,
                    ),
                    label: Text(
                      DateFormat(
                        'MMMM yyyy',
                      ).format(attendanceMonth),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text(
                    'Daily Summary: ',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: selectedAttendanceDate,
                        firstDate: DateTime(2022),
                        lastDate: DateTime(DateTime.now().year + 2),
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          selectedAttendanceDate = picked;
                          _attendanceDateFuture = null;
                          _attendanceDateFutureKey = null;
                        });
                      }
                    },
                    icon: const Icon(Icons.today_outlined),
                    label: Text(DateFormat('dd MMM yyyy')
                        .format(selectedAttendanceDate)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _dailyAttendanceSummary(allAttendanceEmployees),
              const SizedBox(height: 12),
              TextField(
                controller: _attendanceSearchController,
                onChanged: (value) => setState(() => _attendanceSearch = value),
                decoration: InputDecoration(
                  hintText:
                      'Search attendance employee by name, ID or department',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _attendanceSearch.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _attendanceSearchController.clear();
                            setState(() => _attendanceSearch = '');
                          },
                          icon: const Icon(Icons.close),
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _panel(
                'Select Employee',
                liveEmployees.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No employees matched branch: '
                          '$branchId',
                        ),
                      )
                    : Column(
                        children: liveEmployees.map(
                          (employee) {
                            final name =
                                employee['name']?.toString() ?? 'Employee';

                            final id = _liveEmployeeId(
                              employee,
                            );

                            final department =
                                employee['department']?.toString() ?? '';

                            final active = _liveIsActive(
                              employee,
                            );

                            return ListTile(
                              leading: EmployeePhoto(
                                name: name,
                                photoUrl: employee['photo_url']?.toString(),
                                radius: 20,
                                backgroundColor: const Color(0xFFE7F7EF),
                                foregroundColor: const Color(0xFF15965D),
                              ),
                              title: Text(
                                name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  id,
                                  department,
                                ]
                                    .where(
                                      (v) => v.isNotEmpty,
                                    )
                                    .join(' • '),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Chip(
                                    label: Text(
                                      active ? 'Active' : 'Inactive',
                                    ),
                                    backgroundColor: active
                                        ? const Color(
                                            0xFFE7F7EF,
                                          )
                                        : Colors.black12,
                                  ),
                                  const SizedBox(
                                    width: 8,
                                  ),
                                  const Icon(
                                    Icons.edit_calendar_outlined,
                                  ),
                                ],
                              ),
                              onTap: () => _openAttendanceSheet(
                                employee,
                              ),
                            );
                          },
                        ).toList(),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _dailyAttendanceSummary(List<Map<String, dynamic>> employees) {
    final resolvedBranchId = branch?.branchId ?? branchId;
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _branchDateAttendance(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
            height: 64,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        final visibleIds = employees
            .where(_liveIsActive)
            .map(_liveEmployeeId)
            .map((id) => id.trim().toUpperCase())
            .toSet();
        final rows = (snapshot.data ?? const <Map<String, dynamic>>[])
            .where((row) => visibleIds.contains(
                  row['employee_id']?.toString().trim().toUpperCase(),
                ))
            .toList();
        final presentIds = <String>{};
        final lateIds = <String>{};
        for (final row in rows) {
          final id = row['employee_id']?.toString().trim().toUpperCase() ?? '';
          final status = row['status']?.toString().trim().toLowerCase() ?? '';
          final hasWork =
              row['working_in']?.toString().trim().isNotEmpty == true &&
                  row['working_out']?.toString().trim().isNotEmpty == true;
          if (status == 'late') {
            lateIds.add(id);
          } else if (status == 'present' || (status.isEmpty && hasWork)) {
            presentIds.add(id);
          }
        }
        final activeCount = employees.where(_liveIsActive).length;
        final absent = (activeCount - presentIds.length - lateIds.length)
            .clamp(0, activeCount);
        return Row(
          children: [
            Expanded(
                child: _summaryCard(
                    'Present', presentIds.length, const Color(0xFF15965D))),
            const SizedBox(width: 10),
            Expanded(child: _summaryCard('Absent', absent, Colors.red)),
            const SizedBox(width: 10),
            Expanded(
                child: _summaryCard('Late', lateIds.length, Colors.orange)),
          ],
        );
      },
    );
  }

  Widget _summaryCard(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: .25)),
      ),
      child: Row(
        children: [
          Text('$count',
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  // ==========================================================================
  // OPEN ATTENDANCE DIALOG
  // ==========================================================================

  Future<void> _openAttendanceSheet(
    Map<String, dynamic> employee,
  ) async {
    final employeeId = _liveEmployeeId(employee);
    final employeeName = employee['name']?.toString() ?? 'Employee';
    final resolvedBranchId = branch?.branchId ?? branchId;
    final activityId = await SupabaseService.startBranchActivity(
      branchId: isFrnSession
          ? service.currentUser?.branchId ??
              service.currentUser?.username ??
              '$resolvedBranchId FRN'
          : resolvedBranchId,
      action: 'ATTENDANCE_OPENED',
      employeeId: employeeId,
      employeeName: employeeName,
      details: {
        'month': DateFormat('yyyy-MM').format(attendanceMonth),
      },
    );

    if (!mounted) return;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) {
        return AttendanceDialog(
          employee: employee,
          month: attendanceMonth,
          branchId: branchId,
          editable: _canEditAttendance,
          showSubmitButton: _canSubmitAttendance,
        );
      },
    );

    await SupabaseService.closeBranchActivity(activityId);

    if (mounted) {
      _refreshAttendanceCache();
      setState(() {});
    }
  }

  // ==========================================================================
  // ATTENDANCE TILE
  // ==========================================================================

  Widget _attendanceTile(
    AttendanceRecord record,
  ) {
    final employee = service.employeeById(
      record.employeeId,
    );

    Color color;

    switch (record.status) {
      case 'Present':
        color = const Color(0xFF15965D);
        break;
      case 'Late':
        color = Colors.orange;
        break;
      case 'Absent':
        color = Colors.red;
        break;
      default:
        color = Colors.grey;
    }

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(
        bottom: 8,
      ),
      child: ListTile(
        leading: EmployeePhoto(
          name: employee?.name ?? record.employeeId,
          photoUrl: employee?.photoUrl,
          radius: 20,
          backgroundColor: color.withValues(alpha: .12),
          foregroundColor: color,
          borderColor: color.withValues(alpha: .35),
        ),
        title: Text(
          employee?.name ?? record.employeeId,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          '${record.employeeId}\n'
          '${DateFormat('dd MMM yyyy').format(record.date)} • '
          '${record.checkIn} - ${record.checkOut}',
        ),
        isThreeLine: true,
        trailing: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(
              20,
            ),
          ),
          child: Text(
            record.status,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================================================
  // EMPLOYEES
  // ==========================================================================

  Widget _employeesPage() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _liveAllBranchEmployees(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: Colors.red,
                    size: 45,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Unable to load employees:\n'
                    '${snapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 15),
                  OutlinedButton.icon(
                    onPressed: _refreshEmployees,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            ),
          );
        }

        final allEmployees = snapshot.data ?? [];
        final search = _employeeSearch.trim().toLowerCase();
        final statusCounts = <String, int>{
          'all': allEmployees.length,
          for (final status in const [
            'active',
            'vacation',
            'transferred',
            'resigned'
          ])
            status: allEmployees
                .where((employee) => _liveEmploymentStatus(employee) == status)
                .length,
        };
        final statusEmployees = _employeeStatusFilter == 'all'
            ? allEmployees
            : allEmployees
                .where((employee) =>
                    _liveEmploymentStatus(employee) == _employeeStatusFilter)
                .toList();
        final liveEmployees = (search.isEmpty
            ? List<Map<String, dynamic>>.from(statusEmployees)
            : statusEmployees.where((employee) {
                return [
                  employee['employee_id'],
                  employee['name'],
                  employee['department'],
                  employee['designation'],
                  employee['email'],
                ].any((value) =>
                    value?.toString().toLowerCase().contains(search) == true);
              }).toList())
          ..sort(
            (a, b) => _liveEmployeeId(a)
                .trim()
                .toUpperCase()
                .compareTo(_liveEmployeeId(b).trim().toUpperCase()),
          );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Branch Employees',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _refreshEmployees,
                    tooltip: 'Refresh approved employees',
                    icon: const Icon(Icons.refresh),
                  ),
                  const SizedBox(width: 6),
                  if (_canRegisterEmployees) FilledButton.icon(
                    onPressed: _showAddBranchEmployee,
                    icon: const Icon(Icons.person_add_alt_1),
                    label: const Text('Request Employee'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${allEmployees.length} employees assigned to $branchDisplayName',
                style: const TextStyle(
                  color: Colors.black54,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: const [
                  ('all', 'All', Icons.people_outline),
                  ('active', 'Active', Icons.check_circle_outline),
                  ('vacation', 'Vacation', Icons.beach_access_outlined),
                  ('transferred', 'Transferred', Icons.swap_horiz),
                  ('resigned', 'Resigned', Icons.person_off_outlined),
                ].map((filter) {
                  final selected = _employeeStatusFilter == filter.$1;
                  return FilterChip(
                    selected: selected,
                    showCheckmark: false,
                    selectedColor: const Color(0xFF173A78),
                    avatar: Icon(filter.$3,
                        size: 17,
                        color:
                            selected ? Colors.white : const Color(0xFF526078)),
                    label: Text(
                      '${filter.$2} (${statusCounts[filter.$1] ?? 0})',
                    ),
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : const Color(0xFF39445A),
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => setState(
                      () => _employeeStatusFilter = filter.$1,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _employeeSearchController,
                onChanged: (value) => setState(() => _employeeSearch = value),
                decoration: InputDecoration(
                  hintText:
                      'Search employee by name, ID, department or designation',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _employeeSearch.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _employeeSearchController.clear();
                            setState(() => _employeeSearch = '');
                          },
                          icon: const Icon(Icons.close),
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _panel(
                'Employee List',
                liveEmployees.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            'No employees match your search.',
                          ),
                        ),
                      )
                    : Column(
                        children: liveEmployees.map(
                          (employee) {
                            final name =
                                employee['name']?.toString() ?? 'Employee';

                            final id = _liveEmployeeId(
                              employee,
                            );

                            final department =
                                employee['department']?.toString() ?? '';

                            final status = _liveEmploymentStatus(employee);
                            final statusColor = switch (status) {
                              'vacation' => const Color(0xFFE08A00),
                              'transferred' => const Color(0xFF3567B7),
                              'resigned' => const Color(0xFFC13B3B),
                              _ => const Color(0xFF168653),
                            };

                            return ListTile(
                              leading: EmployeePhoto(
                                name: name,
                                photoUrl: employee['photo_url']?.toString(),
                                radius: 20,
                                backgroundColor: const Color(0xFFE7F7EF),
                                foregroundColor: const Color(0xFF15965D),
                              ),
                              title: Text(
                                name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  id,
                                  department,
                                ]
                                    .where(
                                      (v) => v.isNotEmpty,
                                    )
                                    .join(' • '),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Chip(
                                    label: Text(
                                        _liveEmploymentStatusLabel(employee)),
                                    labelStyle: TextStyle(color: statusColor),
                                    backgroundColor:
                                        statusColor.withValues(alpha: .10),
                                    side: BorderSide(
                                      color: statusColor.withValues(alpha: .35),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'View employee identity',
                                    onPressed: () =>
                                        _showBranchEmployeeIdentity(employee),
                                    icon: const Icon(Icons.visibility_outlined),
                                  ),
                                  if (_canEditEmployees) IconButton(
                                    tooltip: 'Edit employee',
                                    onPressed: () =>
                                        _showEditBranchEmployee(employee),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                ],
                              ),
                            );
                          },
                        ).toList(),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showAddBranchEmployee() async {
    await _showBranchEmployeeEditor();
  }

  Future<void> _showEditBranchEmployee(
    Map<String, dynamic> employee,
  ) async {
    await _showBranchEmployeeEditor(employee: employee);
  }

  Future<void> _showBranchEmployeeIdentity(
    Map<String, dynamic> employee,
  ) async {
    final name = employee['name']?.toString().trim() ?? '';
    final employeeId = _liveEmployeeId(employee);
    final statusLabel = _liveEmploymentStatusLabel(employee);
    final statusColor = switch (_liveEmploymentStatus(employee)) {
      'vacation' => const Color(0xFFE08A00),
      'transferred' => const Color(0xFF3567B7),
      'resigned' => const Color(0xFFE45A5A),
      _ => const Color(0xFF2EAF6D),
    };
    final category = employee['is_management_staff'] == true
        ? 'Management Staff'
        : employee['is_temp_staff'] == true
            ? 'Temporary Staff'
            : employee['is_support_staff'] == true
                ? 'Support Staff'
                : employee['is_other_staff'] == true
                    ? 'Intern/Practical'
                    : 'Regular Staff';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFF3F7FF),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titlePadding: EdgeInsets.zero,
        title: Container(
          padding: const EdgeInsets.fromLTRB(24, 18, 18, 18),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF062D69), Color(0xFF174CA4)],
            ),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.badge_outlined,
                  color: Color(0xFF062D69), size: 30),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('NEW COMPANY SDN BHD',
                      style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5)),
                  const SizedBox(height: 3),
                  Text(name.isEmpty ? 'EMPLOYEE IDENTITY' : name.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: statusColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(statusLabel.toUpperCase(),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w900)),
            ),
          ]),
        ),
        content: SizedBox(
          width: 650,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Column(children: [
                    EmployeePhoto(
                      name: name,
                      photoUrl: employee['photo_url']?.toString(),
                      radius: 66,
                      borderColor: const Color(0xFF243B8F),
                    ),
                    const SizedBox(height: 9),
                    Text(employeeId.isEmpty ? '-' : employeeId,
                        style: const TextStyle(
                            color: Color(0xFF062D69),
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2)),
                    const Divider(height: 30),
                  ]),
                ),
                EmployeeProfileDetails(
                  employee: employee,
                  showSummary: false,
                ),
                _branchIdentityDetail('Employee ID', employeeId),
                _branchIdentityDetail('Name', employee['name']),
                _branchIdentityDetail('Designation', employee['designation']),
                _branchIdentityDetail('Department', employee['department']),
                _branchIdentityDetail('Email', employee['email']),
                _branchIdentityDetail('IC No.', employee['new_ic_no']),
                _branchIdentityDetail('Bank Code', employee['bank_code']),
                _branchIdentityDetail('Bank Account', employee['bank_account']),
                _branchIdentityDetail('EPF No.', employee['epf_no']),
                _branchIdentityDetail('SOCSO No.', employee['socso_no']),
                _branchIdentityDetail('Phone', employee['phone']),
                _branchIdentityDetail('Address', employee['address']),
                _branchIdentityDetail('Joining Date', employee['joining_date']),
                _branchIdentityDetail('Branch', employee['branch_id']),
                _branchIdentityDetail('Employee Category', category),
                _branchIdentityDetail('Status', statusLabel),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
        actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      ),
    );
  }

  Widget _branchIdentityDetail(String label, dynamic value) {
    return const SizedBox.shrink();
  }

  Future<void> _showBranchEmployeeEditor({
    Map<String, dynamic>? employee,
  }) async {
    final editing = employee != null;
    final employeeId = TextEditingController(
      text: employee?['employee_id']?.toString() ?? '',
    );
    final name = TextEditingController(
      text: employee?['name']?.toString() ?? '',
    );
    final designation = TextEditingController(
      text: employee?['designation']?.toString() ?? '',
    );
    final department = TextEditingController(
      text: employee?['department']?.toString() ?? '',
    );
    final email = TextEditingController(
      text: employee?['email']?.toString() ?? '',
    );
    final phone = TextEditingController(
      text: employee?['phone']?.toString() ?? '',
    );
    final newIcNo = TextEditingController(
      text: employee?['new_ic_no']?.toString() ?? '',
    );
    final bankCode = TextEditingController(
      text: employee?['bank_code']?.toString() ?? '',
    );
    final bankAccount = TextEditingController(
      text: employee?['bank_account']?.toString() ?? '',
    );
    final address = TextEditingController(
      text: employee?['address']?.toString() ?? '',
    );
    final employmentStatus = employee == null
        ? 'pending approval'
        : _liveEmploymentStatusLabel(employee);
    var joiningDate = DateTime.tryParse(
          employee?['joining_date']?.toString() ?? '',
        ) ??
        DateTime.now();
    var saving = false;
    String? error;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(editing ? 'Edit Employee' : 'Request New Employee'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (editing) ...[
                    TextFormField(
                      controller: employeeId,
                      enabled: false,
                      decoration:
                          const InputDecoration(labelText: 'Employee ID'),
                    ),
                    const SizedBox(height: 12),
                  ] else ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF2F6FC),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Admin will verify this information and assign the Employee ID after approval.',
                        style: TextStyle(color: Color(0xFF526078)),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Personal Information',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 10),
                  if (!editing) _branchEmployeeField(name, 'Full Name *', enabled: !saving),
                  _branchEmployeeField(designation, 'Designation',
                      enabled: !saving),
                  _branchEmployeeField(department, 'Department *',
                      enabled: !saving),
                  if (!editing) ...[
                  const SizedBox(height: 4),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Contact & Payment Details',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 10),
                  _branchEmployeeField(email, 'Email', enabled: !saving),
                  _branchEmployeeField(newIcNo, 'New IC No.', enabled: !saving),
                  _branchEmployeeField(bankCode, 'Bank Code', enabled: !saving),
                  _branchEmployeeField(bankAccount, 'Bank Account',
                      enabled: !saving),
                  _branchEmployeeField(phone, 'Phone', enabled: !saving),
                  _branchEmployeeField(address, 'Address', enabled: !saving),
                  const Divider(height: 26),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Employment Details',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 6),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Joining Date'),
                    subtitle:
                        Text(DateFormat('dd MMM yyyy').format(joiningDate)),
                    trailing: const Icon(Icons.calendar_month_outlined),
                    onTap: saving
                        ? null
                        : () async {
                            final picked = await showDatePicker(
                              context: dialogContext,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                              initialDate: joiningDate,
                            );
                            if (picked != null) {
                              setDialogState(() => joiningDate = picked);
                            }
                          },
                  ),
                  ],
                  if (editing)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.info_outline),
                      title: const Text('Employment Status'),
                      subtitle: const Text('Managed by the administrator'),
                      trailing: Chip(label: Text(employmentStatus)),
                    ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(error!,
                          style: const TextStyle(color: Colors.red)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final id = employeeId.text.trim().toUpperCase();
                      final employeeName = name.text.trim();
                      final employeeDepartment = department.text.trim();
                      if ((editing && id.isEmpty) ||
                          (!editing && employeeName.isEmpty) ||
                          employeeDepartment.isEmpty) {
                        setDialogState(() {
                          error = editing
                              ? 'Employee ID and department are required.'
                              : 'Full name and department are required.';
                        });
                        return;
                      }

                      setDialogState(() {
                        saving = true;
                        error = null;
                      });

                      final values = <String, dynamic>{
                        'name': employeeName,
                        'designation': designation.text.trim(),
                        'department': employeeDepartment,
                        'email': email.text.trim(),
                        'new_ic_no': newIcNo.text.trim(),
                        'bank_code': bankCode.text.trim(),
                        'bank_account': bankAccount.text.trim(),
                        'phone': phone.text.trim(),
                        'address': address.text.trim(),
                        'joining_date':
                            DateFormat('yyyy-MM-dd').format(joiningDate),
                      };

                      try {
                        if (editing) {
                          await NeonApi.jsonRequest(
                            '/api/branch-staff/${Uri.encodeComponent(id)}',
                            method: 'PATCH',
                            body: {'department': employeeDepartment, 'designation': designation.text.trim()},
                          );
                        } else {
                          await NeonApi.jsonRequest('/api/branch-staff/registration', body: values);
                        }

                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                        }
                        _refreshEmployees();
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(editing
                                  ? 'Employee updated successfully.'
                                  : 'Employee request sent to admin for approval.'),
                            ),
                          );
                        }
                      } catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            saving = false;
                            error = 'Unable to save employee: $e';
                          });
                        }
                      }
                    },
              child: Text(saving
                  ? 'Saving...'
                  : editing
                      ? 'Update Employee'
                      : 'Send Request'),
            ),
          ],
        ),
      ),
    );

    employeeId.dispose();
    name.dispose();
    designation.dispose();
    department.dispose();
    email.dispose();
    phone.dispose();
    newIcNo.dispose();
    bankCode.dispose();
    bankAccount.dispose();
    address.dispose();
  }

  Widget _branchEmployeeField(
    TextEditingController controller,
    String label, {
    required bool enabled,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextFormField(
        controller: controller,
        enabled: enabled,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  // ==========================================================================
  // OLD EMPLOYEE TILE
  // ==========================================================================

  Widget _employeeTile(
    Employee employee,
  ) {
    final records = service.employeeAttendance(
      employee.employeeId,
    );

    final present = records
        .where(
          (r) => r.status == 'Present',
        )
        .length;

    final late = records
        .where(
          (r) => r.status == 'Late',
        )
        .length;

    final absent = records
        .where(
          (r) => r.status == 'Absent',
        )
        .length;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(
        bottom: 8,
      ),
      child: ListTile(
        leading: EmployeePhoto(
          name: employee.name,
          photoUrl: employee.photoUrl,
          radius: 20,
        ),
        title: Text(
          employee.name,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          '${employee.employeeId} • '
          '${employee.designation}\n'
          'Present: $present • '
          'Late: $late • '
          'Absent: $absent',
        ),
        isThreeLine: true,
        trailing: IconButton(
          icon: const Icon(
            Icons.visibility_outlined,
          ),
          onPressed: () {
            _showEmployeeAttendance(
              employee,
            );
          },
        ),
        onTap: () {
          _showEmployeeAttendance(
            employee,
          );
        },
      ),
    );
  }

  // ==========================================================================
  // EMPLOYEE ATTENDANCE
  // ==========================================================================

  void _showEmployeeAttendance(
    Employee employee,
  ) {
    final records = service.employeeAttendance(
      employee.employeeId,
    );

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(employee.name),
          content: SizedBox(
            width: 650,
            height: 500,
            child: records.isEmpty
                ? const Center(
                    child: Text(
                      'No attendance records.',
                    ),
                  )
                : ListView.builder(
                    itemCount: records.length,
                    itemBuilder: (context, index) {
                      final record = records[index];

                      return Card(
                        margin: const EdgeInsets.only(
                          bottom: 10,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(
                            12,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    DateFormat(
                                      'dd MMM yyyy',
                                    ).format(
                                      record.date,
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    record.status,
                                    style: TextStyle(
                                      color: record.status == 'Present'
                                          ? Colors.blue
                                          : record.status == 'Late'
                                              ? Colors.orange
                                              : Colors.red,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(),
                              _attendanceInfoRow(
                                'Work Check In',
                                record.checkIn,
                                Icons.login,
                              ),
                              _attendanceInfoRow(
                                'Work Check Out',
                                record.checkOut,
                                Icons.logout,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(
                  dialogContext,
                ).pop();
              },
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Widget _attendanceInfoRow(
    String label,
    String value,
    IconData icon,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: 3,
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: Colors.black54,
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.black54,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // STAT CARD
  // ==========================================================================

  Widget _statCard(
    String title,
    String value,
    IconData icon,
    Color color, {
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: 220,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withValues(alpha: .65)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: color, size: 21),
                ),
                const SizedBox(width: 11),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      style: const TextStyle(
                        color: Color(0xFF20242D),
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      title.toUpperCase(),
                      style: TextStyle(
                        color: color,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .6,
                      ),
                    ),
                  ],
                ),
                if (onTap != null) ...[
                  const Spacer(),
                  Icon(Icons.arrow_outward, size: 15, color: color),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================================================
  // PANEL
  // ==========================================================================

  Widget _panel(
    String title,
    Widget child,
  ) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFF8FAFF)],
        ),
        borderRadius: BorderRadius.circular(18),
        border:
            Border.all(color: const Color(0xFF243B8F).withValues(alpha: .3)),
        boxShadow: const [
          BoxShadow(
              color: Color(0x0D000000), blurRadius: 14, offset: Offset(0, 5)),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: 32,
            top: 34,
            bottom: 34,
            child: Opacity(
              opacity: .035,
              child: Image.asset(
                (BranchBrand.of(branchDisplayName).logo.isEmpty ? 'assets/hasani_management.png' : BranchBrand.of(branchDisplayName).logo),
                width: 420,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          ),
          Positioned(
            right: 24,
            bottom: 10,
            child: IgnorePointer(
              child: Text(
                branchDisplayName.toUpperCase(),
                style: const TextStyle(
                  color: Color(0x0D243B8F),
                  fontSize: 34,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2.5,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 5,
                      height: 24,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF243B8F), Color(0xFF69BFFF)],
                        ),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      title,
                      style: const TextStyle(
                        color: Color(0xFF20242D),
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF243B8F).withValues(alpha: .07),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 27,
                            height: 22,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Image.asset((BranchBrand.of(branchDisplayName).logo.isEmpty ? 'assets/hasani_management.png' : BranchBrand.of(branchDisplayName).logo),
                                fit: BoxFit.contain),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            branchDisplayName,
                            style: const TextStyle(
                              color: Color(0xFF243B8F),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // ACTION BUTTON
  // ==========================================================================

  Widget _actionButton(
    String title,
    IconData icon,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 180,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF243B8F).withValues(alpha: .06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFF243B8F).withValues(alpha: .55),
          ),
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: const Color(0xFF69BFFF),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFF20242D),
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _BranchMonthlyReport extends StatefulWidget {
  const _BranchMonthlyReport({super.key, required this.report, required this.title});

  final String report;
  final String title;

  @override
  State<_BranchMonthlyReport> createState() => _BranchMonthlyReportState();
}

class _BranchMonthlyReportState extends State<_BranchMonthlyReport> {
  DateTime _month = DateTime.now();
  late Future<Map<String, dynamic>> _data = _load();

  Future<Map<String, dynamic>> _load() => NeonApi.jsonRequest(
    '/api/branch-reports/${widget.report}?month=${DateFormat('yyyy-MM').format(_month)}',
    method: 'GET',
  );

  Future<void> _pickMonth() async {
    final selected = await showDatePicker(
      context: context, initialDate: _month, firstDate: DateTime(2000),
      lastDate: DateTime(2099, 12, 31), helpText: 'Choose a date in the report month',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _month = selected;
      _data = _load();
    });
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text(widget.title, style: Theme.of(context).textTheme.headlineSmall),
      Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
        onPressed: _pickMonth, icon: const Icon(Icons.calendar_month),
        label: Text(DateFormat('MMMM yyyy').format(_month)),
      )),
      FutureBuilder<Map<String, dynamic>>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return Text('${snapshot.error}');
          final rows = (snapshot.data?['rows'] as List? ?? []).whereType<Map>();
          if (rows.isEmpty) return const Text('No records for this month.');
          return Column(children: [
            for (final row in rows)
              Card(child: ListTile(
                title: Text('${row['employee_id']}'),
                subtitle: Text(widget.report == 'attendance'
                  ? "${row['status']} · ${row['days']} days · ${row['approved_days']} approved"
                  : "${row['period']} · Basic RM ${row['basic_salary']} · Overtime RM ${row['overtime']}"),
              )),
          ]);
        },
      ),
    ],
  );
}
