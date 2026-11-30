import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/payroll.dart';
import 'supabase_service.dart';

class EmployeeLeaveRequestPage extends StatefulWidget {
  final Employee employee;

  const EmployeeLeaveRequestPage({super.key, required this.employee});

  @override
  State<EmployeeLeaveRequestPage> createState() =>
      _EmployeeLeaveRequestPageState();
}

class _EmployeeLeaveRequestPageState extends State<EmployeeLeaveRequestPage> {
  static const _pink = Color(0xFFF24F78);
  static const _paper = Color(0xFFFFFEF1);

  final _formKey = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _emergencyAddress = TextEditingController();
  final _emergencyPhone = TextEditingController();
  DateTime? _fromDate;
  DateTime? _toDate;
  String _leaveType = 'Unpaid Leave';
  bool _saving = false;
  Future<List<Map<String, dynamic>>>? _requests;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    _requests = SupabaseService.getEmployeeLeaveRequests(
      widget.employee.employeeId,
    );
  }

  @override
  void dispose() {
    _reason.dispose();
    _emergencyAddress.dispose();
    _emergencyPhone.dispose();
    super.dispose();
  }

  int get _days {
    if (_fromDate == null || _toDate == null || _toDate!.isBefore(_fromDate!)) {
      return 0;
    }
    return _toDate!.difference(_fromDate!).inDays + 1;
  }

  Future<void> _pickDate({required bool from}) async {
    final initial = from
        ? (_fromDate ?? DateTime.now())
        : (_toDate ?? _fromDate ?? DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(DateTime.now().year - 1),
      lastDate: DateTime(DateTime.now().year + 2),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        _fromDate = picked;
        if (_toDate != null && _toDate!.isBefore(picked)) _toDate = picked;
      } else {
        _toDate = picked;
      }
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_fromDate == null || _toDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select the leave start and end dates.')),
      );
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await SupabaseService.submitLeaveRequest({
        'employee_id': widget.employee.employeeId,
        'employee_name': widget.employee.name,
        'branch_id': widget.employee.branchId,
        'department': widget.employee.department,
        'designation': widget.employee.designation,
        'leave_type': _leaveType,
        'start_date': DateFormat('yyyy-MM-dd').format(_fromDate!),
        'end_date': DateFormat('yyyy-MM-dd').format(_toDate!),
        'total_days': _days,
        'reason': _reason.text.trim(),
        'address_during_leave': _emergencyAddress.text.trim(),
        'emergency_phone': _emergencyPhone.text.trim(),
      });
      _reason.clear();
      _emergencyAddress.clear();
      _emergencyPhone.clear();
      setState(() {
        _fromDate = null;
        _toDate = null;
        _refresh();
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Leave request sent to your branch for approval.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to submit leave request: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < 650;
    return ListView(
      padding: EdgeInsets.all(mobile ? 10 : 24),
      children: [
        Center(
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxWidth: 850),
            decoration: BoxDecoration(
              color: _paper,
              border: Border.all(color: _pink, width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .10),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  _header(mobile),
                  _bar('BORANG PERMOHONAN CUTI'),
                  Padding(
                    padding: EdgeInsets.all(mobile ? 12 : 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _leaveTypes(mobile),
                        const SizedBox(height: 12),
                        const Text(
                          'Permohonan cuti perlu diserahkan 5 hari sebelum tarikh bercuti kecuali cuti kecemasan.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _pink, fontSize: 11),
                        ),
                        const SizedBox(height: 22),
                        _employeeDetails(mobile),
                        const SizedBox(height: 14),
                        _dateSection(mobile),
                        const SizedBox(height: 14),
                        _lineField(
                          controller: _reason,
                          label: 'Sebab-sebab bercuti',
                          maxLines: 3,
                          required: true,
                        ),
                        const SizedBox(height: 14),
                        _lineField(
                          controller: _emergencyAddress,
                          label: 'Alamat semasa bercuti',
                          maxLines: 2,
                        ),
                        const SizedBox(height: 14),
                        _lineField(
                          controller: _emergencyPhone,
                          label: 'No. Tel / Hp',
                          keyboardType: TextInputType.phone,
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Text(
                              'Tarikh: ${DateFormat('dd/MM/yyyy').format(DateTime.now())}',
                              style:
                                  const TextStyle(color: _pink, fontSize: 11),
                            ),
                            const Spacer(),
                            Text(
                              widget.employee.name,
                              style: const TextStyle(
                                color: _pink,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _bar('SOKONGAN DAN KOMEN DARI PENGURUS CAWANGAN'),
                  _managerSupport(mobile),
                  _bar('UNTUK KEGUNAAN PEJABAT'),
                  _officialUse(mobile),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: _pink,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                      ),
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send_outlined),
                      label: Text(_saving
                          ? 'Sedang dihantar...'
                          : 'Hantar Permohonan Cuti'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        _requestHistory(),
      ],
    );
  }

  Widget _requestHistory() {
    return Center(
      child: SizedBox(
        width: double.infinity,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 850),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _pink.withValues(alpha: .25)),
          ),
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _requests,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = snapshot.data ?? const <Map<String, dynamic>>[];
              if (rows.isEmpty) {
                return const Text('No leave applications submitted yet.');
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'My Leave Applications',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 10),
                  for (final row in rows) _historyTile(row),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _historyTile(Map<String, dynamic> row) {
    final status = row['status']?.toString() ?? 'pending_branch';
    final approved = status == 'approved';
    final rejected = status == 'rejected';
    final color = approved
        ? Colors.green
        : rejected
            ? Colors.red
            : Colors.orange;
    final label = status == 'pending_branch'
        ? 'Waiting for branch'
        : status == 'pending_admin'
            ? 'Waiting for admin'
            : status.replaceAll('_', ' ');
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: .20)),
      ),
      child: Row(
        children: [
          Icon(Icons.event_note_outlined, color: color),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row['leave_type']?.toString() ?? 'Leave',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  '${row['start_date']} - ${row['end_date']}  •  ${row['total_days']} day(s)',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(30),
            ),
            child: Text(
              label.toUpperCase(),
              style: TextStyle(
                  color: color, fontSize: 9, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(bool mobile) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: mobile ? 12 : 28, vertical: 14),
      child: Row(
        children: [
          Image.asset(
            'assets/albaik_logo.png',
            width: mobile ? 150 : 260,
            height: 58,
            cacheWidth: 1000,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Text(
              'albaik',
              style: TextStyle(
                  color: _pink, fontSize: 38, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Managed by NEW COMPANY',
                  style: TextStyle(
                    color: _pink,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  'Branch: ${widget.employee.branchId.isEmpty ? '-' : widget.employee.branchId}',
                  style: const TextStyle(color: _pink, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bar(String title) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 6),
        color: _pink,
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            letterSpacing: .4,
          ),
        ),
      );

  Widget _leaveTypes(bool mobile) {
    const types = [
      ('Annual Leave', 'Cuti Tahunan'),
      ('Unpaid Leave', 'Cuti Tanpa Gaji'),
      ('Emergency Leave', 'Cuti Kecemasan'),
      ('Replacement Leave', 'Cuti Ganti'),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: types.map((type) {
        final selected = _leaveType == type.$1;
        return SizedBox(
          width: mobile ? double.infinity : 185,
          child: InkWell(
            onTap: () => setState(() => _leaveType = type.$1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              decoration: BoxDecoration(
                color: selected
                    ? _pink.withValues(alpha: .10)
                    : Colors.transparent,
                border: Border.all(color: _pink, width: 1.5),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      type.$2.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _pink,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    color: _pink,
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _employeeDetails(bool mobile) {
    final fields = [
      ('Nama', widget.employee.name),
      ('No. Kakitangan', widget.employee.employeeId),
      ('Jawatan', widget.employee.designation),
      ('Cuti mingguan', '-'),
    ];
    return Wrap(
      spacing: 18,
      runSpacing: 12,
      children: fields
          .map((field) => SizedBox(
                width: mobile ? double.infinity : 380,
                child: _readOnlyLine(field.$1, field.$2),
              ))
          .toList(),
    );
  }

  Widget _readOnlyLine(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: _pink, fontSize: 11)),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(bottom: 5),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _pink)),
            ),
            child: Text(value.isEmpty ? '-' : value),
          ),
        ],
      );

  Widget _dateSection(bool mobile) {
    final from = _fromDate == null
        ? 'Pilih tarikh'
        : DateFormat('dd/MM/yyyy').format(_fromDate!);
    final to = _toDate == null
        ? 'Pilih tarikh'
        : DateFormat('dd/MM/yyyy').format(_toDate!);
    final fromDay =
        _fromDate == null ? '-' : DateFormat('EEEE').format(_fromDate!);
    final toDay = _toDate == null ? '-' : DateFormat('EEEE').format(_toDate!);
    return Column(
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            _dateButton(
                'Dari tarikh', from, () => _pickDate(from: true), mobile),
            _dateButton('Hingga', to, () => _pickDate(from: false), mobile),
            SizedBox(
              width: mobile ? double.infinity : 130,
              child: _readOnlyLine('Jumlah hari', _days == 0 ? '-' : '$_days'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _readOnlyLine('Hari', fromDay)),
            const SizedBox(width: 18),
            Expanded(child: _readOnlyLine('Hingga', toDay)),
          ],
        ),
      ],
    );
  }

  Widget _managerSupport(bool mobile) {
    return Padding(
      padding: EdgeInsets.all(mobile ? 14 : 22),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            height: 92,
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _pink)),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _readOnlyLine('Tarikh', '')),
              const SizedBox(width: 24),
              Expanded(
                  child: _readOnlyLine(
                      'Tandatangan dan Cop Pengurus Cawangan', '')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dateButton(
      String label, String value, VoidCallback onTap, bool mobile) {
    return SizedBox(
      width: mobile ? double.infinity : 245,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: _pink, fontSize: 11)),
          OutlinedButton.icon(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              foregroundColor: _pink,
              side: const BorderSide(color: _pink),
              minimumSize: const Size.fromHeight(44),
              alignment: Alignment.centerLeft,
            ),
            icon: const Icon(Icons.calendar_month_outlined, size: 18),
            label: Text(value),
          ),
        ],
      ),
    );
  }

  Widget _lineField({
    required TextEditingController controller,
    required String label,
    int maxLines = 1,
    bool required = false,
    TextInputType? keyboardType,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      validator: required
          ? (value) => value == null || value.trim().isEmpty ? 'Required' : null
          : null,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: _pink),
        enabledBorder:
            const UnderlineInputBorder(borderSide: BorderSide(color: _pink)),
        focusedBorder: const UnderlineInputBorder(
            borderSide: BorderSide(color: _pink, width: 2)),
      ),
    );
  }

  Widget _officialUse(bool mobile) {
    return Padding(
      padding: EdgeInsets.all(mobile ? 14 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 24,
            runSpacing: 8,
            children: const [
              _ApprovalOption('Cuti diluluskan'),
              _ApprovalOption('Cuti tidak diluluskan'),
            ],
          ),
          const SizedBox(height: 15),
          _readOnlyLine('Sebab', ''),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(child: _readOnlyLine('Tarikh', '')),
              const SizedBox(width: 24),
              Expanded(child: _readOnlyLine('Pengurus HQ', '')),
            ],
          ),
        ],
      ),
    );
  }
}

class _ApprovalOption extends StatelessWidget {
  final String label;

  const _ApprovalOption(this.label);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            border: Border.all(color: _EmployeeLeaveRequestPageState._pink),
          ),
        ),
        const SizedBox(width: 7),
        Text(label,
            style:
                const TextStyle(color: _EmployeeLeaveRequestPageState._pink)),
      ],
    );
  }
}
