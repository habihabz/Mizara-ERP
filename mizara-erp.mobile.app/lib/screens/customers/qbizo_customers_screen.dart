import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/services/contact_saver.dart';
import '../../core/services/qbizo_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../providers/auth_provider.dart';

const _waGreen = Color(0xFF25D366);
const _waDark = Color(0xFF128C7E);

/// One Qbizo customer with their WhatsApp community invite status.
class QbizoCustomer {
  final String name;
  final String phone;
  final String code;
  final String address;
  final int bills;
  final double spent;
  final DateTime? lastVisit;
  final String? wa; // WhatsApp number with country code (91…), null when the phone is not usable
  String? status; // Invited | Joined | Declined | null = not invited
  int invites = 0;
  DateTime? lastInvited;

  QbizoCustomer.fromRow(QbizoRow r)
    : name = Fmt.str(r['name']).trim(),
      phone = Fmt.str(r['phone']).trim(),
      code = Fmt.str(r['code']),
      address = Fmt.str(r['address']).trim(),
      bills = Fmt.toInt(r['bills']),
      spent = Fmt.toDouble(r['spent']),
      lastVisit = Fmt.date(r['last_visit']),
      wa = toWhatsApp(Fmt.str(r['phone']));

  /// Same rule as the web page (WhatsAppInviteService.toWhatsApp): 10 digits → 91 + number.
  static String? toWhatsApp(String phone) {
    final d = phone.replaceAll(RegExp(r'\D'), '');
    if (d.length == 10) return '91$d';
    if (d.length == 11 && d.startsWith('0')) return '91${d.substring(1)}';
    if (d.length == 12 && d.startsWith('91')) return d;
    if (d.length > 10 && d.length <= 15) return d;
    return null;
  }
}

/// Offline ERP customers (Qbizo report "customers") and their WhatsApp community invites — same data as the web
/// page Offline ERP > Qbizo Customers. WhatsApp cannot add people to a Community by API, so Invite opens WhatsApp
/// with the invite message ready (press Send there) and records the invite so nobody is messaged twice.
/// "Invite next" walks through the customers not invited yet, one tap each. Invite also saves the customer to the
/// phone's contact list (installed app only), so they can be picked when adding members to the community.
class QbizoCustomersScreen extends StatefulWidget {
  const QbizoCustomersScreen({super.key});

  @override
  State<QbizoCustomersScreen> createState() => _QbizoCustomersScreenState();
}

class _QbizoCustomersScreenState extends State<QbizoCustomersScreen> {
  List<QbizoCustomer> _all = [];
  bool _loading = true;
  String? _error;
  String _link = '';
  String _message =
      'Hi {name}, thank you for shopping at Mizara Fancy! Join our WhatsApp community for new arrivals and offers: {link}';
  String _search = '';
  String _filter = 'none'; // all | none | Invited | Joined | Declined | nophone
  final Set<String> _busy = {};
  bool _savingContacts = false;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        QbizoApi.rows('customers', {}),
        _invites(),
        _constant('WHATSAPP_COMMUNITY_LINK'),
        _constant('WHATSAPP_INVITE_MESSAGE'),
      ]);
      final rows = results[0] as List<QbizoRow>;
      final invites = results[1] as Map<String, Map<String, dynamic>>;
      _link = (results[2] as String).trim();
      final msg = (results[3] as String).trim();
      if (msg.isNotEmpty) _message = msg;
      _all = rows.map(QbizoCustomer.fromRow).toList()
        ..sort((a, b) => (b.lastVisit ?? DateTime(2000)).compareTo(a.lastVisit ?? DateTime(2000)));
      for (final c in _all) {
        final i = c.wa == null ? null : invites[c.wa];
        if (i != null) {
          c.status = Fmt.str(i['wi_status']).isEmpty ? null : Fmt.str(i['wi_status']);
          c.invites = Fmt.toInt(i['wi_invite_count']);
          c.lastInvited = Fmt.date(i['wi_last_invited']);
        }
      }
    } on QbizoNoAccess {
      _error = 'Your role cannot read Qbizo customers. Ask the admin to give the role the Qbizo Customers page.';
    } on QbizoSignedOut {
      return;
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<Map<String, Map<String, dynamic>>> _invites() async {
    final res = await ApiService.post(ApiConstants.whatsAppInvitesEndpoint, body: {});
    if (res.statusCode != 200) return {};
    final list = jsonDecode(res.body);
    if (list is! List) return {};
    return {for (final i in list) Fmt.str(i['wi_phone']): Map<String, dynamic>.from(i as Map)};
  }

  Future<String> _constant(String key) async {
    try {
      final res = await ApiService.post(ApiConstants.constantByKeyEndpoint, body: key);
      if (res.statusCode != 200 || res.body.isEmpty) return '';
      final j = jsonDecode(res.body);
      return j is Map ? Fmt.str(j['cn_value']) : '';
    } catch (_) {
      return '';
    }
  }

  // ───────── filtering ─────────
  List<QbizoCustomer> get _view {
    final q = _search.trim().toLowerCase();
    return _all.where((c) {
      if (q.isNotEmpty && !'${c.name} ${c.phone} ${c.address} ${c.code}'.toLowerCase().contains(q)) return false;
      switch (_filter) {
        case 'none':
          return c.wa != null && c.status == null;
        case 'nophone':
          return c.wa == null;
        case 'all':
          return true;
        default:
          return c.status == _filter;
      }
    }).toList();
  }

  int _count(bool Function(QbizoCustomer) test) => _all.where(test).length;

  // ───────── actions ─────────
  String _textFor(QbizoCustomer c) {
    final first = c.name.split(RegExp(r'\s+')).first;
    final name = first.isEmpty ? 'there' : first[0].toUpperCase() + first.substring(1).toLowerCase();
    return _message.replaceAll('{name}', name).replaceAll('{link}', _link);
  }

  Future<void> _invite(QbizoCustomer c) async {
    if (_link.isEmpty) {
      _showNoLink();
      return;
    }
    // save to the phone's contacts first: the permission prompt shows here, before WhatsApp opens
    final contact = await ContactSaver.save(c.name, c.wa!);
    if (!mounted) return;
    final uri = Uri.parse('https://wa.me/${c.wa}?text=${Uri.encodeComponent(_textFor(c))}');
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) {
      _toast('Could not open WhatsApp${_contactNote(contact)}', error: true);
      return;
    }
    await _save(c, 'Invited', 'Invite to ${c.name} recorded${_contactNote(contact)} — press Send in WhatsApp');
  }

  String _contactNote(ContactSaveResult r) => switch (r) {
    ContactSaveResult.saved => ', saved to contacts',
    ContactSaveResult.exists => ', already in contacts',
    ContactSaveResult.denied => ' (contacts not allowed)',
    ContactSaveResult.failed => ' (could not save contact)',
    ContactSaveResult.unsupported => '',
  };

  Future<void> _saveContact(QbizoCustomer c) async {
    final r = await ContactSaver.save(c.name, c.wa!);
    if (!mounted) return;
    switch (r) {
      case ContactSaveResult.saved:
        _toast('${c.name} saved to contacts');
      case ContactSaveResult.exists:
        _toast('${c.name} is already in your contacts');
      case ContactSaveResult.denied:
        _toast('Allow Contacts for Mizara ERP in the phone settings', error: true);
      case ContactSaveResult.unsupported:
        _toast('Saving contacts works in the installed app only', error: true);
      case ContactSaveResult.failed:
        _toast('Could not save the contact', error: true);
    }
  }

  /// Saves every customer in the current list (with a phone) to the phone's contacts, skipping ones already there.
  Future<void> _saveListToContacts() async {
    if (!ContactSaver.supported) {
      _toast('Saving contacts works in the installed app only', error: true);
      return;
    }
    final people = [
      for (final c in _view)
        if (c.wa != null) (c.name, c.wa!),
    ];
    if (people.isEmpty) {
      _toast('No phone numbers in this list', error: true);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Save ${people.length} customers to contacts?'),
        content: const Text(
          'They are saved with company "${ContactSaver.company}". Numbers already in your contacts are skipped.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _savingContacts = true);
    (int, int)? r;
    String? err;
    try {
      r = await ContactSaver.saveAll(people);
    } catch (e) {
      err = 'Could not save contacts';
    }
    if (!mounted) return;
    setState(() => _savingContacts = false);
    if (err != null) {
      _toast(err, error: true);
    } else if (r == null) {
      _toast('Allow Contacts for Mizara ERP in the phone settings', error: true);
    } else {
      _toast('${r.$1} saved to contacts${r.$2 > 0 ? ', ${r.$2} already there' : ''}');
    }
  }

  /// First customer in the current list who has a phone and was not invited yet.
  QbizoCustomer? get _next {
    for (final c in _view) {
      if (c.wa != null && c.status == null && !_busy.contains(c.wa)) return c;
    }
    return null;
  }

  Future<void> _save(QbizoCustomer c, String status, String okText) async {
    setState(() => _busy.add(c.wa!));
    final user = context.read<AuthProvider>().currentUser;
    String? err;
    try {
      final res = await ApiService.post(
        ApiConstants.whatsAppInviteSaveEndpoint,
        body: {'wi_phone': c.wa, 'wi_name': c.name, 'wi_status': status, 'wi_user': user?.id ?? 0},
      );
      final j = res.body.isEmpty ? null : jsonDecode(res.body);
      if (res.statusCode != 200 || j is! Map || Fmt.toInt(j['id']) <= 0) {
        err = j is Map ? Fmt.str(j['message']) : 'Could not save (${res.statusCode})';
      }
    } catch (e) {
      err = 'Could not save';
    }
    if (!mounted) return;
    setState(() {
      _busy.remove(c.wa);
      if (err == null) {
        if (status == 'Invited') {
          c.invites++;
          c.lastInvited = DateTime.now();
        }
        c.status = status;
      }
    });
    _toast(err ?? okText, error: err != null);
  }

  Future<void> _forget(QbizoCustomer c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Forget the invite to ${c.name}?'),
        content: const Text('Use this if it went to the wrong number or was not sent.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Forget invite')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy.add(c.wa!));
    String? err;
    try {
      final res = await ApiService.post(ApiConstants.whatsAppInviteDeleteEndpoint, body: {'wi_phone': c.wa});
      final j = res.body.isEmpty ? null : jsonDecode(res.body);
      if (res.statusCode != 200 || j is! Map || Fmt.toInt(j['id']) <= 0) {
        err = j is Map ? Fmt.str(j['message']) : 'Could not remove';
      }
    } catch (_) {
      err = 'Could not remove';
    }
    if (!mounted) return;
    setState(() {
      _busy.remove(c.wa);
      if (err == null) {
        c.status = null;
        c.invites = 0;
        c.lastInvited = null;
      }
    });
    _toast(err ?? 'Invite removed', error: err != null);
  }

  /// The numbers of the customers shown (+91…, one per line), e.g. to add them to a WhatsApp group in one go.
  Future<void> _copyNumbers() async {
    final nums = _view.where((c) => c.wa != null).map((c) => '+${c.wa}').toList();
    if (nums.isEmpty) {
      _toast('No phone numbers in this list', error: true);
      return;
    }
    await Clipboard.setData(ClipboardData(text: nums.join('\n')));
    _toast('${nums.length} numbers copied');
  }

  Future<void> _copyLink() async {
    if (_link.isEmpty) {
      _showNoLink();
      return;
    }
    await Clipboard.setData(ClipboardData(text: _link));
    _toast('Community link copied');
  }

  void _showNoLink() => showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Community link not set'),
      content: const Text(
        'Add the WhatsApp community invite link first on the web ERP:\n'
        'Config > Constants > WHATSAPP_COMMUNITY_LINK\n\n'
        '(WhatsApp > your Community > Invite members > Copy link)',
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );

  void _toast(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: error ? AppTheme.danger : AppTheme.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  // ───────── UI ─────────
  @override
  Widget build(BuildContext context) {
    final view = _loading ? <QbizoCustomer>[] : _view;
    final next = _loading ? null : _next;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customers'),
        actions: [
          IconButton(tooltip: 'Copy community link', icon: const Icon(Icons.link_rounded), onPressed: _copyLink),
          if (ContactSaver.supported)
            IconButton(
              tooltip: 'Save this list to contacts',
              icon: _savingContacts
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.person_add_alt_1_rounded),
              onPressed: _loading || _savingContacts ? null : _saveListToContacts,
            ),
          IconButton(
            tooltip: 'Copy numbers in this list',
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: _copyNumbers,
          ),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      floatingActionButton: next == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: _waGreen,
              foregroundColor: Colors.white,
              onPressed: () => _invite(next),
              icon: const Icon(Icons.send_rounded),
              label: Text('Invite next · ${next.name.split(RegExp(r'\s+')).first}'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? RefreshIndicator(
              onRefresh: _load,
              child: ListView(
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
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: _header()),
                  if (view.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text('No customers in this list', textAlign: TextAlign.center),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                      sliver: SliverList.separated(
                        itemCount: view.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => _card(view[i]),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _header() {
    final phone = _count((c) => c.wa != null);
    final pending = _count((c) => c.wa != null && c.status == null);
    final invited = _count((c) => c.status == 'Invited');
    final joined = _count((c) => c.status == 'Joined');
    final declined = _count((c) => c.status == 'Declined');
    final pct = phone == 0 ? 0 : (joined * 100 / phone).round();
    final chips = <(String, String, int)>[
      ('none', 'Not invited', pending),
      ('Invited', 'Invited', invited),
      ('Joined', 'Joined', joined),
      ('Declined', 'Declined', declined),
      ('all', 'All', _all.length),
      ('nophone', 'No phone', _all.length - phone),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_waDark, _waGreen]),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Wrap(
              spacing: 20,
              runSpacing: 10,
              children: [
                _kpi('Joined', '$joined', '$pct% of $phone with phone'),
                _kpi('Invited', '$invited', 'waiting to join'),
                _kpi('Not invited', '$pending', '${_all.length} customers in Qbizo'),
              ],
            ),
          ),
          if (_link.isEmpty)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Set the community invite link before inviting: web ERP > Config > Constants > WHATSAPP_COMMUNITY_LINK.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _search = v),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search name, phone or place',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () => setState(() {
                        _searchCtrl.clear();
                        _search = '';
                      }),
                    ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (key, label, n) in chips)
                ChoiceChip(
                  label: Text('$label $n'),
                  selected: _filter == key,
                  onSelected: (_) => setState(() => _filter = key),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          if (_filter == 'none' && pending > 0)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Invite opens WhatsApp with the message ready — press Send there, then come back for the next.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _kpi(String label, String value, String sub) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
      ),
      Text(
        value,
        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
      ),
      Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 11)),
    ],
  );

  Widget _card(QbizoCustomer c) {
    final busy = c.wa != null && _busy.contains(c.wa);
    final (badge, badgeColor) = switch (c.status) {
      'Joined' => ('Joined', AppTheme.success),
      'Invited' => ('Invited${c.invites > 1 ? ' ×${c.invites}' : ''}', AppTheme.warning),
      'Declined' => ('Declined', AppTheme.danger),
      _ => (c.wa == null ? 'No phone' : 'Not invited', AppTheme.textMuted),
    };
    final facts = [
      if (c.bills > 0) '${c.bills} bill${c.bills == 1 ? '' : 's'}',
      if (c.spent > 0) Fmt.money(c.spent, compact: true),
      if (c.lastVisit != null) 'last ${Fmt.day(c.lastVisit)}',
    ].join(' · ');

    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border(left: BorderSide(color: badgeColor, width: 4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name.isEmpty ? '(no name)' : c.name,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                      if (c.phone.isNotEmpty || c.address.isNotEmpty)
                        Text(
                          [c.phone, c.address].where((x) => x.isNotEmpty).join(' · '),
                          style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                        ),
                      if (facts.isNotEmpty)
                        Text(facts, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: badgeColor),
                  ),
                ),
              ],
            ),
            if (c.wa != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  else ...[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: _waGreen, visualDensity: VisualDensity.compact),
                      onPressed: () => _invite(c),
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: Text(c.status == null ? 'Invite' : 'Invite again'),
                    ),
                    if (c.status != 'Joined')
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: () => _save(c, 'Joined', '${c.name} marked as joined'),
                        icon: const Icon(Icons.check_rounded, size: 16),
                        label: const Text('Joined'),
                      ),
                    PopupMenuButton<String>(
                      tooltip: 'More',
                      icon: const Icon(Icons.more_horiz_rounded),
                      onSelected: (v) async {
                        switch (v) {
                          case 'call':
                            await launchUrl(Uri.parse('tel:+${c.wa}'));
                          case 'contact':
                            await _saveContact(c);
                          case 'copy':
                            await Clipboard.setData(ClipboardData(text: '+${c.wa}'));
                            _toast('Number copied');
                          case 'declined':
                            await _save(c, 'Declined', '${c.name} marked as declined');
                          case 'forget':
                            await _forget(c);
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'call', child: Text('Call')),
                        if (ContactSaver.supported)
                          const PopupMenuItem(value: 'contact', child: Text('Save to contacts')),
                        const PopupMenuItem(value: 'copy', child: Text('Copy number')),
                        if (c.status != 'Declined')
                          const PopupMenuItem(value: 'declined', child: Text('Mark as declined')),
                        if (c.status != null) const PopupMenuItem(value: 'forget', child: Text('Forget invite')),
                      ],
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
