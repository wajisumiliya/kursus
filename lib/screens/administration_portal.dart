import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/app_service.dart';
import '../services/neon_api.dart';
import '../widgets/admin_feature_icon.dart';
import 'admin_dashboard.dart';
import 'payroll_run_guide.dart';

const _navy = Color(0xFF101B35);
const _accent = Color(0xFF354DCA);
const _canvas = Color(0xFFF4F6FB);
const _line = Color(0xFFDFE5F0);

class _Setting {
  const _Setting(this.label, this.description, this.icon);

  final String label;
  final String description;
  final IconData icon;
}

const _settings = <String, _Setting>{
  'branch_login': _Setting('Branch login', 'Allow active branch accounts to sign in.', Icons.business_outlined),
  'employee_login': _Setting('Employee login', 'Allow active employees to use self-service.', Icons.login),
  'employee_profile_view': _Setting('View employee profile', 'Applies to signed-in employee accounts.', Icons.person_outline),
  'employee_profile_edit': _Setting('Edit employee contact details', 'Applies to signed-in employee accounts.', Icons.edit_outlined),
  'employee_attendance_view': _Setting('View employee attendance', 'Applies to signed-in employee accounts.', Icons.fact_check_outlined),
  'employee_roster_view': _Setting('View employee roster', 'Applies to signed-in employee accounts.', Icons.calendar_month_outlined),
  'employee_payslip_view': _Setting('View employee payroll documents', 'Applies to signed-in employee accounts.', Icons.description_outlined),
  'employee_payslip_download': _Setting('Download employee payslip PDFs', 'Applies to signed-in employee accounts.', Icons.download_outlined),
  'employee_leave_apply': _Setting('Apply for employee leave', 'Applies to signed-in employee accounts.', Icons.event_available_outlined),
  'employee_overtime_apply': _Setting('Apply for employee overtime', 'Applies to signed-in employee accounts.', Icons.more_time_outlined),
  'employee_notifications': _Setting('Read employee notifications', 'Applies to signed-in employee accounts.', Icons.notifications_outlined),
  'branch_employee_register': _Setting('Request new employees', 'Send branch registrations to an administrator for approval.', Icons.person_add_alt_1),
  'branch_employee_edit': _Setting('Edit branch employee work details', 'Allow changes to department and designation.', Icons.manage_accounts_outlined),
  'branch_employee_view': _Setting('View branch employees', 'Applies only to the assigned branch.', Icons.people_outline),
  'branch_roster_manage': _Setting('Manage branch rosters', 'Applies only to the assigned branch.', Icons.date_range_outlined),
  'branch_overtime_submit': _Setting('Submit branch overtime', 'Submit overtime for employees in the assigned branch.', Icons.schedule_send_outlined),
  'branch_leave_apply': _Setting('Submit branch leave', 'Submit leave for employees in the assigned branch.', Icons.event_note_outlined),
  'branch_overtime_approve': _Setting('Review branch overtime', 'Applies only to the assigned branch.', Icons.timer_outlined),
  'branch_leave_approve': _Setting('Review branch leave', 'Applies only to the assigned branch.', Icons.event_available),
  'branch_payroll_view': _Setting('View branch payroll', 'Show payroll with a recorded branch assignment.', Icons.account_balance_wallet_outlined),
  'branch_payslip_access': _Setting('View released branch payslips', 'Show released payroll with a recorded branch assignment.', Icons.receipt_long_outlined),
  'branch_report_access': _Setting('View branch attendance reports', 'Show monthly attendance totals for the assigned branch.', Icons.assessment_outlined),
  'branch_dashboard': _Setting('Branch dashboard', 'Allow a branch to load its own employee directory.', Icons.dashboard_outlined),
  'branch_attendance_view': _Setting('View attendance', 'Allow a branch to read its own attendance.', Icons.visibility_outlined),
  'branch_attendance_entry': _Setting('Enter attendance', 'Allow a branch to create attendance rows.', Icons.post_add_outlined),
  'branch_attendance_edit': _Setting('Edit attendance', 'Allow a branch to edit its own unsubmitted rows.', Icons.edit_calendar_outlined),
  'branch_attendance_submit': _Setting('Submit attendance', 'Send branch attendance to an administrator for review.', Icons.send_outlined),
  'attendance_lock_after_approval': _Setting('Lock approved attendance', 'Require an audited reopening before editing approved attendance.', Icons.lock_clock_outlined),
};

const _moduleSettings = <String, _Setting>{
  'salary_settings_maintenance_enabled': _Setting('Maintain salary settings', 'Allow changes to salary defaults. Payroll can still read existing settings.', Icons.tune_outlined),
  'salary_reports_enabled': _Setting('Use the salary reports module', 'Allow salary report queries, exports, and report-specific adjustments.', Icons.bar_chart_outlined),
  'bank_salary_export_enabled': _Setting('Export bank salary files', 'Allow RHB salary export. Statutory exports remain available.', Icons.account_balance_outlined),
  'attendance_entry_enabled': _Setting('Create attendance records', 'Allow new attendance rows, including imports and roster-driven entries.', Icons.add_task),
  'attendance_editing_enabled': _Setting('Edit attendance records', 'Allow changes to existing attendance details. Review and submission remain available.', Icons.edit_note),
  'roster_maintenance_enabled': _Setting('Maintain shift rosters', 'Allow adding, editing, and removing daily and monthly roster rows.', Icons.calendar_view_week_outlined),
  'attendance_printing_enabled': _Setting('Print attendance sheets', 'Allow attendance sheet printing and batch print requests.', Icons.print_outlined),
};

const _payrollSettings = <String, _Setting>{
  'payroll_generation': _Setting('Create payroll records', 'Allow creating payroll rows and regeneration paths that use an upsert.', Icons.payments_outlined),
  'payslip_publishing': _Setting('Publish payslips', 'Allow manual and scheduled publishing. Existing published payslips stay available.', Icons.publish_outlined),
  'payroll_require_approval': _Setting('Require payroll approval', 'Require approval of current payroll before publishing a payslip.', Icons.verified_outlined),
  'payroll_lock_after_approval': _Setting('Lock approved payroll', 'Require an audited reopening before editing approved payroll.', Icons.lock_outline),
};

const _delegationLabels = {
  'access_settings': 'Login and access settings',
  'payroll_controls': 'Payroll controls',
};

const _adminOperationIcons = {
  'branch_management': Icons.business_outlined,
  'attendance_review': Icons.fact_check_outlined,
  'payroll_review': Icons.verified_outlined,
};

const _adminOperations = {
  'branch_management': 'Branch Management',
  'attendance_review': 'Attendance Review',
  'payroll_review': 'Payroll Review',
};

const _branchPermissions = [
  'branch_dashboard',
  'branch_attendance_view',
  'branch_attendance_entry',
  'branch_attendance_edit',
  'branch_employee_view',
  'branch_employee_register',
  'branch_employee_edit',
  'branch_roster_manage',
  'branch_overtime_approve',
  'branch_overtime_submit',
  'branch_leave_apply',
  'branch_leave_approve',
  'branch_payroll_view',
  'branch_payslip_access',
  'branch_report_access',
  'branch_attendance_submit',
];

AdminIconTone _groupTone(String group) {
  switch (group) {
    case 'Payroll workflow':
    case 'Payroll controls':
      return AdminIconTone.teal;
    case 'Payroll settings':
    case 'Employee self-service':
      return AdminIconTone.violet;
    case 'People and access':
    case 'Branch tools':
      return AdminIconTone.blue;
    case 'Modules':
    case 'System':
      return AdminIconTone.slate;
    case 'Account':
    case 'Attendance safeguards':
      return AdminIconTone.copper;
    default:
      return AdminIconTone.indigo;
  }
}

class _OptionLabel extends StatelessWidget {
  const _OptionLabel(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      AdminFeatureIcon(icon, size: 28),
      const SizedBox(width: 10),
      Flexible(child: Text(label)),
    ],
  );
}

class _Destination {
  const _Destination(this.label, this.icon, this.group, this.description);

  final String label;
  final IconData icon;
  final String group;
  final String description;

  AdminIconTone get tone => _groupTone(group);
}

class AdministrationPortal extends StatefulWidget {
  const AdministrationPortal({super.key});

  @override
  State<AdministrationPortal> createState() => _AdministrationPortalState();
}

class _AdministrationPortalState extends State<AdministrationPortal> {
  int selected = 0;
  final _configuration = GlobalKey<_AdministrationSettingsPageState>();

  Future<bool> _discardSettings() async {
    final settings = _configuration.currentState;
    if (settings == null || settings.changes.isEmpty) return true;
    if (settings.busy) return false;
    return _confirm(context, 'Discard unsaved settings changes?');
  }

  DateTime? _guideMonth;

  Future<void> _openOperations() async {
    if (!await _discardSettings() || !mounted) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => const AdminDashboard(),
    ));
  }

  void _openTask(String label, [DateTime? month]) {
    if (label == 'Generate payroll') {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) =>
        AdminDashboard(openPayrollPage: true, initialPayrollMonth: month)));
      return;
    }
    if (label == 'Correct payroll') {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const AdminDashboard(openPayrollEditor: true),
      ));
      return;
    }
    final index = destinations.indexWhere((destination) => destination.label == label);
    if (index >= 0) setState(() {
      _guideMonth = month;
      selected = index;
    });
  }

  static const destinations = [
    _Destination('System Dashboard', Icons.dashboard_outlined, 'Workspace',
      'Manage payroll, people, and system settings from one place.'),
    _Destination('Monthly Payroll Guide', Icons.checklist_outlined, 'Payroll workflow',
      'Follow the monthly process from attendance to payslip release.'),
    _Destination('Attendance Review', Icons.fact_check_outlined, 'Payroll workflow',
      'Review submitted attendance and resolve issues before running payroll.'),
    _Destination('One-off Payroll Items', Icons.playlist_add_outlined, 'Payroll workflow',
      'Add bonuses, commissions, or deductions for a specific payroll month.'),
    _Destination('Payroll Review', Icons.verified_outlined, 'Payroll workflow',
      'Review and approve payroll before employees receive payslips.'),
    _Destination('Payslip Release', Icons.schedule_send_outlined, 'Payroll workflow',
      'Check which payslips are ready and schedule their release.'),
    _Destination('Check Payroll Rules', Icons.search, 'Payroll settings',
      'See which overtime and allowance rules apply to an employee in a selected month.'),
    _Destination('Overtime Rules', Icons.more_time_outlined, 'Payroll settings',
      'Set overtime rates for the company or for an individual employee.'),
    _Destination('Recurring Allowances', Icons.account_balance_wallet_outlined, 'Payroll settings',
      'Change recurring allowances and choose when the new amounts take effect.'),
    _Destination('Payroll Configuration', Icons.calendar_month_outlined, 'Payroll settings',
      'Configure payroll dates, overtime cutoffs, and short-hours rules.'),
    _Destination('Payroll Controls', Icons.tune_outlined, 'Payroll settings',
      'Manage payroll generation, approval, locking, and publishing.'),
    _Destination('Branch Management', Icons.business_outlined, 'People and access',
      'Manage branch details, sign-in accounts, and branch permissions.'),
    _Destination('Admin User Management', Icons.manage_accounts_outlined, 'People and access',
      'Create administrator accounts and choose the areas each person can manage.'),
    _Destination('Owner Access', Icons.admin_panel_settings_outlined, 'People and access',
      'Manage Super Admin accounts and transfer ownership to the client.'),
    _Destination('Login and Access Control', Icons.lock_outline, 'People and access',
      'Control what branch and employee accounts can do after signing in.'),
    _Destination('Module Control', Icons.toggle_on_outlined, 'System',
      'Enable or disable features such as roster maintenance and bank exports.'),
    _Destination('System Audit Logs', Icons.receipt_long_outlined, 'System',
      'Review recorded changes to administration and payroll settings.'),
    _Destination('Database Health', Icons.storage_outlined, 'System',
      'Check whether the payroll database is reachable.'),
    _Destination('My Profile', Icons.person_outline, 'Account',
      'View your account details and change your password.'),
  ];

  Future<void> _select(int index, BuildContext? drawerContext) async {
    if (index != selected && !await _discardSettings()) return;
    if (!mounted) return;
    if (drawerContext != null && drawerContext.mounted) {
      Navigator.of(drawerContext).pop();
    }
    if (index == selected) return;
    setState(() {
      _guideMonth = null;
      selected = index;
    });
  }

  Future<void> _logout() async {
    if (!await _discardSettings() || !mounted) return;
    await AppService.instance.logout();
    if (mounted) Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
  }

  Widget _sidebar(BuildContext? drawerContext) {
    final user = AppService.instance.currentUser;
    final name = user?.displayName?.trim() ?? '';
    return ColoredBox(
      color: _navy,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 22, 16, 20),
              child: Row(children: [
                AdminFeatureIcon(Icons.space_dashboard_outlined),
                SizedBox(width: 12),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('KURSUS Payroll', style: TextStyle(
                      color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                    Text('Super Admin console', style: TextStyle(color: Color(0xFFB9C5DF))),
                  ],
                )),
              ]),
            ),
            const Divider(height: 1, color: Colors.white24),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                children: [
                  for (var index = 0; index < destinations.length; index++) ...[
                    if (index == 0 || destinations[index - 1].group != destinations[index].group)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
                        child: Text(destinations[index].group.toUpperCase(), style: const TextStyle(
                          color: Color(0xFFB9C5DF), fontSize: 11,
                          fontWeight: FontWeight.w700, letterSpacing: 1)),
                      ),
                    ListTile(
                      dense: true,
                      visualDensity: VisualDensity.standard,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      minLeadingWidth: 20,
                      selected: index == selected,
                      selectedTileColor: const Color(0xFF354DAD),
                      selectedColor: Colors.white,
                      textColor: const Color(0xFFD9E1F4),
                      iconColor: const Color(0xFFB9C5DF),
                      leading: AdminFeatureIcon(destinations[index].icon,
                        size: 30, tone: destinations[index].tone),
                      title: Text(destinations[index].label, style: TextStyle(
                        fontSize: 13, fontWeight: index == selected ? FontWeight.w700 : FontWeight.w500)),
                      onTap: () => _select(index, drawerContext),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: ListTile(
                contentPadding: const EdgeInsets.only(left: 8, right: 4),
                leading: const AdminFeatureIcon(Icons.person_outline, tone: AdminIconTone.copper),
                title: Text(name.isEmpty ? 'Super Admin' : name,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                subtitle: const Text('Owner account', style: TextStyle(color: Color(0xFFB9C5DF))),
                trailing: IconButton(
                  tooltip: 'Sign out',
                  icon: const AdminFeatureIcon(Icons.logout, size: 22),
                  onPressed: _logout,
                ),
                onTap: () => _select(destinations.length - 1, drawerContext),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 860;
    final destination = destinations[selected];
    final pages = <Widget>[
      _OwnerDashboard(onOpen: _openTask),
      PayrollRunGuide(
        initialMonth: _guideMonth,
        openTask: (label, month) => _openTask(label, month),
        loadReadiness: (month) => NeonApi.jsonRequest(
          '/api/administration/payslip-release?month=$month', method: 'GET'),
      ),
      AttendanceReviewPage(initialMonth: _guideMonth),
      _OneOffPayrollPage(initialMonth: _guideMonth),
      PayrollReviewPage(initialMonth: _guideMonth),
      _PayslipReleasePage(initialMonth: _guideMonth),
      _CheckPayrollRulesPage(initialMonth: _guideMonth),
      const _RecurringPayRulesPage(),
      const _RecurringPayRulesPage(allowances: true),
      const PayrollPolicyPage(),
      AdministrationSettingsPage(key: _configuration, payroll: true),
      const BranchAdministrationPage(),
      const _AccountsPage(),
      const _OwnerAccountsPage(),
      AdministrationSettingsPage(key: _configuration),
      AdministrationSettingsPage(key: _configuration, modules: true),
      const _AuditPage(),
      const _HealthPage(),
      const _ProfilePage(),
    ];
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(primary: _accent, surface: Colors.white),
        cardTheme: CardThemeData(
          color: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: _line),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
          backgroundColor: _accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        )),
        listTileTheme: const ListTileThemeData(minVerticalPadding: 10),
      ),
      child: Scaffold(
        backgroundColor: _canvas,
        appBar: compact ? AppBar(
          backgroundColor: _navy,
          foregroundColor: Colors.white,
          elevation: 0,
          title: const Text('KURSUS Payroll'),
          actions: [
            IconButton(
              tooltip: 'Payroll operations',
              onPressed: _openOperations,
              icon: const AdminFeatureIcon(Icons.open_in_new, size: 22),
            ),
          ],
        ) : null,
        drawer: compact ? Drawer(
          backgroundColor: _navy,
          child: Builder(builder: _sidebar),
        ) : null,
        body: Row(
          children: [
            if (!compact) SizedBox(width: 258, child: _sidebar(null)),
            Expanded(
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      color: Colors.white,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: compact ? 18 : 28, vertical: compact ? 12 : 20),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AdminFeatureIcon(destination.icon,
                              size: compact ? 36 : 52, tone: destination.tone),
                            const SizedBox(width: 14),
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(destination.group, style: const TextStyle(
                                  color: _accent, fontWeight: FontWeight.w700, fontSize: 12)),
                                Text(destination.label, style: TextStyle(
                                  color: _navy, fontSize: compact ? 21 : 26, fontWeight: FontWeight.w800)),
                                const SizedBox(height: 3),
                                Text(destination.description, style: const TextStyle(color: Color(0xFF4D5C76))),
                              ],
                            )),
                            if (!compact) ...[
                              const SizedBox(width: 12),
                              OutlinedButton.icon(
                                onPressed: _openOperations,
                                icon: const AdminFeatureIcon(Icons.open_in_new, size: 22),
                                label: const Text('Payroll operations'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 1, color: _line),
                    Expanded(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1320),
                          child: SizedBox.expand(
                            child: KeyedSubtree(key: ValueKey(selected), child: pages[selected]),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ScopedAdministrationPortal extends StatefulWidget {
  const ScopedAdministrationPortal({super.key, required this.access});

  final AdminOperationalAccess access;

  @override
  State<ScopedAdministrationPortal> createState() => _ScopedAdministrationPortalState();
}

class _ScopedAdministrationPortalState extends State<ScopedAdministrationPortal> {
  late final capabilities = NeonApi.jsonRequest('/api/administration/capabilities', method: 'GET');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: _navy,
          title: const Text('KURSUS Payroll Administration'),
          actions: [
            IconButton(
              tooltip: 'Logout',
              icon: const AdminFeatureIcon(Icons.logout, size: 22),
              onPressed: () async {
                await AppService.instance.logout();
                if (mounted) Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
              },
            ),
          ],
        ),
        body: FutureBuilder(
          future: capabilities,
          builder: (context, snapshot) {
            final delegates = (snapshot.data?['delegations'] as List?) ?? [];
            final destinations = <String, Widget>{
              if (widget.access.permissions.contains('branch_management'))
                'Branch Management': BranchAdministrationPage(canAdd: widget.access.branches == null),
              if (widget.access.permissions.contains('attendance_review'))
                'Attendance Review': const AttendanceReviewPage(),
              if (widget.access.permissions.contains('payroll_review'))
                'Payroll Review': const PayrollReviewPage(),
              if (delegates.contains('access_settings'))
                'Login and Access Control': const AdministrationSettingsPage(),
              if (delegates.contains('payroll_controls')) ...{
                'Payroll Controls': const AdministrationSettingsPage(payroll: true),
                'Payroll Configuration': const PayrollPolicyPage(),
              },
              'My Profile': const _ProfilePage(),
            };
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (final entry in destinations.entries)
                  Card(
                    child: ListTile(
                      title: Text(entry.key),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => Scaffold(appBar: AppBar(title: Text(entry.key)), body: entry.value),
                      )),
                    ),
                  ),
              ],
            );
          },
        ),
      );
}

Future<List<Map<String, dynamic>>> _fetchRows(String endpoint, String key) async {
  final result = await NeonApi.jsonRequest(endpoint, method: 'GET');
  return (result[key] as List)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList();
}

class _RecordList extends StatelessWidget {
  const _RecordList({required this.data, required this.builder, required this.reload, this.add});

  final Future<List<Map<String, dynamic>>> data;
  final Widget Function(Map<String, dynamic>) builder;
  final VoidCallback reload;
  final VoidCallback? add;

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Wrap(
                spacing: 10,
                children: [
                  OutlinedButton.icon(onPressed: reload, icon: const AdminFeatureIcon(Icons.refresh, size: 22), label: const Text('Refresh')),
                  if (add != null)
                    FilledButton.icon(onPressed: add, icon: const AdminFeatureIcon(Icons.add, size: 22), label: const Text('Add')),
                ],
              ),
              const SizedBox(height: 12),
              if (snapshot.hasError)
                Card(child: ListTile(
                  leading: const AdminFeatureIcon(Icons.error_outline, tone: AdminIconTone.copper),
                  title: const Text('Could not load records'),
                  subtitle: Text('${snapshot.error}'),
                )),
              if (snapshot.data?.isEmpty == true)
                const Card(child: ListTile(
                  leading: AdminFeatureIcon(Icons.inbox_outlined, tone: AdminIconTone.slate),
                  title: Text('No records to display'),
                )),
              for (final row in snapshot.data ?? <Map<String, dynamic>>[]) builder(row),
            ],
          );
        },
      );
}

class _OwnerAccountsPage extends StatefulWidget {
  const _OwnerAccountsPage();

  @override
  State<_OwnerAccountsPage> createState() => _OwnerAccountsPageState();
}

class _OwnerAccountsPageState extends State<_OwnerAccountsPage> {
  static const _path = '/api/administration/owners';
  late var _accounts = NeonApi.jsonRequest(_path, method: 'GET');
  bool _saving = false;

  void _reload() => setState(() => _accounts = NeonApi.jsonRequest(_path, method: 'GET'));

  Future<void> _submit(String path, String method, Map<String, dynamic> details) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await NeonApi.jsonRequest(path, method: method, body: details);
      if (mounted) _reload();
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _invite() async {
    final values = await _editRecord(context,
      title: 'Invite a new Super Admin',
      initial: const {},
      fields: const {
        'display_name': 'Owner name',
        'username': 'Username',
        'email': 'Email',
        'password': 'Temporary password (at least 16 characters)',
        'current_password': 'Your current password',
      },
    );
    if (values == null || !mounted) return;
    await _submit(_path, 'POST', {...values, 'is_active': true});
  }

  Future<void> _changeAccess(Map owner, String action) async {
    final username = '${owner['username']}';
    final renew = action == 'renew';
    final enable = action == 'enable';
    final values = await _editRecord(context,
      title: renew ? 'Renew invitation for $username' :
          enable ? 'Restore Super Admin access for $username' : 'Disable and sign out $username',
      initial: const {},
      fields: {
        if (renew) 'password': 'New temporary password (at least 16 characters)',
        'current_password': 'Your current password',
      },
    );
    if (values == null || !mounted) return;
    final account = '$_path/${Uri.encodeComponent(username)}';
    if (renew) {
      await _submit('$account/renew', 'POST', values);
    } else {
      await _submit(account, 'PATCH', {...values, 'is_active': enable});
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
    Text('Hand over owner access', style: Theme.of(context).textTheme.headlineSmall),
    const Text('Invite the client using a temporary password. Share it securely and ask them to sign in within 24 hours and choose their own password. Once they confirm access, they can sign you out and disable your outgoing account.'),
    const SizedBox(height: 12),
    Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
      onPressed: _saving ? null : _invite,
      icon: const AdminFeatureIcon(Icons.person_add_alt_1, size: 22), label: const Text('Invite Super Admin'),
    )),
    const SizedBox(height: 16),
    FutureBuilder<Map<String, dynamic>>(
      future: _accounts,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const LinearProgressIndicator();
        if (snapshot.hasError) return Column(children: [
          Text('${snapshot.error}'),
          TextButton(onPressed: _reload, child: const Text('Retry')),
        ]);
        final data = snapshot.data!;
        final owners = (data['owners'] as List).whereType<Map>();
        return Column(children: [
          for (final owner in owners) Card(child: ListTile(
            leading: const AdminFeatureIcon(Icons.admin_panel_settings_outlined),
            title: Text("${owner['display_name']} · ${owner['username']}"),
            subtitle: Text(owner['username'] == data['current_owner'] ? 'Your account'
              : owner['is_active'] != true ? 'Disabled'
              : owner['must_change_password'] == true ? 'Invitation awaiting acceptance'
              : 'Active Super Admin'),
            trailing: owner['username'] == data['current_owner'] ? null : PopupMenuButton<String>(
              enabled: !_saving, onSelected: (action) => _changeAccess(owner, action),
              itemBuilder: (_) => [
                if (owner['is_active'] == true && owner['must_change_password'] == true)
                  const PopupMenuItem(value: 'renew', child: _OptionLabel(Icons.refresh, 'Renew invitation')),
                if (owner['is_active'] == true)
                  const PopupMenuItem(value: 'disable', child: _OptionLabel(Icons.lock_outline, 'Disable access'))
                else
                  const PopupMenuItem(value: 'enable', child: _OptionLabel(Icons.lock_open, 'Restore access')),
              ],
            ),
          )),
        ]);
      },
    ),
  ]);
}

class _AccountsPage extends StatefulWidget {
  const _AccountsPage();

  @override
  State<_AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<_AccountsPage> {
  static const endpoint = '/api/administration/admins';
  late var data = _fetchRows(endpoint, 'admins');

  void reload() => setState(() => data = _fetchRows(endpoint, 'admins'));

  Future<void> edit([Map<String, dynamic>? account]) async {
    final username = account?['username']?.toString();
    final values = await _editRecord(context,
      title: username == null ? 'Create administrator' : 'Edit administrator',
      initial: account ?? const {},
      fields: {
        if (username == null) 'username': 'Username',
        'display_name': 'Display name',
        'email': 'Email',
        'password': username == null ? 'Temporary password' : 'New temporary password (optional)',
      },
      status: true,
    );
    if (values == null || !mounted) return;
    if (values['password'] == '') values.remove('password');
    await _save(username == null ? endpoint : '$endpoint/${Uri.encodeComponent(username)}',
        username == null ? 'POST' : 'PATCH', values);
  }

  Future<void> _save(String path, String method, Map<String, dynamic> values) async {
    try {
      await NeonApi.jsonRequest(path, method: method, body: values);
      if (mounted) reload();
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  Future<void> _editScope(Map<String, dynamic> row) async {
    final username = '${row['username']}';
    try {
      final branchRows = await _fetchRows('/api/administration/branches', 'branches');
      if (!mounted) return;
      final current = AdminOperationalAccess.from(row['operational_scope']);
      var restricted = current != null;
      var allBranches = current?.branches == null;
      final selectedBranches = Set<String>.of(current?.branches ?? []);
      final permissions = Set<String>.of(current?.permissions ?? []);
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: Text('Operational access for $username'),
            content: SizedBox(
              width: 450,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SwitchListTile(
                      secondary: const AdminFeatureIcon(Icons.policy_outlined, size: 34),
                      title: const Text('Restrict operational access'),
                      subtitle: const Text('Full operational access is the default for administrators.'),
                      value: restricted,
                      onChanged: (value) => update(() => restricted = value),
                    ),
                    if (restricted) ...[
                      for (final entry in _adminOperations.entries)
                        CheckboxListTile(
                          secondary: AdminFeatureIcon(_adminOperationIcons[entry.key]!, size: 34),
                          title: Text(entry.value),
                          value: permissions.contains(entry.key),
                          onChanged: (enabled) => update(() {
                            if (enabled == true) {
                              permissions.add(entry.key);
                            } else {
                              permissions.remove(entry.key);
                            }
                          }),
                        ),
                      SwitchListTile(
                        secondary: const AdminFeatureIcon(Icons.business_outlined, size: 34),
                        title: const Text('Allow all branches'),
                        value: allBranches,
                        onChanged: (value) => update(() => allBranches = value),
                      ),
                      if (!allBranches)
                        for (final branch in branchRows)
                          CheckboxListTile(
                            secondary: const AdminFeatureIcon(Icons.business_outlined, size: 34, tone: AdminIconTone.blue),
                            title: Text("${branch['name']} · ${branch['id']}"),
                            value: selectedBranches.contains(branch['id']),
                            onChanged: (enabled) => update(() {
                              final id = branch['id'].toString();
                              if (enabled == true) {
                                selectedBranches.add(id);
                              } else {
                                selectedBranches.remove(id);
                              }
                            }),
                          ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
            ],
          ),
        ),
      );
      if (saved == true && mounted) {
        await _save('$endpoint/${Uri.encodeComponent(username)}/scope', 'PATCH', {
          'scope': restricted ? {
            'permissions': permissions.toList(),
            'branch_ids': allBranches ? null : selectedBranches.toList(),
          } : null,
        });
      }
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  Future<void> _editDelegations(Map<String, dynamic> row) async {
    final username = '${row['username']}';
    final values = Set<String>.of((row['delegations'] as List? ?? []).whereType<String>());
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('Configuration permissions for $username'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in _delegationLabels.entries)
                  SwitchListTile(
                    secondary: AdminFeatureIcon(
                      entry.key == 'access_settings' ? Icons.lock_outline : Icons.tune_outlined,
                      size: 34,
                    ),
                    title: Text(entry.value),
                    value: values.contains(entry.key),
                    onChanged: (enabled) => update(() {
                      if (enabled) {
                        values.add(entry.key);
                      } else {
                        values.remove(entry.key);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      await _save('$endpoint/${Uri.encodeComponent(username)}/delegations', 'PATCH', {'delegations': values.toList()});
    }
  }

  @override
  Widget build(BuildContext context) => _RecordList(
        data: data,
        reload: reload,
        add: () => edit(),
        builder: (row) {
          final username = '${row['username']}';
          return Card(
            child: ListTile(
              leading: const AdminFeatureIcon(Icons.manage_accounts_outlined, tone: AdminIconTone.blue),
              title: Text('${row['display_name']} ($username)'),
              subtitle: Text("${row['is_active'] == true ? 'Active' : 'Inactive'} · Last sign-in ${row['last_login'] ?? 'not recorded'}"),
              onTap: () => edit(row),
              trailing: PopupMenuButton<String>(
                onSelected: (value) async {
                  if (value == 'scope') {
                    await _editScope(row);
                  } else if (value == 'delegate') {
                    await _editDelegations(row);
                  } else if (await _confirm(context, 'Revoke active sessions for $username?') && mounted) {
                    await _save('$endpoint/${Uri.encodeComponent(username)}/revoke', 'POST', {});
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'scope', child: _OptionLabel(Icons.policy_outlined, 'Operational access')),
                  PopupMenuItem(value: 'delegate', child: _OptionLabel(Icons.tune_outlined, 'Configuration permissions')),
                  PopupMenuItem(value: 'revoke', child: _OptionLabel(Icons.logout, 'Revoke sessions')),
                ],
              ),
            ),
          );
        },
      );
}

class BranchAdministrationPage extends StatefulWidget {
  const BranchAdministrationPage({super.key, this.canAdd = true});

  final bool canAdd;

  @override
  State<BranchAdministrationPage> createState() => _BranchAdministrationPageState();
}

class _BranchAdministrationPageState extends State<BranchAdministrationPage> {
  static const endpoint = '/api/administration/branches';
  late var data = _fetchRows(endpoint, 'branches');

  void reload() => setState(() => data = _fetchRows(endpoint, 'branches'));

  Future<void> edit([Map<String, dynamic>? branch]) async {
    final id = branch?['id']?.toString();
    final values = await _editRecord(context,
      title: id == null ? 'Create branch' : 'Edit branch $id',
      initial: branch ?? const {},
      fields: {
        if (id == null) 'id': 'Branch code',
        'name': 'Branch name',
        'location': 'Location',
        'address': 'Address',
        'phone': 'Contact number',
        'email': 'Email',
      },
      status: true,
    );
    if (values == null || !mounted) return;
    if (branch?['is_active'] == true && values['is_active'] == false &&
        !await _confirm(context, 'Deactivate branch $id and revoke its sessions?')) return;
    await _save(id == null ? endpoint : '$endpoint/${Uri.encodeComponent(id)}',
        id == null ? 'POST' : 'PATCH', values);
  }

  Future<void> configureLogin(Map<String, dynamic> row) async {
    final values = await _editRecord(context,
      title: "Branch login for ${row['name']}",
      initial: {'username': row['login']},
      fields: const {'username': 'Username', 'password': 'Password'},
    );
    if (values == null || !mounted) return;
    await _save('$endpoint/${Uri.encodeComponent('${row['id']}')}/login', 'POST', values);
  }

  Future<void> configurePermissions(Map<String, dynamic> row) async {
    final url = '$endpoint/${Uri.encodeComponent('${row['id']}')}/permissions';
    try {
      final response = await NeonApi.jsonRequest(url, method: 'GET');
      if (!mounted) return;
      final saved = Map<String, dynamic>.from(response['permissions'] as Map);
      final choices = {for (final key in _branchPermissions) key: saved[key] == true};
      final apply = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: Text("Permissions for ${row['name']}"),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('A permission also requires its global switch to be enabled.'),
                    for (final key in choices.keys)
                      SwitchListTile(
                        secondary: AdminFeatureIcon(_settings[key]!.icon, size: 34, tone: AdminIconTone.blue),
                        title: Text(_settings[key]!.label),
                        value: choices[key]!,
                        onChanged: (value) => update(() => choices[key] = value),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
            ],
          ),
        ),
      );
      if (apply == true && mounted) await _save(url, 'PATCH', {'permissions': choices});
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  Future<void> _save(String path, String method, Map<String, dynamic> values) async {
    try {
      await NeonApi.jsonRequest(path, method: method, body: values);
      if (mounted) reload();
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => _RecordList(
        data: data,
        reload: reload,
        add: widget.canAdd ? () => edit() : null,
        builder: (row) => Card(
          child: ListTile(
            leading: const AdminFeatureIcon(Icons.business_outlined, tone: AdminIconTone.blue),
            title: Text("${row['name']} · ${row['id']}"),
            subtitle: Text("${row['is_active'] == true ? 'Active' : 'Inactive'} · ${row['employee_count']} active employees"),
            onTap: () => edit(row),
            trailing: PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'login') {
                  configureLogin(row);
                } else {
                  configurePermissions(row);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'login', child: _OptionLabel(Icons.password, 'Login credentials')),
                if (AppService.instance.currentUser?.isSuperAdmin == true)
                  const PopupMenuItem(value: 'permissions', child: _OptionLabel(Icons.admin_panel_settings_outlined, 'Permissions')),
              ],
            ),
          ),
        ),
      );
}

class AttendanceReviewPage extends StatefulWidget {
  const AttendanceReviewPage({super.key, this.initialMonth});

  final DateTime? initialMonth;

  @override
  State<AttendanceReviewPage> createState() => _AttendanceReviewPageState();
}

class _AttendanceReviewPageState extends State<AttendanceReviewPage> {
  static const endpoint = '/api/administration/attendance-review';
  String get _url {
    final month = widget.initialMonth;
    return month == null ? endpoint : "$endpoint?month=${DateFormat('yyyy-MM').format(month)}";
  }
  late var data = _fetchRows(_url, 'attendance');

  void reload() => setState(() => data = _fetchRows(_url, 'attendance'));

  Future<void> decide(Map<String, dynamic> row, String decision) async {
    final values = await _editRecord(context,
      title: "${decision[0].toUpperCase()}${decision.substring(1)} attendance",
      initial: const {},
      fields: {'reason': decision == 'approve' ? 'Reason (optional)' : 'Reason'},
    );
    if (values == null || !mounted) return;
    try {
      await NeonApi.jsonRequest('$endpoint/${Uri.encodeComponent('${row['id']}')}',
        method: 'PATCH', body: {'decision': decision, ...values});
      if (mounted) reload();
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => _RecordList(
        data: data,
        reload: reload,
        builder: (row) => Card(
          child: ListTile(
            leading: const AdminFeatureIcon(Icons.fact_check_outlined, tone: AdminIconTone.teal),
            title: Text("${row['name'] ?? row['employee_id']} · ${row['branch_id']}"),
            subtitle: Text("${row['attendance_date'].toString().split('T').first} · ${row['approval_status']}"),
            trailing: PopupMenuButton<String>(
              onSelected: (decision) => decide(row, decision),
              itemBuilder: (_) => row['approval_status'] == 'approved'
                  ? const [PopupMenuItem(value: 'reopen', child: _OptionLabel(Icons.lock_open, 'Reopen'))]
                  : const [
                      PopupMenuItem(value: 'approve', child: _OptionLabel(Icons.verified_outlined, 'Approve')),
                      PopupMenuItem(value: 'reject', child: _OptionLabel(Icons.cancel_outlined, 'Reject')),
                      PopupMenuItem(value: 'return', child: _OptionLabel(Icons.assignment_return_outlined, 'Return for correction')),
                    ],
            ),
          ),
        ),
      );
}

class _CheckPayrollRulesPage extends StatefulWidget {
  const _CheckPayrollRulesPage({this.initialMonth});

  final DateTime? initialMonth;

  @override
  State<_CheckPayrollRulesPage> createState() => _CheckPayrollRulesPageState();
}

class _CheckPayrollRulesPageState extends State<_CheckPayrollRulesPage> {
  late final _directory = NeonApi.jsonRequest('/api/administration/overtime-rules', method: 'GET');
  Future<Map<String, dynamic>>? _rules;
  String? _employee;
  late DateTime _month = widget.initialMonth ?? DateTime.now().toUtc().add(const Duration(hours: 8));
  static const _names = {
    'elaun_kedatangan': 'Attendance allowance',
    'elaun_perkhidmatan': 'Service allowance',
    'elaun_kerajinan': 'Diligence allowance',
    'elaun_makanan': 'Meal allowance',
  };

  Future<void> _pickMonth() async {
    final picked = await showDatePicker(context: context, initialDate: _month,
      firstDate: DateTime(2000), lastDate: DateTime(2099, 12, 31),
      helpText: 'Choose a date in the payroll month');
    if (picked != null && mounted) setState(() {
      _month = picked;
      _rules = null;
    });
  }

  void _check() {
    final employee = _employee;
    if (employee == null) return;
    final query = Uri(queryParameters: {
      'month': DateFormat('yyyy-MM').format(_month), 'employee_id': employee,
    }).query;
    setState(() => _rules = NeonApi.jsonRequest('/api/payroll-rules/normal-overtime?$query', method: 'GET'));
  }

  String _money(Object? amount) => amount is num
      ? 'RM ${amount.toStringAsFixed(2)}' : 'No salary default recorded';

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
    Text('Check the rules for an employee', style: Theme.of(context).textTheme.headlineSmall),
    const Text('See the settings used when calculating a draft for a selected month. Open a saved payslip to see amounts already paid.'),
    const SizedBox(height: 16),
    FutureBuilder<Map<String, dynamic>>(
      future: _directory,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Text('${snapshot.error}');
        if (!snapshot.hasData) return const LinearProgressIndicator();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: DropdownMenu<String>(
            expandedInsets: EdgeInsets.zero, enableFilter: true, enableSearch: true,
            label: const Text('Search employee by name or ID'),
            dropdownMenuEntries: [
              for (final row in (snapshot.data!['employees'] as List).whereType<Map>())
                DropdownMenuEntry(value: '${row['employee_id']}',
                  label: "${row['name']} · ${row['employee_id']} · ${row['branch_id']}"),
            ],
            onSelected: (id) => setState(() {
              _employee = id;
              _rules = null;
            }),
          )),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: _pickMonth,
              icon: const AdminFeatureIcon(Icons.calendar_month, size: 22), label: Text(DateFormat('MMMM yyyy').format(_month))),
            FilledButton.icon(onPressed: _employee == null ? null : _check,
              icon: const AdminFeatureIcon(Icons.search, size: 22), label: const Text('Show rules')),
          ]),
        ]);
      },
    ),
    if (_rules != null) FutureBuilder<Map<String, dynamic>>(
      future: _rules,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const LinearProgressIndicator();
        if (snapshot.hasError) return Text('${snapshot.error}');
        final data = snapshot.data!;
        final employee = _employee;
        final overrides = (data['employee_allowances'] as Map?)?[employee] as Map? ?? const {};
        final defaults = (data['employee_default_allowances'] as Map?)?[employee] as Map? ?? const {};
        final multiplier = (data['employee_multipliers'] as Map)[employee];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 16),
          Card(child: Column(children: [
            ListTile(title: const Text('Normal overtime multiplier'), trailing: Text('×$multiplier'),
              subtitle: Text("Company rate ×${data['multiplier']}")),
            ListTile(title: const Text('Daily overtime payout cutoff'),
              trailing: Text(_money(data['overtime_payout_cutoff']))),
            ListTile(title: const Text('Monthly short-hours waiver'),
              trailing: Text(_money(data['shortage_waiver_threshold']))),
          ])),
          Card(child: Column(children: [
            for (final entry in _names.entries) ListTile(
              title: Text(entry.value),
              subtitle: Text(overrides.containsKey(entry.key) ? 'Scheduled allowance rule' : 'Employee salary default'),
              trailing: Text(_money(overrides[entry.key] ?? defaults[entry.key])),
            ),
          ])),
          const Text('Attendance allowance still depends on eligibility. One-off payroll items can be checked in their own page.'),
        ]);
      },
    ),
  ]);
}

class _RecurringPayRulesPage extends StatefulWidget {
  const _RecurringPayRulesPage({this.allowances = false});

  final bool allowances;

  @override
  State<_RecurringPayRulesPage> createState() => _RecurringPayRulesPageState();
}

class _RecurringPayRulesPageState extends State<_RecurringPayRulesPage> {
  static const _components = {
    'elaun_kedatangan': 'Attendance allowance (Elaun Kedatangan)',
    'elaun_perkhidmatan': 'Service allowance (Elaun Perkhidmatan)',
    'elaun_kerajinan': 'Diligence allowance (Elaun Kerajinan)',
    'elaun_makanan': 'Meal allowance (Elaun Makanan)',
  };

  String get endpoint => widget.allowances
      ? '/api/administration/recurring-allowances'
      : '/api/administration/overtime-rules';
  String _component = 'elaun_kedatangan';
  late var _data = NeonApi.jsonRequest(endpoint, method: 'GET');
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: widget.allowances ? '' : '1.50');
  final _reason = TextEditingController();
  bool _oneEmployee = false;
  bool _restoreDefault = false;
  bool _busy = false;
  String? _employee;
  DateTime? _month;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _chooseMonth() async {
    final today = DateTime.now().toUtc().add(const Duration(hours: 8));
    final first = DateTime(today.year, today.month + 1);
    final date = await showDatePicker(context: context, initialDate: _month ?? first,
        firstDate: first, lastDate: DateTime(2099, 12, 31),
        helpText: 'Choose a date in the first payroll month affected');
    if (date != null && mounted) setState(() => _month = date);
  }

  Future<void> _review(Map<String, String> employees) async {
    if (!_form.currentState!.validate()) return;
    if (_month == null || (_oneEmployee && !employees.containsKey(_employee))) {
      _showError(context, 'Choose an effective month and, for an individual rule, select an employee.');
      return;
    }
    final month = DateFormat('yyyy-MM').format(_month!);
    final employee = _oneEmployee ? _employee : null;
    final rate = _restoreDefault ? null : double.tryParse(_amount.text.trim());
    final reason = _reason.text.trim();
    final scope = employee == null ? 'All employees using the company default' : employees[employee]!;
    setState(() => _busy = true);
    try {
      final query = Uri(queryParameters: {'month': month, if (employee != null) 'employee_id': employee}).query;
      final rules = widget.allowances
          ? <String, dynamic>{}
          : await NeonApi.jsonRequest('/api/payroll-rules/normal-overtime?$query', method: 'GET');
      if (!mounted) return;
      final previous = widget.allowances ? null
          : employee == null ? rules['multiplier'] : (rules['employee_multipliers'] as Map)[employee];
      String example(num value) => (2600 / 26 / 7.5 * value).toStringAsFixed(2);
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(widget.allowances ? 'Review allowance change' : 'Review overtime change'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(scope, style: Theme.of(context).textTheme.titleMedium),
            Text('Starts ${DateFormat('MMMM yyyy').format(_month!)}'),
            const SizedBox(height: 12),
            if (widget.allowances) ...[
              Text(_components[_component]!),
              Text(rate == null ? 'Restore the default for this scope.'
                  : 'Set the monthly allowance to RM ${rate.toStringAsFixed(2)}.'),
              if (_component == 'elaun_kedatangan')
                const Text('The employee must still qualify under the attendance allowance rules.'),
            ] else
              Text(rate == null
                  ? 'Restore the default rate for this scope.'
                  : 'Normal overtime changes from ×$previous to ×${rate.toStringAsFixed(2)}.'),
            if (rate != null && previous is num)
              Text('Example using RM2,600 basic salary and 7.5 required hours. One approved hour changes from RM ${example(previous)} to RM ${example(rate)} before the payout cutoff.'),
            if (employee == null) const Text('Individual employee rules still take priority.'),
            const SizedBox(height: 12),
            const Text('Generate or recalculate draft payroll for that month to apply the rule. Finalized payroll stays as recorded.'),
            Text('Reason • $reason'),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Schedule change')),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      await NeonApi.jsonRequest(endpoint, body: {
        'employee_id': employee, 'effective_month': month, 'reason': reason,
        if (widget.allowances) ...{'component': _component, 'amount': rate}
        else 'multiplier': rate,
      });
      if (!mounted) return;
      setState(() {
        _reason.clear();
        _data = NeonApi.jsonRequest(endpoint, method: 'GET');
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Change scheduled.')));
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${snapshot.error}'),
          TextButton(onPressed: () => setState(() => _data = NeonApi.jsonRequest(endpoint, method: 'GET')),
              child: const Text('Retry')),
        ]));
      }
      final data = snapshot.data;
      if (data == null) return const Center(child: CircularProgressIndicator());
      final employees = <String, String>{
        for (final row in (data['employees'] as List).whereType<Map>())
          '${row['employee_id']}': "${row['name']} · ${row['employee_id']} · ${row['branch_id']}",
      };
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Align(alignment: Alignment.topLeft, child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Card(child: Padding(padding: const EdgeInsets.all(24), child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.allowances ? 'Change a monthly allowance' : 'Change normal overtime pay', style: Theme.of(context).textTheme.headlineSmall),
                Text(widget.allowances
                  ? 'Set a future allowance amount for the company or one employee.'
                  : 'Set a future rate for everyone using the company rate, or make an exception for one employee.'),
                const SizedBox(height: 20),
                Wrap(spacing: 8, children: [
                  ChoiceChip(label: const Text('Company default'), selected: !_oneEmployee,
                    onSelected: _busy ? null : (_) => setState(() => _oneEmployee = false)),
                  ChoiceChip(label: const Text('One employee'), selected: _oneEmployee,
                    onSelected: _busy ? null : (_) => setState(() => _oneEmployee = true)),
                ]),
                if (_oneEmployee) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: DropdownMenu<String>(
                    expandedInsets: EdgeInsets.zero, enabled: !_busy, initialSelection: _employee, enableFilter: true, enableSearch: true,
                    label: const Text('Search employee by name or ID'),
                    dropdownMenuEntries: [
                      for (final entry in employees.entries) DropdownMenuEntry(value: entry.key, label: entry.value),
                    ],
                    onSelected: (value) => setState(() => _employee = value),
                  ),
                ),
                if (widget.allowances) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: DropdownButtonFormField<String>(
                    initialValue: _component,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Allowance'),
                    items: [
                      for (final item in _components.entries)
                        DropdownMenuItem(value: item.key, child: Text(item.value, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: _busy ? null : (value) => setState(() => _component = value!),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _chooseMonth, icon: const AdminFeatureIcon(Icons.calendar_month, size: 22),
                  label: Text(_month == null ? 'Choose effective payroll month' : DateFormat('MMMM yyyy').format(_month!)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const AdminFeatureIcon(Icons.restart_alt, size: 34),
                  title: Text(widget.allowances
                      ? (_oneEmployee ? 'Use the company or salary default' : 'Use existing salary defaults')
                      : (_oneEmployee ? 'Use the company rate' : 'Restore the payroll policy rate')),
                  value: _restoreDefault,
                  onChanged: _busy ? null : (value) => setState(() => _restoreDefault = value),
                ),
                if (!_restoreDefault) TextFormField(
                  enabled: !_busy, controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: widget.allowances ? 'Monthly amount (RM)' : 'Pay multiplier',
                    helperText: widget.allowances ? 'Enter 0 to set this allowance to zero.'
                        : 'For example, 2.00 means two times the normal hourly rate.',
                  ),
                  validator: (value) {
                    final rate = double.tryParse(value?.trim() ?? '');
                    if (widget.allowances) {
                      return rate != null && rate.isFinite && rate >= 0 && rate <= 9999999999.99
                          ? null : 'Enter a valid amount in RM.';
                    }
                    return rate != null && rate.isFinite && rate >= 1.5 && rate <= 5
                        ? null : 'Enter a rate from 1.50 to 5.00.';
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  enabled: !_busy, controller: _reason, maxLength: 400,
                  decoration: const InputDecoration(labelText: 'Reason for the change'),
                  validator: (value) => value?.trim().isNotEmpty == true ? null : 'Enter a reason.',
                ),
                FilledButton.icon(onPressed: _busy ? null : () => _review(employees),
                  icon: const AdminFeatureIcon(Icons.fact_check_outlined, size: 22), label: const Text('Preview change')),
              ]),
            ))),
          )),
          const SizedBox(height: 24),
          Text('Scheduled changes', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if ((data['versions'] as List).isEmpty) const Text('No changes scheduled.'),
          for (final row in (data['versions'] as List).whereType<Map>())
            Card(child: ListTile(
              leading: const AdminFeatureIcon(Icons.calendar_month_outlined, tone: AdminIconTone.violet),
              title: Text(row['employee_id'] == null ? 'Company rate' : "${row['employee_name']} · ${row['employee_id']}"),
              subtitle: Text(widget.allowances
                ? "${_components[row['component']]} · ${row['effective_month']} · ${row['reason']}"
                : "${row['effective_month']} · ${row['reason']} · ${row['created_by']}"),
              trailing: Text(widget.allowances
                ? (row['amount'] == null ? 'Use default' : "RM ${row['amount']}")
                : (row['multiplier'] == null ? 'Use default' : "×${row['multiplier']}")),
            )),
        ],
      );
    },
  );
}

class _OneOffPayrollPage extends StatefulWidget {
  const _OneOffPayrollPage({this.initialMonth});

  final DateTime? initialMonth;

  @override
  State<_OneOffPayrollPage> createState() => _OneOffPayrollPageState();
}

class _OneOffPayrollPageState extends State<_OneOffPayrollPage> {
  static const _path = '/api/administration/payroll-one-offs';
  static const _labels = {
    'bonus': 'Bonus',
    'commission': 'Commission',
    'advance': 'Salary advance deduction',
  };
  late var _data = NeonApi.jsonRequest(_path, method: 'GET');
  bool _busy = false;

  void _reload() => setState(() => _data = NeonApi.jsonRequest(_path, method: 'GET'));

  Future<void> _schedule(Map<String, String> employees) async {
    final today = DateTime.now().toUtc().add(const Duration(hours: 8));
    final form = GlobalKey<FormState>();
    String? employee;
    var component = 'bonus';
    var month = widget.initialMonth ?? today;
    var amount = 0.0;
    var reason = '';
    final item = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, change) => AlertDialog(
        title: const Text('Schedule a one-off payroll item'),
        content: SizedBox(width: 480, child: SingleChildScrollView(child: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownMenu<String>(
              expandedInsets: EdgeInsets.zero, enableFilter: true, enableSearch: true,
              label: const Text('Search employee by name or ID'),
              dropdownMenuEntries: [
                for (final entry in employees.entries) DropdownMenuEntry(value: entry.key, label: entry.value),
              ],
              onSelected: (value) => change(() => employee = value),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: component,
              decoration: const InputDecoration(labelText: 'Payroll item'),
              items: [
                for (final entry in _labels.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) => change(() => component = value!),
            ),
            OutlinedButton.icon(
              icon: const AdminFeatureIcon(Icons.calendar_month, size: 22),
              label: Text(DateFormat('MMMM yyyy').format(month)),
              onPressed: () async {
                final picked = await showDatePicker(context: context, initialDate: month,
                    firstDate: DateTime(2000), lastDate: DateTime(2099, 12, 31),
                    helpText: 'Choose a date in the payroll month');
                if (picked != null && context.mounted) change(() => month = picked);
              },
            ),
            TextFormField(
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Amount (RM)'),
              validator: (value) {
                final parsed = double.tryParse(value?.trim() ?? '');
                return parsed != null && parsed.isFinite && parsed >= 0 && parsed <= 9999999999.99
                    ? null : 'Enter a valid amount.';
              },
              onSaved: (value) => amount = double.parse(value!.trim()),
            ),
            const SizedBox(height: 12),
            TextFormField(
              decoration: const InputDecoration(labelText: 'Reason'),
              maxLength: 400,
              validator: (value) => value?.trim().isNotEmpty == true ? null : 'Enter a reason.',
              onSaved: (value) => reason = value!.trim(),
            ),
            const Text('Applies to this month only. You can review and apply it once a draft exists.'),
          ]),
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: employee == null ? null : () {
            if (!form.currentState!.validate()) return;
            form.currentState!.save();
            Navigator.pop(context, <String, dynamic>{
              'employee_id': employee, 'month': DateFormat('yyyy-MM').format(month),
              'component': component, 'amount': amount, 'reason': reason,
            });
          }, child: const Text('Review item')),
        ],
      )),
    );
    if (item == null || !mounted) return;
    final scope = employees[item['employee_id']] ?? '${item['employee_id']}';
    if (!await _confirm(context,
        'Schedule ${_labels[item['component']]} of RM ${(item['amount'] as num).toStringAsFixed(2)} for $scope in ${item['month']}?') || !mounted) return;
    await _send(_path, item);
  }

  Future<void> _send(String path, Map<String, dynamic> body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await NeonApi.jsonRequest(path, body: body);
      if (mounted) _reload();
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(Map row, {required bool apply}) async {
    final label = _labels[row['component']];
    final accepted = await _confirm(context, apply
        ? 'Replace the draft’s $label amount with RM ${row['amount']} for ${row['employee_name']} in ${row['payroll_month']}? Confirm that you reviewed any applicable contributions, tax, and deduction requirements. Verify the updated draft before approval.'
        : 'Cancel this pending $label item?');
    if (!accepted || !mounted) return;
    await _send('$_path/${row['id']}/decision', {'decision': apply ? 'apply' : 'cancel', 'reviewed': apply});
  }

  Future<void> _recordReview(Map row) async {
    final values = await _editRecord(context,
      title: 'Record draft payroll review',
      initial: const {},
      fields: const {'reason': 'Review note'},
    );
    final note = values?['reason']?.toString().trim() ?? '';
    if (values == null || !mounted) return;
    if (note.isEmpty) {
      _showError(context, 'Enter a note about the contributions, tax, and deductions you checked.');
      return;
    }
    await _send('$_path/${row['id']}/review', {'reason': note});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${snapshot.error}'),
          TextButton(onPressed: _reload, child: const Text('Retry')),
        ]));
      }
      final data = snapshot.data!;
      final employees = <String, String>{
        for (final row in (data['employees'] as List).whereType<Map>())
          '${row['employee_id']}': "${row['name']} · ${row['employee_id']} · ${row['branch_id']}",
      };
      return ListView(padding: const EdgeInsets.all(24), children: [
        Text('One-off payroll items', style: Theme.of(context).textTheme.headlineSmall),
        const Text('Schedule a bonus, commission, or salary advance deduction for a single payroll month. Apply it to a draft, check the updated totals in the payroll editor, then record the review before approval.'),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 8, children: [
          FilledButton.icon(onPressed: _busy ? null : () => _schedule(employees),
            icon: const AdminFeatureIcon(Icons.add, size: 22), label: const Text('Schedule item')),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const AdminDashboard(openPayrollEditor: true),
            )).then((_) { if (mounted) _reload(); }),
            icon: const AdminFeatureIcon(Icons.edit_outlined, size: 22), label: const Text('Open payroll editor'),
          ),
        ]),
        const SizedBox(height: 20),
        if ((data['items'] as List).isEmpty) const Text('No one-off items scheduled.'),
        for (final row in (data['items'] as List).whereType<Map>())
          Card(child: ListTile(
            leading: const AdminFeatureIcon(Icons.playlist_add_outlined, tone: AdminIconTone.teal),
            title: Text("${row['employee_name']} · ${_labels[row['component']]} · RM ${row['amount']}"),
            subtitle: Text("${row['payroll_month']} · ${row['status']}\n${row['reason']}"),
            trailing: row['status'] == 'applied' && row['payroll_review'] == 'review_required'
                ? TextButton(onPressed: _busy ? null : () => _recordReview(row), child: const Text('Record review'))
                : row['status'] == 'applied' && row['payroll_review'] == 'checked'
                    ? const Icon(Icons.check_circle_outline, semanticLabel: 'Review recorded')
                    : row['status'] != 'pending' ? null : PopupMenuButton<bool>(
              enabled: !_busy,
              onSelected: (apply) => _decide(row, apply: apply),
              itemBuilder: (_) => const [
                PopupMenuItem(value: true, child: _OptionLabel(Icons.playlist_add_check, 'Apply to draft')),
                PopupMenuItem(value: false, child: _OptionLabel(Icons.cancel_outlined, 'Cancel item')),
              ],
            ),
          )),
      ]);
    },
  );
}

class _PayslipReleasePage extends StatefulWidget {
  const _PayslipReleasePage({this.initialMonth});

  final DateTime? initialMonth;

  @override
  State<_PayslipReleasePage> createState() => _PayslipReleasePageState();
}

class _PayslipReleasePageState extends State<_PayslipReleasePage> {
  static const _path = '/api/administration/payslip-release';
  static const _malaysiaOffset = Duration(hours: 8);
  late DateTime _month = widget.initialMonth ?? DateTime.now().toUtc().add(_malaysiaOffset);
  late Future<Map<String, dynamic>> _summary = _load();
  bool _saving = false;

  String get _period => DateFormat('yyyy-MM').format(_month);

  Future<Map<String, dynamic>> _load() => NeonApi.jsonRequest('$_path?month=$_period', method: 'GET');

  void _refresh() => setState(() => _summary = _load());

  Future<void> _chooseMonth() async {
    final selected = await showDatePicker(context: context, initialDate: _month,
      firstDate: DateTime(2000), lastDate: DateTime(2099, 12, 31),
      helpText: 'Choose a date in the payroll month');
    if (selected == null || !mounted) return;
    setState(() {
      _month = selected;
      _summary = _load();
    });
  }

  Future<void> _schedule() async {
    final now = DateTime.now().toUtc().add(_malaysiaOffset);
    final date = await showDatePicker(context: context, initialDate: now,
      firstDate: DateTime(now.year, now.month, now.day), lastDate: DateTime(2099, 12, 31),
      helpText: 'Choose the release date in Malaysia');
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context,
      initialTime: TimeOfDay(hour: now.hour, minute: now.minute),
      helpText: 'Choose release time in Malaysia');
    if (time == null || !mounted) return;
    final localTime = DateTime.utc(date.year, date.month, date.day, time.hour, time.minute);
    final utc = localTime.subtract(_malaysiaOffset);
    if (!utc.isAfter(DateTime.now().toUtc())) {
      _showError(context, 'Choose a release time in the future.');
      return;
    }
    final month = _period;
    final humanTime = DateFormat('d MMM yyyy, h:mm a').format(localTime);
    if (!await _confirm(context,
        'Schedule ${DateFormat('MMMM yyyy').format(_month)} payslips for $humanTime Malaysia time? Payroll that still needs approval or a one-off review will wait.') || !mounted) return;
    setState(() => _saving = true);
    try {
      await NeonApi.jsonRequest(_path, body: {'month': month, 'release_at': utc.toIso8601String()});
      if (mounted) {
        _refresh();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Payslip release scheduled.')));
      }
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _count(String label, Object? value, IconData icon) => Card(child: ListTile(
    leading: AdminFeatureIcon(icon, tone: AdminIconTone.teal), title: Text(label), trailing: Text('${value ?? 0}'),
  ));

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
    Text('Schedule and track payslip release', style: Theme.of(context).textTheme.headlineSmall),
    const Text('Select a payroll month to see what is ready and what still needs review.'),
    const SizedBox(height: 12),
    Wrap(spacing: 12, runSpacing: 8, children: [
      OutlinedButton.icon(onPressed: _saving ? null : _chooseMonth,
        icon: const AdminFeatureIcon(Icons.calendar_month, size: 22), label: Text(DateFormat('MMMM yyyy').format(_month))),
      OutlinedButton.icon(onPressed: _saving ? null : _refresh,
        icon: const AdminFeatureIcon(Icons.refresh, size: 22), label: const Text('Refresh status')),
    ]),
    const SizedBox(height: 12),
    FutureBuilder<Map<String, dynamic>>(
      future: _summary,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return Text('${snapshot.error}');
        final data = snapshot.data!;
        final schedule = data['schedule'] as Map?;
        final release = DateTime.tryParse('${schedule?['release_at']}')?.toUtc().add(_malaysiaOffset);
        final ready = data['ready'] as int? ?? 0;
        final approval = data['approval'] as int? ?? 0;
        final review = data['one_off_review'] as int? ?? 0;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Card(child: ListTile(
            leading: const AdminFeatureIcon(Icons.schedule, tone: AdminIconTone.teal),
            title: Text(release == null ? 'No release scheduled'
              : "${DateFormat('d MMM yyyy, h:mm a').format(release)} Malaysia time"),
            subtitle: Text(data['enabled'] != true ? 'Payslip publishing is disabled in Payroll Controls.'
              : schedule?['released_at'] != null ? 'Scheduled release completed.'
              : release != null ? "Scheduled by ${schedule?['scheduled_by']}" : 'Choose when eligible payslips should become available.'),
          )),
          _count('Released', data['released'], Icons.check_circle_outline),
          _count('Ready to release', ready, Icons.task_alt),
          _count('Waiting for payroll approval', approval, Icons.approval_outlined),
          _count('Waiting for one-off item review', review, Icons.fact_check_outlined),
          if (data['scheduled_legacy'] != 0)
            _count('Already scheduled for later release', data['scheduled_legacy'], Icons.schedule),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _saving || data['enabled'] != true || ready + approval + review == 0 ? null : _schedule,
            icon: const AdminFeatureIcon(Icons.schedule_send_outlined, size: 22),
            label: Text(release == null ? 'Schedule release' : 'Change release time'),
          ),
        ]);
      },
    ),
  ]);
}

class PayrollPolicyPage extends StatefulWidget {
  const PayrollPolicyPage({super.key});

  @override
  State<PayrollPolicyPage> createState() => _PayrollPolicyPageState();
}

class _PayrollPolicyPageState extends State<PayrollPolicyPage> {
  static const endpoint = '/api/administration/payroll-policy';
  late var data = _fetchRows(endpoint, 'versions');

  void reload() => setState(() => data = _fetchRows(endpoint, 'versions'));

  Future<void> _schedule() async {
    final now = DateTime.now();
    var month = DateTime(now.year, now.month + 1);
    var requireApproval = true;
    var lock = true;
    final reason = TextEditingController();
    final overtime = TextEditingController();
    final cutoff = TextEditingController();
    final waiver = TextEditingController();
    try {
      final policy = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) {
            final period = '${month.year}-${month.month.toString().padLeft(2, '0')}';
            return AlertDialog(
              title: const Text('Schedule payroll approval policy'),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        icon: const AdminFeatureIcon(Icons.calendar_month, size: 22),
                        label: Text('Effective month $period'),
                        onPressed: () async {
                          final date = await showDatePicker(
                            context: context, initialDate: month,
                            firstDate: DateTime(now.year, now.month + 1),
                            lastDate: DateTime(2099, 12, 31),
                            helpText: 'Select a date in the effective month',
                          );
                          if (date != null && context.mounted) update(() => month = date);
                        },
                      ),
                      SwitchListTile(
                        secondary: const AdminFeatureIcon(Icons.verified_outlined, size: 34),
                        title: const Text('Require payroll approval before publishing'),
                        value: requireApproval,
                        onChanged: (value) => update(() => requireApproval = value),
                      ),
                      SwitchListTile(
                        secondary: const AdminFeatureIcon(Icons.lock_outline, size: 34),
                        title: const Text('Lock approved payroll'),
                        value: lock,
                        onChanged: (value) => update(() => lock = value),
                      ),
                      TextField(
                        controller: overtime,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Normal overtime multiplier',
                          helperText: 'Blank keeps the effective rate. Range 1.50 to 5.00.',
                        ),
                      ),
                      TextField(
                        controller: cutoff,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Daily overtime payout cutoff (RM)',
                          helperText: 'Pays amounts above this cutoff. Enter 0–5 or leave blank.',
                        ),
                      ),
                      TextField(
                        controller: waiver,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Monthly short-hours waiver (RM)',
                          helperText: 'Waives deductions below this amount. Enter 10 or more or leave blank.',
                        ),
                      ),
                      TextField(
                        controller: reason,
                        maxLength: 400,
                        decoration: const InputDecoration(labelText: 'Reason'),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                FilledButton(
                  onPressed: () => Navigator.pop(context, <String, dynamic>{
                    'effective_month': period,
                    'require_approval': requireApproval,
                    'lock_after_approval': lock,
                    'reason': reason.text,
                    if (overtime.text.trim().isNotEmpty)
                      'normal_overtime_multiplier': double.tryParse(overtime.text.trim()),
                    if (cutoff.text.trim().isNotEmpty)
                      'overtime_payout_cutoff': double.tryParse(cutoff.text.trim()),
                    if (waiver.text.trim().isNotEmpty)
                      'shortage_waiver_threshold': double.tryParse(waiver.text.trim()),
                  }),
                  child: const Text('Schedule'),
                ),
              ],
            );
          },
        ),
      );
      if (policy == null || !mounted) return;
      await NeonApi.jsonRequest(endpoint, body: policy);
      if (mounted) reload();
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      reason.dispose();
      overtime.dispose();
      cutoff.dispose();
      waiver.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => _RecordList(
        data: data,
        reload: reload,
        add: _schedule,
        builder: (row) => Card(
          child: ListTile(
            leading: const AdminFeatureIcon(Icons.tune_outlined, tone: AdminIconTone.violet),
            title: Text("Effective ${row['effective_month']}"),
            subtitle: Text(
              "${row['require_approval'] == true ? 'Approval required' : 'Approval optional'} · "
              "${row['lock_after_approval'] == true ? 'Locks after approval' : 'Editing allowed after approval'}\n"
              "Normal overtime ×${row['normal_overtime_multiplier']} · OT cutoff RM ${row['overtime_payout_cutoff']} · Waiver RM ${row['shortage_waiver_threshold']} · ${row['reason']} · ${row['created_by']}",
            ),
          ),
        ),
      );
}

class PayrollReviewPage extends StatefulWidget {
  const PayrollReviewPage({super.key, this.initialMonth});

  final DateTime? initialMonth;

  @override
  State<PayrollReviewPage> createState() => _PayrollReviewPageState();
}

class _PayrollReviewPageState extends State<PayrollReviewPage> {
  static const endpoint = '/api/administration/payroll-review';
  late DateTime month = widget.initialMonth ?? DateTime.now();
  late Future<List<Map<String, dynamic>>> data = _load();

  String get period => '${month.year}-${month.month.toString().padLeft(2, '0')}';

  Future<List<Map<String, dynamic>>> _load() => _fetchRows('$endpoint?period=$period', 'payroll');

  Future<void> _selectMonth() async {
    final selected = await showDatePicker(
      context: context, initialDate: month,
      firstDate: DateTime(2000), lastDate: DateTime(2099, 12, 31),
      helpText: 'Select a date in the payroll month',
    );
    if (selected != null && mounted) {
      setState(() {
        month = selected;
        data = _load();
      });
    }
  }

  Future<void> _review(Map<String, dynamic> row) async {
    final approved = row['status'] == 'approved';
    final values = await _editRecord(
      context,
      title: approved ? 'Reopen payroll' : 'Approve payroll',
      initial: const {},
      fields: {'reason': approved ? 'Reason' : 'Reason (optional)'},
    );
    if (values == null || !mounted) return;
    try {
      await NeonApi.jsonRequest(
        '$endpoint/${Uri.encodeComponent('${row['id']}')}',
        method: 'PATCH',
        body: {'decision': approved ? 'reopen' : 'approve', ...values},
      );
      if (mounted) setState(() => data = _load());
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: OutlinedButton.icon(
              onPressed: _selectMonth,
              icon: const AdminFeatureIcon(Icons.calendar_month, size: 22),
              label: Text('Payroll month $period'),
            ),
          ),
          Expanded(
            child: _RecordList(
              data: data,
              reload: () => setState(() => data = _load()),
              builder: (row) => Card(
                child: ListTile(
                  leading: const AdminFeatureIcon(Icons.verified_outlined, tone: AdminIconTone.teal),
                  title: Text("${row['name'] ?? row['employee_id']} · ${row['branch_id'] ?? 'Unassigned'}"),
                  subtitle: Text("${row['period']} · ${row['is_published'] == true ? 'Published' : row['status']}"),
                  trailing: row['is_published'] == true
                      ? const Icon(Icons.lock_outline)
                      : OutlinedButton(
                          onPressed: () => _review(row),
                          child: Text(row['status'] == 'approved' ? 'Reopen' : 'Approve'),
                        ),
                ),
              ),
            ),
          ),
        ],
      );
}

class AdministrationSettingsPage extends StatefulWidget {
  const AdministrationSettingsPage({super.key, this.payroll = false, this.modules = false});

  final bool payroll;
  final bool modules;

  @override
  State<AdministrationSettingsPage> createState() => _AdministrationSettingsPageState();
}

class _AdministrationSettingsPageState extends State<AdministrationSettingsPage> {
  String get endpoint => '/api/administration/settings?group=${widget.modules ? 'modules' : widget.payroll ? 'payroll' : 'access'}';

  Map<String, _Setting> get settings => widget.modules ? _moduleSettings : widget.payroll ? _payrollSettings : _settings;

  @override
  void didUpdateWidget(covariant AdministrationSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.payroll != oldWidget.payroll || widget.modules != oldWidget.modules) {
      changes.clear();
      query = '';
      data = _fetchRows(endpoint, 'settings');
    }
  }
  late var data = _fetchRows(endpoint, 'settings');
  final changes = <String, bool>{};
  String query = '';
  bool busy = false;

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await NeonApi.jsonRequest(endpoint, method: 'PATCH', body: {'settings': changes});
      if (mounted) {
        setState(() {
          changes.clear();
          data = _fetchRows(endpoint, 'settings');
        });
      }
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _groupFor(String key) {
    if (widget.modules) return 'Modules';
    if (widget.payroll) return 'Payroll controls';
    if (key == 'branch_login' || key == 'employee_login') return 'Sign-in';
    if (key.startsWith('employee_')) return 'Employee self-service';
    if (key.startsWith('branch_')) return 'Branch tools';
    return 'Attendance safeguards';
  }

  Widget _settingCard(Map<String, dynamic> row, AdminIconTone tone) {
    final key = row['key'] as String;
    final setting = settings[key]!;
    final enabled = changes[key] ?? (row['enabled'] == true);
    final timestamp = DateTime.tryParse('${row['updated_at']}');
    final updated = timestamp == null ? null : DateFormat('d MMM yyyy, HH:mm').format(
      timestamp.toUtc().add(const Duration(hours: 8)),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        secondary: AdminFeatureIcon(setting.icon, size: 38, tone: tone),
        title: Text(setting.label, style: const TextStyle(
          color: _navy, fontWeight: FontWeight.w700)),
        subtitle: Text([
          setting.description,
          if (changes.containsKey(key)) 'Unsaved · ${enabled ? 'On' : 'Off'}',
          if (!changes.containsKey(key) && updated != null) 'Updated $updated MYT',
        ].join('\n')),
        value: enabled,
        onChanged: busy ? null : (value) => setState(() {
          if (value == row['enabled']) {
            changes.remove(key);
          } else {
            changes[key] = value;
          }
        }),
      ),
    );
  }

  Future<void> _reset() async {
    if (!await _confirm(context, 'Restore these settings to their defaults?') || !mounted) return;
    setState(() {
      changes
        ..clear()
        ..addEntries(settings.keys.map((key) => MapEntry(
          key,
          widget.modules || (widget.payroll
            ? key != 'payroll_require_approval'
            : key == 'attendance_lock_after_approval'),
        )));
    });
    await save();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AdminFeatureIcon(Icons.error_outline, tone: AdminIconTone.copper),
              const SizedBox(height: 12),
              const Text('Could not load settings'),
              Text('${snapshot.error}', textAlign: TextAlign.center),
              TextButton(onPressed: () => setState(() {
                data = _fetchRows(endpoint, 'settings');
              }), child: const Text('Retry')),
            ],
          ),
        ));
      }
      final groups = <String, List<Map<String, dynamic>>>{};
      for (final row in snapshot.data!) {
        final key = row['key'];
        if (key is! String) continue;
        final setting = settings[key];
        if (setting == null ||
            (!setting.label.toLowerCase().contains(query) &&
            !setting.description.toLowerCase().contains(query))) continue;
        (groups[_groupFor(key)] ??= []).add(row);
      }
      return Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                TextField(
                  onChanged: (value) => setState(() => query = value.trim().toLowerCase()),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Search settings',
                  ),
                ),
                const SizedBox(height: 14),
                if (groups.isEmpty)
                  const Card(child: ListTile(
                    leading: AdminFeatureIcon(Icons.search, tone: AdminIconTone.slate),
                    title: Text('No matching settings'),
                  )),
                for (final entry in groups.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                    child: Text(entry.key, style: Theme.of(context).textTheme.titleMedium),
                  ),
                  for (final row in entry.value) _settingCard(row, _groupTone(entry.key)),
                ],
              ],
            ),
          ),
          Material(
            color: Colors.white,
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: busy || changes.isEmpty ? null : save,
                    icon: const AdminFeatureIcon(Icons.save_outlined, size: 22),
                    label: Text(busy ? 'Saving…' : 'Save changes'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : _reset,
                    icon: const AdminFeatureIcon(Icons.restart_alt, size: 22),
                    label: const Text('Reset defaults'),
                  ),
                  if (changes.isNotEmpty)
                    Text('${changes.length} unsaved ${changes.length == 1 ? 'change' : 'changes'}'),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _AuditPage extends StatefulWidget {
  const _AuditPage();

  @override
  State<_AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<_AuditPage> {
  static const endpoint = '/api/administration/audit';
  late var data = _fetchRows(endpoint, 'events');

  @override
  Widget build(BuildContext context) => _RecordList(
        data: data,
        reload: () => setState(() => data = _fetchRows(endpoint, 'events')),
        builder: (row) => Card(
          child: ExpansionTile(
            leading: const AdminFeatureIcon(Icons.receipt_long_outlined, tone: AdminIconTone.slate),
            title: Text('${row['operation']}'),
            subtitle: Text("${row['username'] ?? 'Unidentified'} · ${row['created_at']}"),
            children: [
              for (final key in ['role', 'branch_id', 'employee_id', 'previous_value', 'new_value', 'reason'])
                if (row[key] != null) ListTile(title: Text(key.replaceAll('_', ' ')), subtitle: Text('${row[key]}')),
            ],
          ),
        ),
      );
}

class _OwnerDashboard extends StatefulWidget {
  const _OwnerDashboard({required this.onOpen});

  final void Function(String, [DateTime?]) onOpen;

  @override
  State<_OwnerDashboard> createState() => _OwnerDashboardState();
}

class _OwnerDashboardState extends State<_OwnerDashboard> {
  late final _month = DateTime.now().toUtc().add(const Duration(hours: 8));
  late var _readiness = _loadReadiness();

  Future<Map<String, dynamic>> _loadReadiness() => NeonApi.jsonRequest(
    '/api/administration/payslip-release?month=${DateFormat('yyyy-MM').format(_month)}',
    method: 'GET',
  );

  void _refresh() => setState(() => _readiness = _loadReadiness());

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(title, style: const TextStyle(
      color: _navy, fontSize: 20, fontWeight: FontWeight.w800)),
  );

  Widget _tiles(List<Widget> tiles, {double minimumWidth = 250}) =>
    LayoutBuilder(builder: (context, constraints) {
      const gap = 12.0;
      final columns = ((constraints.maxWidth + gap) / (minimumWidth + gap)).floor().clamp(1, 4);
      final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final tile in tiles) SizedBox(width: width, child: tile)],
      );
    });

  Widget _task(IconData icon, String title, String description, String page) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      leading: AdminFeatureIcon(icon),
      title: Text(title, style: const TextStyle(color: _navy, fontWeight: FontWeight.w700)),
      subtitle: Text(description),
      trailing: const Icon(Icons.chevron_right, color: _accent, size: 20),
      onTap: () => widget.onOpen(page, _month),
    ),
  );

  Widget _metric(IconData icon, String label, Object? value, String page) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: AdminFeatureIcon(icon, tone: AdminIconTone.teal),
      title: Text('${value ?? '—'}', style: const TextStyle(
        color: _navy, fontWeight: FontWeight.w800, fontSize: 23)),
      subtitle: Text(label),
      onTap: () => widget.onOpen(page, _month),
    ),
  );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF192B57), Color(0xFF3047AA)]),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AdminFeatureIcon(Icons.calendar_month_outlined, size: 58, tone: AdminIconTone.violet),
              const SizedBox(height: 14),
              const Text('Monthly payroll', style: TextStyle(
                color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              const Text('Review attendance, prepare payroll, and release payslips in order.',
                style: TextStyle(color: Color(0xFFE2E9FF), fontSize: 15)),
              const SizedBox(height: 18),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: _navy),
                onPressed: () => widget.onOpen('Monthly Payroll Guide', _month),
                icon: const AdminFeatureIcon(Icons.arrow_forward, size: 22),
                label: const Text('Open monthly payroll guide'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 22),
      Row(children: [
        Expanded(child: _heading('Payroll overview · ${DateFormat('MMMM yyyy').format(_month)}')),
        IconButton(tooltip: 'Refresh payroll overview', onPressed: _refresh, icon: const AdminFeatureIcon(Icons.refresh, size: 22)),
      ]),
      FutureBuilder<Map<String, dynamic>>(
        future: _readiness,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const LinearProgressIndicator();
          final data = snapshot.data;
          if (data == null) {
            return const Card(child: ListTile(
              leading: AdminFeatureIcon(Icons.info_outline, tone: AdminIconTone.blue),
              title: Text('Payroll overview could not load.'),
              subtitle: Text('Use the refresh button to try again.'),
            ));
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _tiles([
                _metric(Icons.description_outlined, 'Payroll records', data['total'], 'Payroll Review'),
                _metric(Icons.fact_check_outlined, 'Awaiting approval', data['approval'], 'Payroll Review'),
                _metric(Icons.schedule_send_outlined, 'Ready for release', data['ready'], 'Payslip Release'),
                _metric(Icons.task_alt_outlined, 'Payslips released', data['released'], 'Payslip Release'),
              ], minimumWidth: 180),
              if (data['enabled'] == false)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const AdminFeatureIcon(Icons.info_outline, tone: AdminIconTone.blue),
                  title: const Text('Payslip publishing is disabled.'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.onOpen('Payroll Controls'),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 24),
      _heading('Common payroll tasks'),
      _tiles([
        _task(Icons.fact_check_outlined, 'Review attendance', 'Check submitted records.', 'Attendance Review'),
        _task(Icons.search, 'Check an employee’s rules', 'See the rates and allowances in use.', 'Check Payroll Rules'),
        _task(Icons.more_time_outlined, 'Change overtime rates', 'Set a company rate or an employee exception.', 'Overtime Rules'),
        _task(Icons.account_balance_wallet_outlined, 'Change allowances', 'Schedule recurring allowance amounts.', 'Recurring Allowances'),
        _task(Icons.playlist_add_outlined, 'Add a one-off payment', 'Enter a bonus, commission, or deduction.', 'One-off Payroll Items'),
        _task(Icons.edit_outlined, 'Correct a payroll payment', 'Find an employee and edit the payment.', 'Correct payroll'),
      ], minimumWidth: 285),
      const SizedBox(height: 24),
      _heading('People and access'),
      _tiles([
        _task(Icons.business_outlined, 'Manage branches', 'Update branch accounts and permissions.', 'Branch Management'),
        _task(Icons.manage_accounts_outlined, 'Manage administrators', 'Create accounts or adjust permissions.', 'Admin User Management'),
        _task(Icons.admin_panel_settings_outlined, 'Hand over owner access', 'Invite the client as a Super Admin.', 'Owner Access'),
      ], minimumWidth: 285),
    ],
  );
}

class _HealthPage extends StatefulWidget {
  const _HealthPage();

  @override
  State<_HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<_HealthPage> {
  late final status = NeonApi.jsonRequest('/api/administration/health', method: 'GET');

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          FutureBuilder(
            future: status,
            builder: (context, snapshot) => Card(
              child: ListTile(
                leading: const AdminFeatureIcon(Icons.storage_outlined),
                title: const Text('Database connection'),
                subtitle: Text(snapshot.hasError
                    ? '${snapshot.error}'
                    : snapshot.data == null ? 'Checking…' : "${snapshot.data!['database']} · ${snapshot.data!['checked_at']}"),
              ),
            ),
          ),
        ],
      );
}

class _ProfilePage extends StatelessWidget {
  const _ProfilePage();

  Future<void> _changePassword(BuildContext context) async {
    final values = await _editRecord(context,
      title: 'Change password',
      initial: const {},
      fields: const {'currentPassword': 'Current password', 'newPassword': 'New password'},
    );
    if (values == null || !context.mounted) return;
    try {
      await NeonApi.jsonRequest('/api/auth/change-password', body: values);
      await AppService.instance.logout();
      if (context.mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
      }
    } catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(child: ListTile(
            leading: const AdminFeatureIcon(Icons.person_outline),
            title: Text(AppService.instance.currentUser?.displayName ?? 'Account'),
            subtitle: Text(AppService.instance.currentUser?.username ?? ''),
          )),
          Card(child: ListTile(
            leading: const AdminFeatureIcon(Icons.password),
            title: const Text('Change password'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _changePassword(context),
          )),
        ],
      );
}

Future<Map<String, dynamic>?> _editRecord(BuildContext context, {
  required String title,
  required Map<String, dynamic> initial,
  required Map<String, String> fields,
  bool status = false,
}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _RecordEditor(title: title, initial: initial, fields: fields, status: status),
  );
}

class _RecordEditor extends StatefulWidget {
  const _RecordEditor({required this.title, required this.initial, required this.fields, required this.status});

  final String title;
  final Map<String, dynamic> initial;
  final Map<String, String> fields;
  final bool status;

  @override
  State<_RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<_RecordEditor> {
  late final controllers = {
    for (final key in widget.fields.keys)
      key: TextEditingController(text: widget.initial[key]?.toString() ?? ''),
  };
  late var active = widget.initial['is_active'] != false;

  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in widget.fields.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: controllers[entry.key],
                      obscureText: entry.key.toLowerCase().contains('password'),
                      decoration: InputDecoration(labelText: entry.value),
                    ),
                  ),
                if (widget.status)
                  SwitchListTile(
                    secondary: const AdminFeatureIcon(Icons.toggle_on_outlined, size: 34),
                    title: const Text('Active'),
                    value: active,
                    onChanged: (value) => setState(() => active = value),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, <String, dynamic>{
              for (final entry in controllers.entries) entry.key: entry.value.text,
              if (widget.status) 'is_active': active,
            }),
            child: const Text('Save'),
          ),
        ],
      );
}

Future<bool> _confirm(BuildContext context, String message) async => await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
        ],
      ),
    ) ?? false;

void _showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
}
