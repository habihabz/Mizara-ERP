import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/storage_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/full_site.dart';
import '../../providers/auth_provider.dart';
import '../dashboard/dashboard_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _rememberMe = true;

  @override
  void initState() {
    super.initState();
    _loadSavedUsername();
  }

  Future<void> _loadSavedUsername() async {
    final saved = await StorageService.getSavedUsername();
    if (saved != null && saved.isNotEmpty) {
      setState(() {
        _usernameController.text = saved;
      });
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    final auth = context.read<AuthProvider>();
    final success = await auth.login(_usernameController.text, _passwordController.text, remember: _rememberMe);

    if (!mounted) return;

    if (success) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const DashboardScreen()));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  auth.errorMessage ?? 'Login failed. Please check your credentials.',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
          backgroundColor: AppTheme.danger,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
    }
  }

  void _showServerSettingsDialog() {
    final auth = context.read<AuthProvider>();
    final controller = TextEditingController(text: auth.serverUrl);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final currentUrl = controller.text.trim();
          final isProd = currentUrl.isEmpty || currentUrl == ApiConstants.defaultProductionUrl;
          final isLocal = currentUrl == ApiConstants.defaultLocalUrl;
          final isEmulator = currentUrl == ApiConstants.defaultAndroidEmulatorUrl;

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.dns_rounded, color: AppTheme.primary),
                SizedBox(width: 10),
                Text('Server Configuration', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Default is the production server (erp.mizarafancy.com). Only change if connecting to a local test server:',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: controller,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    labelText: 'API Host URL',
                    hintText: 'https://...',
                    prefixIcon: const Icon(Icons.link, size: 20),
                    suffixIcon: isProd
                        ? const Tooltip(
                            message: 'Production server active',
                            child: Icon(Icons.verified, color: AppTheme.success, size: 18),
                          )
                        : const Tooltip(
                            message: 'Custom Test Server Active',
                            child: Icon(Icons.science, color: AppTheme.warning, size: 18),
                          ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Presets:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text(
                        'Production (Default)',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      avatar: Icon(Icons.cloud_done, size: 14, color: isProd ? Colors.white : AppTheme.primary),
                      selected: isProd,
                      selectedColor: AppTheme.primary,
                      labelStyle: TextStyle(
                        color: isProd ? Colors.white : AppTheme.textPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                      onSelected: (_) {
                        setDialogState(() {
                          controller.text = ApiConstants.defaultProductionUrl;
                        });
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Localhost (Test 7299)', style: TextStyle(fontSize: 11)),
                      avatar: Icon(Icons.computer, size: 14, color: isLocal ? Colors.white : AppTheme.textSecondary),
                      selected: isLocal,
                      selectedColor: AppTheme.primaryDark,
                      labelStyle: TextStyle(color: isLocal ? Colors.white : AppTheme.textPrimary, fontSize: 11),
                      onSelected: (_) {
                        setDialogState(() {
                          controller.text = ApiConstants.defaultLocalUrl;
                        });
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Android Emulator (Test)', style: TextStyle(fontSize: 11)),
                      avatar: Icon(
                        Icons.phone_android,
                        size: 14,
                        color: isEmulator ? Colors.white : AppTheme.textSecondary,
                      ),
                      selected: isEmulator,
                      selectedColor: AppTheme.primaryDark,
                      labelStyle: TextStyle(color: isEmulator ? Colors.white : AppTheme.textPrimary, fontSize: 11),
                      onSelected: (_) {
                        setDialogState(() {
                          controller.text = ApiConstants.defaultAndroidEmulatorUrl;
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  setDialogState(() {
                    controller.text = ApiConstants.defaultProductionUrl;
                  });
                },
                child: const Text('Reset to Default'),
              ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: () async {
                  await auth.setServerUrl(controller.text.trim());
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    return Scaffold(
      body: SingleChildScrollView(
        child: _MinHeight(
          minHeight: MediaQuery.of(context).size.height,
          child: Column(
            children: [
              // Header with Curved Gradient
              Container(
                width: double.infinity,
                padding: const EdgeInsets.only(top: 60, bottom: 40, left: 24, right: 24),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF0F766E), Color(0xFF115E59)],
                  ),
                  borderRadius: BorderRadius.only(bottomLeft: Radius.circular(36), bottomRight: Radius.circular(36)),
                ),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.topRight,
                      child: IconButton(
                        icon: const Icon(Icons.settings_outlined, color: Colors.white70),
                        tooltip: 'Server Settings',
                        onPressed: _showServerSettingsDialog,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.15),
                            blurRadius: 15,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Image.asset(
                        'assets/images/mizara-icon.png',
                        width: 70,
                        height: 70,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Icon(Icons.business_center, size: 48, color: AppTheme.primary),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Welcome to Mizara',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Enterprise Resource Planning Mobile Portal',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12),
                    ),
                  ],
                ),
              ),

              // Form Section
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 10),
                        const Text(
                          'Sign In',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Enter your ERP credentials to manage your store',
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                        ),
                        const SizedBox(height: 24),

                        // Username Field
                        TextFormField(
                          controller: _usernameController,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            hintText: 'e.g. admin',
                            prefixIcon: Icon(Icons.person_outline, size: 20),
                          ),
                          textInputAction: TextInputAction.next,
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Please enter your username';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        // Password Field
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            labelText: 'Password',
                            hintText: 'Enter your password',
                            prefixIcon: const Icon(Icons.lock_outline, size: 20),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                size: 20,
                                color: AppTheme.textSecondary,
                              ),
                              onPressed: () {
                                setState(() {
                                  _obscurePassword = !_obscurePassword;
                                });
                              },
                            ),
                          ),
                          onFieldSubmitted: (_) => _handleLogin(),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Please enter your password';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),

                        // Remember Me (wraps on very narrow screens)
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: Checkbox(
                                      value: _rememberMe,
                                      activeColor: AppTheme.primary,
                                      onChanged: (val) {
                                        setState(() {
                                          _rememberMe = val ?? true;
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Remember me',
                                    style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                                  ),
                                ],
                              ),
                              TextButton(
                                onPressed: _showServerSettingsDialog,
                                child: const Text(
                                  'Server Settings',
                                  style: TextStyle(fontSize: 12, color: AppTheme.primary, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),

                        // Login Button
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton(
                            onPressed: auth.isLoading ? null : _handleLogin,
                            child: auth.isLoading
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                                  )
                                : const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text('Sign In to ERP'),
                                      SizedBox(width: 8),
                                      Icon(Icons.arrow_forward_rounded, size: 18),
                                    ],
                                  ),
                          ),
                        ),

                        if (kIsWeb) ...[
                          const SizedBox(height: 8),
                          Center(
                            child: TextButton.icon(
                              onPressed: FullSite.open,
                              icon: const Icon(Icons.desktop_windows_outlined, size: 16),
                              label: const Text('Open full ERP (desktop view)', style: TextStyle(fontSize: 12)),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        _LinkButton(
                          icon: Icons.public_rounded,
                          label: 'Visit our website',
                          trailing: Icons.open_in_new_rounded,
                          onTap: () =>
                              launchUrl(Uri.parse('https://mizarafancy.com'), mode: LaunchMode.externalApplication),
                        ),
                        if (kIsWeb) ...[
                          const SizedBox(height: 10),
                          // /app/ shows the Android APK or the iPhone Safari Add to Home Screen steps
                          _LinkButton(
                            icon: defaultTargetPlatform == TargetPlatform.iOS
                                ? Icons.add_to_home_screen_rounded
                                : Icons.install_mobile_rounded,
                            label: defaultTargetPlatform == TargetPlatform.iOS
                                ? 'Install on iPhone (Add to Home Screen)'
                                : defaultTargetPlatform == TargetPlatform.android
                                ? 'Install the Android app'
                                : 'Install on Android or iPhone',
                            onTap: FullSite.androidApp,
                          ),
                        ],
                        const SizedBox(height: 16),

                        const Spacer(),

                        // Server Host badge
                        Center(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: _showServerSettingsDialog,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceMuted,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: auth.isProduction ? AppTheme.success : AppTheme.warning,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 260),
                                    child: Text(
                                      auth.isProduction ? 'Production server' : 'Test: ${auth.serverUrl}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: auth.isProduction ? FontWeight.w500 : FontWeight.w700,
                                        color: auth.isProduction ? AppTheme.textSecondary : AppTheme.warning,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.tune, size: 12, color: AppTheme.textMuted),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// At least [minHeight] tall (so the Spacer pushes the server badge down), taller when the content needs it
/// (small phones scroll instead of overflowing).
class _MinHeight extends StatelessWidget {
  final double minHeight;
  final Widget child;
  const _MinHeight({required this.minHeight, required this.child});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: minHeight),
    child: IntrinsicHeight(child: child),
  );
}

/// Cream / gold outlined link button, same look as the web login page ("Visit our website").
class _LinkButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final IconData? trailing;
  final VoidCallback onTap;
  const _LinkButton({required this.icon, required this.label, required this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF07533D);
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: green,
          backgroundColor: const Color(0xFFFBF8F1),
          side: const BorderSide(color: Color(0xFFCFA86E), width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), Icon(trailing, size: 13)],
          ],
        ),
      ),
    );
  }
}
