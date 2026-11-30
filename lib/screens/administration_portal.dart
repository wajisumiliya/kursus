import 'package:flutter/material.dart';

import '../services/app_service.dart';
import '../services/neon_api.dart';
import 'admin_dashboard.dart';

const _navy = Color(0xFF152942);
class _Setting {
  const _Setting(this.label, this.description);

  final String label;
  final String description;
}

const _settings = <String, _Setting>{
  'branch_login': _Setting('Branch login', 'Allow active branch accounts to sign in.'),
  'employee_login': _Setting('Employee login', 'Allow active employees to use self-service.'),
  'employee_profile_view': _Setting('View employee profile', 'Applies to signed-in employee accounts.'),
  'employee_profile_edit': _Setting('Edit employee contact details', 'Applies to signed-in employee accounts.'),
  'employee_attendance_view': _Setting('View employee attendance', 'Applies to signed-in employee accounts.'),
  'employee_roster_view': _Setting('View employee roster', 'Applies to signed-in employee accounts.'),
  'employee_payslip_view': _Setting('View employee payroll documents', 'Applies to signed-in employee accounts.'),
  'employee_payslip_download': _Setting('Download employee payslip PDFs', 'Applies to signed-in employee accounts.'),
  'employee_leave_apply': _Setting('Apply for employee leave', 'Applies to signed-in employee accounts.'),
  'employee_overtime_apply': _Setting('Apply for employee overtime', 'Applies to signed-in employee accounts.'),
  'employee_notifications': _Setting('Read employee notifications', 'Applies to signed-in employee accounts.'),
  'branch_employee_register': _Setting('Request new employees', 'Send branch registrations to an administrator for approval.'),
  'branch_employee_edit': _Setting('Edit branch employee work details', 'Allow changes to department and designation.'),
  'branch_employee_view': _Setting('View branch employees', 'Applies only to the assigned branch.'),
  'branch_roster_manage': _Setting('Manage branch rosters', 'Applies only to the assigned branch.'),
  'branch_overtime_submit': _Setting('Submit branch overtime', 'Submit overtime for employees in the assigned branch.'),
  'branch_leave_apply': _Setting('Submit branch leave', 'Submit leave for employees in the assigned branch.'),
  'branch_overtime_approve': _Setting('Review branch overtime', 'Applies only to the assigned branch.'),
  'branch_leave_approve': _Setting('Review branch leave', 'Applies only to the assigned branch.'),
  'branch_payroll_view': _Setting('View branch payroll', 'Show payroll with a recorded branch assignment.'),
  'branch_payslip_access': _Setting('View released branch payslips', 'Show released payroll with a recorded branch assignment.'),
  'branch_report_access': _Setting('View branch attendance reports', 'Show monthly attendance totals for the assigned branch.'),
  'branch_dashboard': _Setting('Branch dashboard', 'Allow a branch to load its own employee directory.'),
  'branch_attendance_view': _Setting('View attendance', 'Allow a branch to read its own attendance.'),
  'branch_attendance_entry': _Setting('Enter attendance', 'Allow a branch to create attendance rows.'),
  'branch_attendance_edit': _Setting('Edit attendance', 'Allow a branch to edit its own unsubmitted rows.'),
  'branch_attendance_submit': _Setting('Submit attendance', 'Send branch attendance to an administrator for review.'),
  'attendance_lock_after_approval': _Setting('Lock approved attendance', 'Require an audited reopening before editing approved attendance.'),
};

const _moduleSettings = <String, _Setting>{
  'attendance_entry_enabled': _Setting('Create attendance records', 'Allow new attendance rows, including imports and roster-driven entries.'),
  'attendance_editing_enabled': _Setting('Edit attendance records', 'Allow changes to existing attendance details. Review and submission remain available.'),
  'roster_maintenance_enabled': _Setting('Maintain shift rosters', 'Allow adding, editing, and removing daily and monthly roster rows.'),
  'attendance_printing_enabled': _Setting('Print attendance sheets', 'Allow attendance sheet printing and batch print requests.'),
};

const _payrollSettings = <String, _Setting>{
  'payroll_generation': _Setting('Create payroll records', 'Allow creating payroll rows and regeneration paths that use an upsert.'),
  'payslip_publishing': _Setting('Publish payslips', 'Allow manual and scheduled publishing. Existing published payslips stay available.'),
  'payroll_require_approval': _Setting('Require payroll approval', 'Require approval of current payroll before publishing a payslip.'),
  'payroll_lock_after_approval': _Setting('Lock approved payroll', 'Require an audited reopening before editing approved payroll.'),
};

const _delegationLabels = {
  'access_settings': 'Login and access settings',
  'payroll_controls': 'Payroll controls',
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

class _Destination {
  const _Destination(this.label, this.icon);

  final String label;
  final IconData icon;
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

  final destinations = const [
    _Destination('System Dashboard', Icons.dashboard_outlined),
    _Destination('Admin User Management', Icons.manage_accounts_outlined),
    _Destination('Branch Management', Icons.business_outlined),
    _Destination('Login and Access Control', Icons.lock_outline),
    _Destination('Module Control', Icons.toggle_on_outlined),
    _Destination('Payroll Controls', Icons.tune_outlined),
    _Destination('Payroll Configuration', Icons.calendar_month_outlined),
    _Destination('Attendance Review', Icons.fact_check_outlined),
    _Destination('Payroll Review', Icons.verified_outlined),
    _Destination('System Audit Logs', Icons.receipt_long_outlined),
    _Destination('Database Health', Icons.storage_outlined),
    _Destination('My Profile', Icons.person_outline),
  ];

  List<Widget> navigation({required bool drawer}) => [
        Padding(
          padding: const EdgeInsets.all(22),
          child: Image.asset('assets/hasani_management.png', height: 38),
        ),
        for (var index = 0; index < destinations.length; index++)
          ListTile(
            selected: index == selected,
            selectedTileColor: Colors.white12,
            selectedColor: Colors.white,
            textColor: Colors.white70,
            iconColor: Colors.white70,
            leading: Icon(destinations[index].icon),
            title: Text(destinations[index].label),
            onTap: () async {
              if (index == selected || !await _discardSettings() || !mounted) return;
              if (drawer) Navigator.of(context).pop();
              setState(() => selected = index);
            },
          ),
        const Divider(color: Colors.white24),
        ListTile(
          leading: const Icon(Icons.logout, color: Colors.white70),
          title: const Text('Logout', style: TextStyle(color: Colors.white70)),
          onTap: () async {
            if (!await _discardSettings() || !mounted) return;
            await AppService.instance.logout();
            if (mounted) {
              Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
            }
          },
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 860;
    final pages = [
      const _HealthPage(dashboard: true),
      const _AccountsPage(),
      const BranchAdministrationPage(),
      AdministrationSettingsPage(key: _configuration),
      AdministrationSettingsPage(key: _configuration, modules: true),
      AdministrationSettingsPage(key: _configuration, payroll: true),
      const PayrollPolicyPage(),
      const AttendanceReviewPage(),
      const PayrollReviewPage(),
      const _AuditPage(),
      const _HealthPage(),
      const _ProfilePage(),
    ];
    return Scaffold(
        appBar: AppBar(
          backgroundColor: _navy,
          title: Text(destinations[selected].label),
        ),
        drawer: compact
            ? Drawer(backgroundColor: _navy, child: ListView(children: navigation(drawer: true)))
            : null,
        body: Row(
          children: [
            if (!compact)
              SizedBox(
                width: 252,
                child: ColoredBox(
                  color: _navy,
                  child: ListView(children: navigation(drawer: false)),
                ),
              ),
            Expanded(key: ValueKey(selected), child: pages[selected]),
          ],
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
              icon: const Icon(Icons.logout),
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
                  OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
                  if (add != null)
                    FilledButton.icon(onPressed: add, icon: const Icon(Icons.add), label: const Text('Add')),
                ],
              ),
              const SizedBox(height: 12),
              if (snapshot.hasError) Text('${snapshot.error}'),
              if (snapshot.data?.isEmpty == true) const Text('No records to display.'),
              for (final row in snapshot.data ?? <Map<String, dynamic>>[]) builder(row),
            ],
          );
        },
      );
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
                      title: const Text('Restrict operational access'),
                      subtitle: const Text('Full operational access is the default for administrators.'),
                      value: restricted,
                      onChanged: (value) => update(() => restricted = value),
                    ),
                    if (restricted) ...[
                      for (final entry in _adminOperations.entries)
                        CheckboxListTile(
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
                        title: const Text('Allow all branches'),
                        value: allBranches,
                        onChanged: (value) => update(() => allBranches = value),
                      ),
                      if (!allBranches)
                        for (final branch in branchRows)
                          CheckboxListTile(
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
                  PopupMenuItem(value: 'scope', child: Text('Operational access')),
                  PopupMenuItem(value: 'delegate', child: Text('Configuration permissions')),
                  PopupMenuItem(value: 'revoke', child: Text('Revoke sessions')),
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
                const PopupMenuItem(value: 'login', child: Text('Login credentials')),
                if (AppService.instance.currentUser?.isSuperAdmin == true)
                  const PopupMenuItem(value: 'permissions', child: Text('Permissions')),
              ],
            ),
          ),
        ),
      );
}

class AttendanceReviewPage extends StatefulWidget {
  const AttendanceReviewPage({super.key});

  @override
  State<AttendanceReviewPage> createState() => _AttendanceReviewPageState();
}

class _AttendanceReviewPageState extends State<AttendanceReviewPage> {
  static const endpoint = '/api/administration/attendance-review';
  late var data = _fetchRows(endpoint, 'attendance');

  void reload() => setState(() => data = _fetchRows(endpoint, 'attendance'));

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
            title: Text("${row['name'] ?? row['employee_id']} · ${row['branch_id']}"),
            subtitle: Text("${row['attendance_date'].toString().split('T').first} · ${row['approval_status']}"),
            trailing: PopupMenuButton<String>(
              onSelected: (decision) => decide(row, decision),
              itemBuilder: (_) => row['approval_status'] == 'approved'
                  ? const [PopupMenuItem(value: 'reopen', child: Text('Reopen'))]
                  : const [
                      PopupMenuItem(value: 'approve', child: Text('Approve')),
                      PopupMenuItem(value: 'reject', child: Text('Reject')),
                      PopupMenuItem(value: 'return', child: Text('Return for correction')),
                    ],
            ),
          ),
        ),
      );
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
                        icon: const Icon(Icons.calendar_month),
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
                        title: const Text('Require payroll approval before publishing'),
                        value: requireApproval,
                        onChanged: (value) => update(() => requireApproval = value),
                      ),
                      SwitchListTile(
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
    }
  }

  @override
  Widget build(BuildContext context) => _RecordList(
        data: data,
        reload: reload,
        add: _schedule,
        builder: (row) => Card(
          child: ListTile(
            title: Text("Effective ${row['effective_month']}"),
            subtitle: Text(
              "${row['require_approval'] == true ? 'Approval required' : 'Approval optional'} · "
              "${row['lock_after_approval'] == true ? 'Locks after approval' : 'Editing allowed after approval'}\n"
              "Normal overtime ×${row['normal_overtime_multiplier']} · ${row['reason']} · ${row['created_by']}",
            ),
          ),
        ),
      );
}

class PayrollReviewPage extends StatefulWidget {
  const PayrollReviewPage({super.key});

  @override
  State<PayrollReviewPage> createState() => _PayrollReviewPageState();
}

class _PayrollReviewPageState extends State<PayrollReviewPage> {
  static const endpoint = '/api/administration/payroll-review';
  DateTime month = DateTime.now();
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
              icon: const Icon(Icons.calendar_month),
              label: Text('Payroll month $period'),
            ),
          ),
          Expanded(
            child: _RecordList(
              data: data,
              reload: () => setState(() => data = _load()),
              builder: (row) => Card(
                child: ListTile(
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

  Widget _settingCard(Map<String, dynamic> row) {
    final key = row['key'] as String;
    final setting = settings[key]!;
    if (!setting.label.toLowerCase().contains(query) &&
        !setting.description.toLowerCase().contains(query)) {
      return const SizedBox.shrink();
    }
    return Card(
      child: SwitchListTile(
        title: Text(setting.label),
        subtitle: Text("${setting.description}\nLast updated ${row['updated_at']}"),
        value: changes[key] ?? row['enabled'] == true,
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

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                onChanged: (value) => setState(() => query = value.trim().toLowerCase()),
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search settings'),
              ),
              const SizedBox(height: 14),
              for (final row in snapshot.data!)
                if (settings.containsKey(row['key'])) _settingCard(row),
              Wrap(
                spacing: 10,
                children: [
                  FilledButton(onPressed: busy || changes.isEmpty ? null : save, child: const Text('Save changes')),
                  OutlinedButton(
                    onPressed: busy ? null : () async {
                      if (await _confirm(context, 'Restore these settings to their defaults?') && mounted) {
                        setState(() {
                          changes
                            ..clear()
                            ..addEntries(settings.keys.map((key) => MapEntry(key, widget.modules || (widget.payroll ? key != 'payroll_require_approval' : key == 'attendance_lock_after_approval'))));
                        });
                        await save();
                      }
                    },
                    child: const Text('Reset defaults'),
                  ),
                ],
              ),
              if (changes.isNotEmpty) const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('Unsaved changes'),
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

class _HealthPage extends StatefulWidget {
  const _HealthPage({this.dashboard = false});

  final bool dashboard;

  @override
  State<_HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<_HealthPage> {
  late final status = NeonApi.jsonRequest('/api/administration/health', method: 'GET');

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (widget.dashboard)
            ListTile(
              title: Text('KURSUS Payroll', style: Theme.of(context).textTheme.headlineSmall),
              subtitle: const Text('Hasani Management & Consultancy Sdn. Bhd.'),
              trailing: OutlinedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AdminDashboard())),
                child: const Text('Payroll operations'),
              ),
            ),
          FutureBuilder(
            future: status,
            builder: (context, snapshot) => Card(
              child: ListTile(
                leading: const Icon(Icons.storage),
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
          ListTile(
            title: Text(AppService.instance.currentUser?.displayName ?? ''),
            subtitle: Text(AppService.instance.currentUser?.username ?? ''),
          ),
          ListTile(
            leading: const Icon(Icons.password),
            title: const Text('Change password'),
            onTap: () => _changePassword(context),
          ),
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
