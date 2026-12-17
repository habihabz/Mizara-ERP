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
}
