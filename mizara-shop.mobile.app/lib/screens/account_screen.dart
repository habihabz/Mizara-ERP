import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/api.dart';
import '../core/config.dart';
import '../core/fmt.dart';
import '../core/theme.dart';
import '../providers/account_provider.dart';
import '../widgets/common.dart';
import 'address_form_screen.dart';
import 'orders_screen.dart';

/// Account tab: sign in / create account when signed out; profile, orders, addresses when signed in.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<AccountProvider>();
    if (!acc.ready) return const Scaffold(body: Center(child: CircularProgressIndicator(color: Brand.green)));
    if (!acc.signedIn) return const SignInScreen(embedded: true);

    final c = acc.customer!;
    return Scaffold(
      appBar: AppBar(title: const Text('My account')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Brand.green, Brand.greenDark]),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: Brand.gold,
              child: Text(
                Fmt.s(c['name']).isNotEmpty ? Fmt.s(c['name'])[0].toUpperCase() : 'M',
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Hello, ${acc.firstName}', style: Brand.serif(size: 24, color: Colors.white)),
                Text(
                  [Fmt.s(c['email']), Fmt.s(c['phone'])].where((x) => x.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        _tile(context, Icons.receipt_long_outlined, 'My orders', 'Track, pay or cancel',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OrdersScreen()))),
        _tile(context, Icons.location_on_outlined, 'Addresses', 'Delivery address book',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressesScreen()))),
        _tile(context, Icons.person_outline_rounded, 'Profile', 'Name, email, mobile',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen()))),
        if (c['has_password'] == true)
          _tile(context, Icons.lock_outline_rounded, 'Change password', null,
              () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PasswordScreen()))),
        if (kDebugMode)
          _tile(context, Icons.dns_outlined, 'App settings (debug)', Api.baseUrl,
              () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DebugServerScreen()))),
        const SizedBox(height: 8),
        _tile(context, Icons.logout_rounded, 'Sign out', null, () async {
          await context.read<AccountProvider>().logout();
        }, color: Brand.red),
      ]),
    );
  }

  Widget _tile(BuildContext context, IconData icon, String title, String? sub, VoidCallback onTap, {Color? color}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            leading: Icon(icon, color: color ?? Brand.green),
            title: Text(title, style: TextStyle(fontWeight: FontWeight.w500, color: color)),
            subtitle: sub == null ? null : Text(sub, style: const TextStyle(fontSize: 12, color: Brand.muted)),
            trailing: color == null ? const Icon(Icons.chevron_right_rounded) : null,
            onTap: onTap,
          ),
        ),
      );
}

/// Sign in or create an account (same accounts as the website). Pops `true` when signed in.
class SignInScreen extends StatefulWidget {
  final bool embedded;
  final String? reason;
  const SignInScreen({super.key, this.embedded = false, this.reason});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _register = false;
  bool _busy = false;
  bool _showPw = false;
  String? _error;
  final _form = GlobalKey<FormState>();
  final _login = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();

  @override
  void dispose() {
    for (final c in [_login, _password, _name, _email, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final acc = context.read<AccountProvider>();
    try {
      if (_register) {
        await acc.register(name: _name.text, email: _email.text, phone: _phone.text, password: _password.text);
      } else {
        await acc.login(_login.text, _password.text);
      }
      if (!mounted) return;
      toast(context, 'Welcome, ${acc.firstName}!');
      if (!widget.embedded) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = e.toString());
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(_register ? 'Create account' : 'Sign in'),
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          const Icon(Icons.diamond_rounded, color: Brand.gold, size: 44),
          const SizedBox(height: 8),
          Text(AppConfig.shopName, textAlign: TextAlign.center, style: Brand.serif(size: 30)),
          const SizedBox(height: 4),
          Text(widget.reason ?? (_register ? 'Create your account to order and track deliveries' : 'Welcome back'),
              textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted)),
          const SizedBox(height: 24),
          if (_register) ...[
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name *'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Please enter your name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email *'),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim())
                  ? null
                  : 'Please enter a valid email address',
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Mobile number', hintText: '10-digit mobile'),
            ),
          ] else
            TextFormField(
              controller: _login,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.username, AutofillHints.email],
              decoration: const InputDecoration(labelText: 'Email or username'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your email or username' : null,
            ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _password,
            obscureText: !_showPw,
            autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'Password',
              helperText: _register ? 'At least 8 characters with a number or symbol' : null,
              suffixIcon: IconButton(
                icon: Icon(_showPw ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                onPressed: () => setState(() => _showPw = !_showPw),
              ),
            ),
            validator: (v) => (v ?? '').isEmpty ? 'Enter your password' : null,
            onFieldSubmitted: (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Brand.red)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(_register ? 'Create account' : 'Sign in'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => setState(() {
              _register = !_register;
              _error = null;
            }),
            child: Text(_register ? 'Already have an account? Sign in' : 'New here? Create an account'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Signed up on our website with Google? Set a password from your account page on shop.mizarafancy.com to sign in here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Brand.muted),
          ),
        ]),
      ),
    );
  }
}

class AddressesScreen extends StatefulWidget {
  const AddressesScreen({super.key});

  @override
  State<AddressesScreen> createState() => _AddressesScreenState();
}

class _AddressesScreenState extends State<AddressesScreen> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    context.read<AccountProvider>().loadAddresses().catchError((_) => <Json>[]).whenComplete(() {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final acc = context.watch<AccountProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Addresses')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Brand.green,
        foregroundColor: Colors.white,
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AddressFormScreen())),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add address'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Brand.green))
          : acc.addresses.isEmpty
              ? const EmptyState(icon: Icons.location_off_outlined, title: 'No addresses yet')
              : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
                  for (final a in acc.addresses)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Brand.line)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(
                              child: Text(Fmt.s(a['sca_name']), style: const TextStyle(fontWeight: FontWeight.w600))),
                          if (Fmt.s(a['sca_default_yn']) == 'Y')
                            const Chip(label: Text('Default', style: TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
                          Chip(label: Text(Fmt.s(a['sca_type']), style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
                        ]),
                        Text(addressText(a), style: const TextStyle(fontSize: 13, color: Brand.muted)),
                        Text('Phone ${Fmt.s(a['sca_phone'])}', style: const TextStyle(fontSize: 13, color: Brand.muted)),
                        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                          TextButton(
                            onPressed: () => Navigator.push(
                                context, MaterialPageRoute(builder: (_) => AddressFormScreen(address: a))),
                            child: const Text('Edit'),
                          ),
                          TextButton(
                            onPressed: () async {
                              try {
                                await acc.deleteAddress(Fmt.i(a['sca_id']));
                              } catch (e) {
                                if (context.mounted) toast(context, e.toString(), error: true);
                              }
                            },
                            child: const Text('Remove', style: TextStyle(color: Brand.red)),
                          ),
                        ]),
                      ]),
                    ),
                ]),
    );
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _name = TextEditingController(text: Fmt.s(context.read<AccountProvider>().customer?['name']));
  late final _email = TextEditingController(text: Fmt.s(context.read<AccountProvider>().customer?['email']));
  late final _phone = TextEditingController(text: Fmt.s(context.read<AccountProvider>().customer?['phone']));
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await context.read<AccountProvider>().updateProfile(name: _name.text, email: _email.text, phone: _phone.text);
      if (mounted) {
        toast(context, 'Profile saved');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Full name')),
          const SizedBox(height: 12),
          TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email')),
          const SizedBox(height: 12),
          TextField(
              controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile')),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
        ]),
      );
}

class PasswordScreen extends StatefulWidget {
  const PasswordScreen({super.key});

  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await context.read<AccountProvider>().changePassword(_current.text, _new.text);
      if (mounted) {
        toast(context, 'Password changed');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Change password')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: _current, obscureText: true, decoration: const InputDecoration(labelText: 'Current password')),
          const SizedBox(height: 12),
          TextField(
            controller: _new,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: 'New password', helperText: 'At least 8 characters with a number or symbol'),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Change password')),
        ]),
      );
}

/// Debug builds only: point the app at a local / test API.
class DebugServerScreen extends StatefulWidget {
  const DebugServerScreen({super.key});

  @override
  State<DebugServerScreen> createState() => _DebugServerScreenState();
}

class _DebugServerScreenState extends State<DebugServerScreen> {
  late final _url = TextEditingController(text: Api.baseUrl);

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('App settings')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: _url, decoration: const InputDecoration(labelText: 'Shop API base URL')),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            ActionChip(label: const Text('Production'), onPressed: () => _url.text = AppConfig.defaultBaseUrl),
            ActionChip(label: const Text('Emulator → local'), onPressed: () => _url.text = AppConfig.localBaseUrl),
          ]),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () async {
              final acc = context.read<AccountProvider>();
              await Api.setBaseUrl(_url.text);
              await acc.logout();
              if (context.mounted) {
                toast(context, 'Saved — restart the app to reload the catalogue');
                Navigator.pop(context);
              }
            },
            child: const Text('Save'),
          ),
        ]),
      );
}
