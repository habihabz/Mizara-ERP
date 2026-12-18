import 'package:url_launcher/url_launcher.dart';
import '../services/storage_service.dart';

/// Switching between this mobile version and the full ERP website on a phone.
/// nginx sends phones from the ERP's pages to /m/ unless the `mz_full_site` cookie is set:
///   /full-site   sets the cookie and opens the full ERP (/login),
///   /mobile-site clears it and comes back here.
class FullSite {
  static Future<void> open() async {
    final base = await StorageService.getServerUrl();
    await launchUrl(Uri.parse('$base/full-site'), webOnlyWindowName: '_self');
  }

  /// Android app download page (/app/, deploy/publish-android.ps1).
  static Future<void> androidApp() async {
    final base = await StorageService.getServerUrl();
    await launchUrl(Uri.parse('$base/app/'), webOnlyWindowName: '_self');
  }
}
