import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';
import '../../providers/staff_provider.dart';
import 'salary_screen.dart';

/// Staff attendance for one day: every active staff member with their start and end time.
/// "Start" / "End" stamp the current time. Inline edit: tap the start / end time or note chip on a row to change
/// just that and save at once; tap the rest of the row for the full sheet. Same data as the web Attendance page.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  Map<int, AttendanceEntry> _byStaff = {};
  bool _loading = true;
  String? _error;
  final Set<int> _busy = {};
  List<Map<String, dynamic>> _openDays = [];

  bool get _isToday => DateUtils.isSameDay(_day, DateTime.now());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final prov = context.read<StaffProvider>();
    try {
      await prov.loadStaff();
      final list = await prov.attendances(_day, _day);
      _byStaff = {for (final a in list) a.employee: a};
      try {
        _openDays = await prov.openAttendanceDays();
      } catch (_) {
        _openDays = [];
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  void _shift(int days) {
    final next = _day.add(Duration(days: days));
    if (next.isAfter(DateTime.now())) return;
    _day = next;
    _load();
  }

  Future<void> _pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (d != null) {
      _day = DateUtils.dateOnly(d);
      _load();
    }
  }

  TimeOfDay _now() {
    final n = TimeOfDay.now();
    return TimeOfDay(hour: n.hour, minute: n.minute);
  }

  Future<void> _save(AttendanceEntry a, {String? okText}) async {
    setState(() => _busy.add(a.employee));
    final user = context.read<AuthProvider>().currentUser;
    final res = await context.read<StaffProvider>().saveAttendance(a, user?.id ?? 0);
    if (!mounted) return;
    setState(() => _busy.remove(a.employee));
    if (res.ok) {
      _toast(okText ?? 'Saved');
      _load();
    } else {
      _toast(res.message.isEmpty ? 'Could not save' : res.message, error: true);
    }
  }

  void _start(Staff s) => _save(
    AttendanceEntry(employee: s.id, date: _day, start: _now()),
    okText: '${s.name} started',
  );

  void _end(AttendanceEntry a, Staff s) {
    final t = _now();
    if (a.start != null && AttendanceEntry.hoursBetween(a.start, t) <= 0) {
      _toast(
        'End time must be after the start time (${AttendanceEntry.fmtTime(a.start)}). Tap the row to fix it.',
        error: true,
      );
      return;
    }
    a.end = t;
    _save(a, okText: '${s.name} ended');
  }

  /// Inline edit of one time: time picker, then save straight away.
  Future<void> _editTime(Staff s, bool start) async {
    final existing = _byStaff[s.id];
    if (!start && existing == null) {
      _toast('Set the start time first', error: true);
      return;
    }
    final a = existing?.copy() ?? AttendanceEntry(employee: s.id, date: _day);
    final init = (start ? a.start : a.end) ?? (start ? const TimeOfDay(hour: 10, minute: 0) : _now());
    final t = await showTimePicker(
      context: context,
      initialTime: init,
      helpText: '${s.name} · ${start ? 'start' : 'end'} time',
    );
    if (t == null || !mounted) return;
    if (start) {
      a.start = t;
    } else {
      a.end = t;
    }
    if (a.end != null && AttendanceEntry.hoursBetween(a.start, a.end) <= 0) {
      _toast('End time must be after the start time', error: true);
      return;
    }
    _save(a, okText: '${s.name}: ${start ? 'start' : 'end'} ${AttendanceEntry.fmtTime(t)}');
  }

  /// Inline edit of the note (remarks) of a saved day.
  Future<void> _editNote(Staff s) async {
    final existing = _byStaff[s.id];
    if (existing == null) return;
    final ctrl = TextEditingController(text: existing.remarks);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Note · ${s.name}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 500,
          maxLines: 3,
          minLines: 1,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.pop(ctx, v),
          decoration: const InputDecoration(hintText: 'e.g. came late, bus strike'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (text == null || !mounted || text.trim() == existing.remarks.trim()) return;
    final a = existing.copy()..remarks = text.trim();
    _save(a, okText: '${s.name}: note saved');
  }

  Future<void> _edit(Staff s) async {
    final existing = _byStaff[s.id];
    final a = existing == null
        ? AttendanceEntry(employee: s.id, date: _day, start: const TimeOfDay(hour: 10, minute: 0))
        : existing.copy();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _AttendanceSheet(staff: s, entry: a, day: _day),
    );
    if (result == 'save') {
      _save(a);
    } else if (result == 'delete' && existing != null) {
      if (!mounted) return;
      final res = await context.read<StaffProvider>().deleteAttendance(existing.id);
      if (!mounted) return;
      if (res.ok) {
        _toast('Attendance removed');
        _load();
      } else {
        _toast(res.message, error: true);
      }
    }
  }

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppTheme.danger : AppTheme.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final staff = context.watch<StaffProvider>().activeStaff;
    final present = _byStaff.values.where((a) => staff.any((s) => s.id == a.employee)).toList();
    final hours = present.fold<double>(0, (t, a) => t + AttendanceEntry.hoursBetween(a.start, a.end));
    final working = present.where((a) => a.end == null).length;
    double pay = 0;
    for (final a in present) {
      final s = staff.firstWhere((x) => x.id == a.employee);
      pay += s.payType == 'Daily'
          ? s.rate
          : s.payType == 'Hourly'
          ? AttendanceEntry.hoursBetween(a.start, a.end) * s.rate
          : 0;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Staff Attendance'),
        actions: [
          if (context.watch<AuthProvider>().can('staff_salary'))
            IconButton(
              tooltip: 'Salary',
              icon: const Icon(Icons.calculate_rounded),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SalaryScreen())),
            ),
        ],
      ),
      body: Column(
        children: [
          Material(
            color: AppTheme.surface,
            child: Row(
              children: [
                IconButton(icon: const Icon(Icons.chevron_left_rounded), onPressed: () => _shift(-1)),
                Expanded(
                  child: InkWell(
                    onTap: _pickDay,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        _isToday ? 'Today · ${Fmt.day(_day)}' : Fmt.day(_day),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                  ),
                ),
                IconButton(icon: const Icon(Icons.chevron_right_rounded), onPressed: _isToday ? null : () => _shift(1)),
              ],
            ),
          ),
          if (!_loading && _error == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(Icons.how_to_reg_rounded, '${present.length} / ${staff.length} present', AppTheme.primary),
                  if (working > 0) _chip(Icons.timelapse_rounded, '$working working now', AppTheme.warning),
                  _chip(Icons.schedule_rounded, '${hours.toStringAsFixed(1)} h', AppTheme.info),
                  if (pay > 0)
                    _chip(
                      Icons.payments_outlined,
                      '${Fmt.money(pay, compact: true)} daily/hourly pay',
                      AppTheme.accent,
                    ),
                  if (_openDays.isNotEmpty)
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: _showOpenDays,
                      child: _chip(
                        Icons.warning_amber_rounded,
                        '${_openDays.length} earlier day(s) without end time',
                        AppTheme.danger,
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? ListView(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppTheme.danger),
                          ),
                        ),
                      ],
                    )
                  : staff.isEmpty
                  ? ListView(
                      children: const [
                        Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No active staff. Add staff on the web ERP (HR > Employees).',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                      itemCount: staff.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => _row(staff[i]),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// Earlier days without an end time: tap one to open that day and fix it.
  Future<void> _showOpenDays() async {
    final pick = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Days without end time', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            ..._openDays.map(
              (d) => ListTile(
                leading: const Icon(Icons.warning_amber_rounded, color: AppTheme.danger),
                title: Text(Fmt.str(d['e_name'])),
                subtitle: Text(
                  '${Fmt.day(d['a_date'])} · in ${Fmt.str(d['a_start_time'])} · ${Fmt.str(d['shop_name'])}',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.pop(ctx, Fmt.date(d['a_date'])),
              ),
            ),
          ],
        ),
      ),
    );
    if (pick != null) {
      _day = DateUtils.dateOnly(pick);
      _load();
    }
  }

  Widget _chip(IconData icon, String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 5),
        Text(
          text,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
        ),
      ],
    ),
  );

  /// Small outlined chip on a staff row; tap edits that one value.
  Widget _editChip(IconData icon, String text, VoidCallback? onTap) => Material(
    color: onTap == null ? AppTheme.background : AppTheme.primary.withValues(alpha: 0.06),
    borderRadius: BorderRadius.circular(8),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: onTap == null ? AppTheme.border : AppTheme.primary.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: onTap == null ? AppTheme.textMuted : AppTheme.primary),
            const SizedBox(width: 4),
            Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: onTap == null ? AppTheme.textMuted : AppTheme.primary,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _row(Staff s) {
    final a = _byStaff[s.id];
    final busy = _busy.contains(s.id);
    final h = a == null ? 0.0 : AttendanceEntry.hoursBetween(a.start, a.end);
    String status;
    Color color;
    if (a == null) {
      status = 'Not marked';
      color = AppTheme.textMuted;
    } else if (a.end == null) {
      status = 'Working now';
      color = AppTheme.warning;
    } else {
      status = '${h.toStringAsFixed(2)} h';
      color = AppTheme.success;
    }

    Widget action;
    if (busy) {
      action = const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2));
    } else if (a == null) {
      action = FilledButton.tonalIcon(
        onPressed: () => _isToday ? _start(s) : _edit(s),
        icon: const Icon(Icons.login_rounded, size: 18),
        label: Text(_isToday ? 'Start' : 'Add'),
      );
    } else if (a.end == null && _isToday) {
      action = FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: AppTheme.warning),
        onPressed: () => _end(a, s),
        icon: const Icon(Icons.logout_rounded, size: 18),
        label: const Text('End'),
      );
    } else {
      action = const Icon(Icons.check_circle_rounded, color: AppTheme.success);
    }

    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: busy ? null : () => _edit(s),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border(left: BorderSide(color: color, width: 4)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(
                      '${s.payType} · ${s.rateLabel}',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    // inline edit: tap a chip to change only that value
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _editChip(
                          Icons.login_rounded,
                          a?.start == null ? 'Start —' : 'In ${AttendanceEntry.fmtTime(a!.start)}',
                          busy ? null : () => _editTime(s, true),
                        ),
                        _editChip(
                          Icons.logout_rounded,
                          a?.end == null ? 'Out —' : 'Out ${AttendanceEntry.fmtTime(a!.end)}',
                          busy || a == null ? null : () => _editTime(s, false),
                        ),
                        if (a != null)
                          _editChip(
                            Icons.edit_note_rounded,
                            a.remarks.isEmpty ? 'Note' : 'Edit note',
                            busy ? null : () => _editNote(s),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      status,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
                    ),
                    if (a != null && (a.methodLabel.isNotEmpty || a.shopName.isNotEmpty))
                      Text(
                        [
                          a.methodLabel,
                          if (a.shopName.isNotEmpty && a.shopId != s.shopId) 'at ${a.shopName}',
                        ].where((x) => x.isNotEmpty).join(' · '),
                        style: TextStyle(fontSize: 12, color: a.self ? AppTheme.accent : AppTheme.textSecondary),
                      ),
                    if (a != null && a.corrected)
                      Text(
                        'Corrected · was ${a.origStart}–${a.origEnd.isEmpty ? 'no end' : a.origEnd}${a.correctedBy.isNotEmpty ? ' · ${a.correctedBy}' : ''}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.warning, fontWeight: FontWeight.w600),
                      ),
                    if (a != null && a.remarks.isNotEmpty)
                      Text(a.remarks, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              action,
            ],
          ),
        ),
      ),
    );
  }
}

/// Start / end time and remarks for one staff member on one day. Pops 'save', 'delete' or null.
class _AttendanceSheet extends StatefulWidget {
  final Staff staff;
  final AttendanceEntry entry;
  final DateTime day;
  const _AttendanceSheet({required this.staff, required this.entry, required this.day});

  @override
  State<_AttendanceSheet> createState() => _AttendanceSheetState();
}

class _AttendanceSheetState extends State<_AttendanceSheet> {
  AttendanceEntry get a => widget.entry;

  Future<void> _pick(bool start) async {
    final init = (start ? a.start : a.end) ?? (start ? const TimeOfDay(hour: 10, minute: 0) : TimeOfDay.now());
    final t = await showTimePicker(context: context, initialTime: init);
    if (t != null) setState(() => start ? a.start = t : a.end = t);
  }

  @override
  Widget build(BuildContext context) {
    final h = AttendanceEntry.hoursBetween(a.start, a.end);
    final bad = a.start != null && a.end != null && h <= 0;
    final s = widget.staff;
    final pay = s.payType == 'Daily'
        ? s.rate
        : s.payType == 'Hourly'
        ? h * s.rate
        : 0.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          Text(
            '${Fmt.day(widget.day)} · ${s.payType} ${s.rateLabel}',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
          ),
          if (a.id > 0 && (a.self || a.corrected))
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.info.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                [
                  if (a.self) 'Started by ${s.name} from the app (${a.methodLabel}).',
                  if (a.corrected) 'First entered as ${a.origStart}–${a.origEnd.isEmpty ? 'no end' : a.origEnd}.',
                  'Changing a time keeps the first-entered times — write the reason in Remarks.',
                ].join(' '),
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: _timeBox('Start time *', a.start, () => _pick(true), null)),
              const SizedBox(width: 12),
              Expanded(
                child: _timeBox(
                  'End time',
                  a.end,
                  () => _pick(false),
                  a.end == null ? null : () => setState(() => a.end = null),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            bad
                ? 'End time must be after the start time'
                : a.end == null
                ? 'No end time yet — hours are counted once it is set'
                : '${h.toStringAsFixed(2)} hours${pay > 0 ? ' · ${Fmt.money(pay)}' : ''}',
            style: TextStyle(fontWeight: FontWeight.w600, color: bad ? AppTheme.danger : AppTheme.textSecondary),
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: a.remarks,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: 'Remarks',
              isDense: true,
              counterText: '',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onChanged: (v) => a.remarks = v,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (a.id > 0)
                TextButton.icon(
                  onPressed: () => Navigator.pop(context, 'delete'),
                  icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.danger),
                  label: const Text('Remove', style: TextStyle(color: AppTheme.danger)),
                ),
              const Spacer(),
              FilledButton.icon(
                onPressed: a.start == null || bad ? null : () => Navigator.pop(context, 'save'),
                icon: const Icon(Icons.check_rounded),
                label: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timeBox(String label, TimeOfDay? t, VoidCallback onTap, VoidCallback? onClear) => InkWell(
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        suffixIcon: onClear == null
            ? const Icon(Icons.access_time_rounded, size: 18)
            : IconButton(icon: const Icon(Icons.clear_rounded, size: 18), onPressed: onClear),
      ),
      child: Text(
        t == null ? '—' : t.format(context),
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
  );
}
