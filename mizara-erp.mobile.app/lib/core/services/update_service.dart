import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/app_theme.dart';
import 'storage_service.dart';

/// Android only: after sign-in (and when the app opens signed in) reads `<server>/app/mizara-erp.json`
/// (written by deploy/publish-android.ps1). A higher build than this app asks to update; below `min_build`
/// the update is required and the app cannot be used until it is installed. The APK opens in the browser,
/// which downloads it and hands it to Android's installer.
class UpdateService {
  static bool _checked = false;

  static Future<void> check(BuildContext context, {bool force = false}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    if (_checked && !force) return;
    _checked = true;
    try {
      final base = await StorageService.getServerUrl();
      final res = await http
          .get(Uri.parse('$base/app/mizara-erp.json?t=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return;
      final j = jsonDecode(res.body);
      if (j is! Map) return;
      final latest = int.tryParse('${j['build']}') ?? 0;
      final minBuild = int.tryParse('${j['min_build']}') ?? 0;
      final info = await PackageInfo.fromPlatform();
      final current = int.tryParse(info.buildNumber) ?? 0;
      if (latest <= current || !context.mounted) return;
      final url = '${j['url'] ?? '/app/mizara-erp.apk'}';
      await _ask(
        context,
        current: '${info.version} (${info.buildNumber})',
        latest: '${j['version']} ($latest)',
        notes: '${j['notes'] ?? ''}'.trim(),
        sizeMb: '${j['size_mb'] ?? ''}',
        required: current < minBuild,
        url: url.startsWith('http') ? url : '$base$url',
      );
    } catch (_) {
      // no version file (test server, offline …): carry on with this version
    }
  }

  static Future<void> _ask(BuildContext context,
      {required String current,
      required String latest,
      required String notes,
      required String sizeMb,
      required bool required,
      required String url}) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !required,
      builder: (c) => PopScope(
        canPop: !required,
        child: AlertDialog(
          icon: const Icon(Icons.system_update_rounded, color: AppTheme.primary, size: 36),
          title: Text(required ? 'Update required' : 'New version available'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Version $latest is ready${sizeMb.isNotEmpty ? ' ($sizeMb MB)' : ''}. You have $current.'),
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(notes, style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
            ],
            const SizedBox(height: 10),
            const Text('Tap Update, open the downloaded file and tap Update / Install.',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          ]),
          actions: [
            if (!required) TextButton(onPressed: () => Navigator.pop(c), child: const Text('Later')),
            FilledButton.icon(
              icon: const Icon(Icons.download_rounded),
              label: const Text('Update'),
              onPressed: () async {
                final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                if (!ok && c.mounted) {
                  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Open $url in the browser')));
                }
                if (!required && c.mounted) Navigator.pop(c);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Sign-out: check again after the next sign-in.
  static void reset() => _checked = false;
}
