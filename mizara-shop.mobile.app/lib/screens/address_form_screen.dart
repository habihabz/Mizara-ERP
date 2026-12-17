import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../core/config.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/account_provider.dart';
import '../widgets/common.dart';

/// One-line address for lists: "Flat 2, MG Road, near bus stand, Kochi, Kerala 682001".
String addressText(Json a) => [
      a['sca_line1'],
      a['sca_line2'],
      a['sca_landmark'],
      a['sca_city'],
      [Fmt.s(a['sca_state']), Fmt.s(a['sca_pincode'])].where((x) => x.isNotEmpty).join(' '),
    ].map(Fmt.s).where((x) => x.trim().isNotEmpty).join(', ');

/// Add / edit a delivery address (same fields and rules as the website's address book).
/// Pops with the saved address id.
class AddressFormScreen extends StatefulWidget {
  final Json? address;
  const AddressFormScreen({super.key, this.address});

  @override
  State<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends State<AddressFormScreen> {
  final _form = GlobalKey<FormState>();
  late final Json _a;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final acc = context.read<AccountProvider>();
    _a = widget.address != null
        ? Json.from(widget.address!)
        : {
            'sca_id': 0,
            'sca_name': Fmt.s(acc.customer?['name']),
            'sca_phone': Fmt.s(acc.customer?['phone']),
            'sca_type': 'Home',
            'sca_default_yn': acc.addresses.isEmpty ? 'Y' : 'N',
          };
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    _form.currentState!.save();
    setState(() => _saving = true);
    try {
      final body = {
        'sca_id': Fmt.i(_a['sca_id']),
        for (final k in ['sca_name', 'sca_phone', 'sca_pincode', 'sca_type', 'sca_line1', 'sca_line2', 'sca_landmark',
          'sca_city', 'sca_district', 'sca_state'])
          k: Fmt.s(_a[k]).trim().isEmpty ? null : Fmt.s(_a[k]).trim(),
        'sca_default_yn': Fmt.s(_a['sca_default_yn']) == 'Y' ? 'Y' : 'N',
      };
      final id = await context.read<AccountProvider>().saveAddress(body);
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _field(String key, String label,
          {bool required = false,
          int max = 200,
          TextInputType? keyboard,
          List<TextInputFormatter>? formatters,
          String? Function(String)? check,
          String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          initialValue: Fmt.s(_a[key]),
          maxLength: max,
          keyboardType: keyboard,
          inputFormatters: formatters,
          textCapitalization: keyboard == null ? TextCapitalization.words : TextCapitalization.none,
          decoration: InputDecoration(labelText: required ? '$label *' : label, hintText: hint, counterText: ''),
          validator: (v) {
            final t = (v ?? '').trim();
            if (required && t.isEmpty) return 'Required';
            return t.isEmpty ? null : check?.call(t);
          },
          onSaved: (v) => _a[key] = v ?? '',
        ),
      );

  @override
  Widget build(BuildContext context) {
    final editing = Fmt.i(_a['sca_id']) > 0;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Edit address' : 'New address')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Save address'),
          ),
        ),
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          _field('sca_name', 'Full name', required: true, max: 100),
          _field('sca_phone', 'Mobile number',
              required: true,
              max: 14,
              keyboard: TextInputType.phone,
              hint: '10-digit mobile',
              check: (v) => RegExp(r'^(\+?91[\s-]?)?[6-9]\d{9}$').hasMatch(v.replaceAll(' ', ''))
                  ? null
                  : 'Enter a valid 10-digit mobile number'),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _field('sca_pincode', 'PIN code',
                  required: true,
                  max: 6,
                  keyboard: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                  check: (v) => RegExp(r'^[1-9]\d{5}$').hasMatch(v) ? null : '6-digit PIN code'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: ['Home', 'Work', 'Other'].contains(_a['sca_type']) ? _a['sca_type'] : 'Home',
                  items: const [
                    DropdownMenuItem(value: 'Home', child: Text('Home')),
                    DropdownMenuItem(value: 'Work', child: Text('Work')),
                    DropdownMenuItem(value: 'Other', child: Text('Other')),
                  ],
                  onChanged: (v) => _a['sca_type'] = v,
                  decoration: const InputDecoration(labelText: 'Type'),
                ),
              ),
            ),
          ]),
          _field('sca_line1', 'Flat / house no., building', required: true),
          _field('sca_line2', 'Street, area, locality'),
          _field('sca_landmark', 'Landmark', max: 150, hint: 'e.g. opposite the bus stand'),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _field('sca_city', 'City / town', required: true, max: 100)),
            const SizedBox(width: 12),
            Expanded(child: _field('sca_district', 'District', max: 100)),
          ]),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              initialValue: AppConfig.indianStates.contains(_a['sca_state']) ? _a['sca_state'] : null,
              isExpanded: true,
              items: AppConfig.indianStates.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
              onChanged: (v) => _a['sca_state'] = v,
              validator: (v) => v == null ? 'Required' : null,
              decoration: const InputDecoration(labelText: 'State *'),
            ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            activeColor: Brand.green,
            value: Fmt.s(_a['sca_default_yn']) == 'Y',
            onChanged: (v) => setState(() => _a['sca_default_yn'] = v == true ? 'Y' : 'N'),
            title: const Text('Use as my default delivery address'),
          ),
        ]),
      ),
    );
  }
}
