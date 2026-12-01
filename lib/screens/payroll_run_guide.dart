import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../widgets/admin_feature_icon.dart';

class PayrollRunGuide extends StatefulWidget {
  const PayrollRunGuide({
    super.key,
    required this.loadReadiness,
    required this.openTask,
    this.initialMonth,
  });

  final Future<Map<String, dynamic>> Function(String month) loadReadiness;
  final void Function(String task, DateTime month) openTask;
  final DateTime? initialMonth;

  @override
  State<PayrollRunGuide> createState() => _PayrollRunGuideState();
}

class _PayrollRunGuideState extends State<PayrollRunGuide> {
  late DateTime _month =
      widget.initialMonth ?? DateTime.now().toUtc().add(const Duration(hours: 8));
  late Future<Map<String, dynamic>> _readiness = _load();

  Future<Map<String, dynamic>> _load() =>
      widget.loadReadiness(DateFormat('yyyy-MM').format(_month));

  Future<void> _pickMonth() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _month,
      firstDate: DateTime(2000),
      lastDate: DateTime(2099, 12, 31),
      helpText: 'Choose a date in the payroll month',
    );
    if (date == null || !mounted) return;
    setState(() {
      _month = date;
      _readiness = _load();
    });
  }

  Widget _step(String heading, String description, String task, IconData icon) =>
      Card(
        child: ListTile(
          leading: AdminFeatureIcon(icon, tone: AdminIconTone.teal),
          title: Text(heading, style: Theme.of(context).textTheme.titleMedium),
          subtitle: Text(description),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => widget.openTask(task, _month),
        ),
      );

  Widget _status(Map<String, dynamic> data) {
    final total = data['total'] as int? ?? 0;
    final ready = data['ready'] as int? ?? 0;
    final approval = data['approval'] as int? ?? 0;
    final oneOff = data['one_off_review'] as int? ?? 0;
    final released = data['released'] as int? ?? 0;
    final pending = data['scheduled_legacy'] as int? ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Month at a glance', style: Theme.of(context).textTheme.titleMedium),
          if (total == 0)
            const Text('No payroll records exist for this month yet.')
          else ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Chip(label: Text('$total payroll records')),
              Chip(label: Text('$ready ready to release')),
              Chip(label: Text('$released released')),
              if (approval > 0) Chip(label: Text('$approval need approval')),
              if (oneOff > 0) Chip(label: Text('$oneOff need one-off review')),
              if (pending > 0) Chip(label: Text('$pending scheduled under an earlier release')),
            ]),
          ],
          if (data['enabled'] == false)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Payslip publishing is disabled. See Payroll Controls.'),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text('Run monthly payroll', style: Theme.of(context).textTheme.headlineSmall),
      const Text('Choose the payroll month. Each step opens the screen where you can do the work.'),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          onPressed: _pickMonth,
          icon: const AdminFeatureIcon(Icons.calendar_month, size: 22),
          label: Text(DateFormat('MMMM yyyy').format(_month)),
        ),
        OutlinedButton.icon(
          onPressed: () => setState(() => _readiness = _load()),
          icon: const AdminFeatureIcon(Icons.refresh, size: 22),
          label: const Text('Refresh status'),
        ),
      ]),
      const SizedBox(height: 8),
      FutureBuilder<Map<String, dynamic>>(
        future: _readiness,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Could not load payroll status. Refresh to try again.'),
            );
          }
          return _status(snapshot.data!);
        },
      ),
      const SizedBox(height: 16),
      _step('1. Check attendance',
        'Check submitted days, approved overtime, public holidays, and unpaid leave.',
        'Attendance Review', Icons.fact_check_outlined),
      _step('2. Check employee rules',
        'Confirm the rate and allowances for the month. Schedule any ongoing changes before generating drafts.',
        'Check Payroll Rules', Icons.search),
      _step('3. Generate draft payroll',
        'Choose branches or employees and generate their payroll for the selected month.',
        'Generate payroll', Icons.account_balance_wallet_outlined),
      _step('4. Apply one-off items',
        'Apply any bonuses, commissions, or advance deductions to the draft. Check contributions, tax, and net pay in the payroll editor, then record review.',
        'One-off Payroll Items', Icons.playlist_add_outlined),
      _step('5. Approve payroll',
        'Review the payroll records and resolve any remaining holds before approval.',
        'Payroll Review', Icons.verified_outlined),
      _step('6. Schedule payslip release',
        'Choose a release time in Malaysia. Eligible payslips release when due.',
        'Payslip Release', Icons.schedule_send_outlined),
    ],
  );
}
