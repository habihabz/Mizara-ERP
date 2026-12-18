import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/api_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';

/// A legal document attached to a shop (ERP Shops > Documents). status: Expired / Expiring / Valid / No expiry.
class ShopDoc {
  final int id;
  final int shop;
  final String type;
  final String number;
  final DateTime? issue;
  final DateTime? expiry;
  final String fileName;
  final String remarks;
  final int? daysLeft;
  final String status;

  ShopDoc.fromJson(Map<String, dynamic> j)
      : id = Fmt.toInt(j['sd_id']),
        shop = Fmt.toInt(j['sd_shop']),
        type = Fmt.str(j['sd_type']),
        number = Fmt.str(j['sd_number']),
        issue = Fmt.date(j['sd_issue_date']),
        expiry = Fmt.date(j['sd_expiry_date']),
        fileName = Fmt.str(j['sd_file_name']),
        remarks = Fmt.str(j['sd_remarks']),
        daysLeft = j['sd_days_left'] == null ? null : Fmt.toInt(j['sd_days_left']),
        status = Fmt.str(j['sd_status']);

  bool get isPdf => fileName.toLowerCase().endsWith('.pdf');

  String get statusText {
    final d = daysLeft;
    if (d == null) return 'No expiry';
    if (d < 0) return 'Expired ${-d} day${d == -1 ? '' : 's'} ago';
    if (d == 0) return 'Expires today';
    return status == 'Expiring' ? 'Expires in $d day${d == 1 ? '' : 's'}' : 'Valid';
  }
}

/// Shop details (GST, PAN, licences, address, default bank) and legal documents — view only.
/// Needs the "shop_documents" app screen and the Shop Documents option (or admin) in the ERP.
class ShopDocumentsScreen extends StatefulWidget {
  const ShopDocumentsScreen({super.key});

  @override
  State<ShopDocumentsScreen> createState() => _ShopDocumentsScreenState();
}

class _ShopDocumentsScreenState extends State<ShopDocumentsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _shops = [];
  List<ShopDoc> _docs = [];
  String? _opening;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<dynamic> _post(String endpoint, dynamic body) async {
    final res = await ApiService.post(endpoint, body: body);
    if (res.statusCode == 401) throw 'Your session ended. Please sign in again.';
    if (res.statusCode == 403) throw 'You do not have the Shop Documents permission. Ask the admin to give it in Menu Allocation > Options.';
    if (res.statusCode != 200) {
      try {
        final j = jsonDecode(res.body);
        if (j is Map && j['message'] != null) throw j['message'].toString();
      } on FormatException catch (_) {}
      throw 'Server error (${res.statusCode})';
    }
    return jsonDecode(res.body);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final shops = await _post(ApiConstants.shopsEndpoint, {});
      final docs = await _post(ApiConstants.shopDocumentsEndpoint, {'shop': 0});
      if (!mounted) return;
      setState(() {
        _shops = (shops as List).map((e) => Map<String, dynamic>.from(e)).where((s) => Fmt.str(s['s_active_yn']) != 'N').toList()
          ..sort((a, b) => Fmt.str(a['s_name']).compareTo(Fmt.str(b['s_name'])));
        _docs = (docs as List).map((e) => ShopDoc.fromJson(Map<String, dynamic>.from(e))).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// Gets a 5-minute signed link and hands the file to the phone's browser / PDF viewer.
  Future<void> _open(ShopDoc d) async {
    setState(() => _opening = '${d.id}');
    try {
      final j = await _post(ApiConstants.shopDocumentLinkEndpoint, d.id);
      final base = await StorageService.getServerUrl();
      final ok = await launchUrl(Uri.parse('$base${j['url']}'), mode: LaunchMode.externalApplication);
      if (!ok) throw 'Could not open the file';
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label copied'), duration: const Duration(seconds: 1)));
  }

  int get _renewCount => _docs.where((d) => d.status == 'Expired' || d.status == 'Expiring').length;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: const Text('Shop Details & Documents')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(padding: const EdgeInsets.all(24), children: [
                    const Icon(Icons.lock_outline_rounded, size: 48, color: AppTheme.textMuted),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.textSecondary)),
                    const SizedBox(height: 12),
                    Center(child: OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Try again'))),
                  ])
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                    children: [
                      if (_renewCount > 0)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppTheme.warning)),
                          child: Row(children: [
                            const Icon(Icons.warning_amber_rounded, color: Color(0xFF8A6100)),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text('$_renewCount document${_renewCount == 1 ? '' : 's'} expired or expiring within 30 days',
                                    style: const TextStyle(color: Color(0xFF8A6100), fontWeight: FontWeight.w600))),
                          ]),
                        ),
                      if (_shops.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('No shops', textAlign: TextAlign.center)),
                      ..._shops.map(_shopCard),
                    ],
                  ),
      ),
    );
  }

  Widget _shopCard(Map<String, dynamic> s) {
    final id = Fmt.toInt(s['s_id']);
    final docs = _docs.where((d) => d.shop == id).toList();
    final alerts = docs.where((d) => d.status == 'Expired' || d.status == 'Expiring').length;
    final address = [s['s_address'], s['s_city'], s['s_state'], s['s_pincode']].map(Fmt.str).where((x) => x.isNotEmpty).join(', ');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppTheme.border)),
      elevation: 0,
      child: ExpansionTile(
        initiallyExpanded: _shops.length == 1 || alerts > 0,
        shape: const Border(),
        leading: CircleAvatar(
            backgroundColor: AppTheme.primary.withValues(alpha: 0.1), child: const Icon(Icons.storefront_rounded, color: AppTheme.primary)),
        title: Text(Fmt.str(s['s_name']), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          [if (Fmt.str(s['s_gst_no']).isNotEmpty) 'GST ${s['s_gst_no']}', '${docs.length} document${docs.length == 1 ? '' : 's'}'].join(' · '),
          style: const TextStyle(fontSize: 12),
        ),
        trailing: alerts > 0
            ? Chip(
                label: Text('$alerts to renew', style: const TextStyle(fontSize: 11, color: Colors.white)),
                backgroundColor: AppTheme.danger,
                visualDensity: VisualDensity.compact)
            : null,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          _info('Legal name', s['s_legal_name']),
          _info('Owner', s['s_owner_name']),
          _info('GST number', s['s_gst_no'], copy: true),
          _info('PAN', s['s_pan_no'], copy: true),
          _info('Trade licence', _withExpiry(s['s_licence_no'], s['s_licence_expiry'])),
          _info('Shops & Establishment', _withExpiry(s['s_shop_est_no'], s['s_shop_est_expiry'])),
          _info('Address', address),
          _info('Phone', s['s_phone'], copy: true),
          _info('Email', s['s_email'], copy: true),
          _info('Default bank', s['s_bank_account_name']),
          _info('Currency', s['s_currency']),
          const Divider(height: 20),
          if (docs.isEmpty)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No documents attached yet (add them in the ERP: Shops > Documents)',
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12))),
          ...docs.map(_docTile),
        ],
      ),
    );
  }

  String _withExpiry(dynamic no, dynamic expiry) {
    final n = Fmt.str(no);
    final d = Fmt.date(expiry);
    if (n.isEmpty && d == null) return '';
    return [if (n.isNotEmpty) n, if (d != null) 'expires ${Fmt.day(expiry)}'].join(' · ');
  }

  Widget _info(String label, dynamic value, {bool copy = false}) {
    final v = Fmt.str(value);
    if (v.isEmpty) return const SizedBox.shrink();
    return InkWell(
      onLongPress: copy ? () => _copy(label, v) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, child: Text(label, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
          if (copy)
            InkWell(onTap: () => _copy(label, v), child: const Icon(Icons.copy_rounded, size: 16, color: AppTheme.textMuted)),
        ]),
      ),
    );
  }

  Widget _docTile(ShopDoc d) {
    final color = switch (d.status) {
      'Expired' => AppTheme.danger,
      'Expiring' => AppTheme.warning,
      'Valid' => AppTheme.success,
      _ => AppTheme.textMuted,
    };
    final busy = _opening == '${d.id}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(d.isPdf ? Icons.picture_as_pdf_rounded : Icons.image_rounded, color: d.isPdf ? AppTheme.danger : AppTheme.info),
      title: Text(d.type, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        [
          if (d.number.isNotEmpty) d.number,
          if (d.expiry != null) 'Expiry ${Fmt.day(d.expiry)}',
          if (d.remarks.isNotEmpty) d.remarks,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
          child: Text(d.statusText, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 4),
        busy
            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
            : const Text('Open', style: TextStyle(color: AppTheme.primary, fontSize: 12, fontWeight: FontWeight.w600)),
      ]),
      onTap: busy ? null : () => _open(d),
    );
  }
}
