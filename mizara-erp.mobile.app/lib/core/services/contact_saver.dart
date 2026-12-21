import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

/// Result of saving customers to the phone's contact list.
enum ContactSaveResult { saved, exists, denied, unsupported, failed }

/// Saves shop customers to the phone's contact list (Android / iPhone app only), so they can be picked when adding
/// members to the WhatsApp community. Numbers already in the phone are skipped (matched on the last 10 digits).
/// Contacts are saved as the customer's name with company "Mizara Fancy customer".
class ContactSaver {
  static const String company = 'Mizara Fancy customer';

  /// Only the installed app can write contacts; the browser version (/m/) cannot.
  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// Last 10 digits: the same number written as +91…, 0… or plain.
  static String key(String phone) {
    final d = phone.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  static Future<bool> _permission() async {
    if (await FlutterContacts.permissions.has(PermissionType.readWrite)) return true;
    final status = await FlutterContacts.permissions.request(PermissionType.readWrite);
    return status == PermissionStatus.granted || status == PermissionStatus.limited;
  }

  /// Every number already in the phone (last 10 digits).
  static Future<Set<String>> _existing() async {
    final all = await FlutterContacts.getAll(properties: {ContactProperty.phone});
    return {
      for (final c in all)
        for (final p in c.phones) key(p.normalizedNumber ?? p.number),
    };
  }

  static Contact _contact(String name, String waNumber) => Contact(
    name: Name(first: name.trim().isEmpty ? 'Customer ${key(waNumber)}' : name.trim()),
    phones: [Phone(number: '+$waNumber')],
    organizations: const [Organization(name: company)],
  );

  /// Saves one customer. [waNumber] = digits with country code (e.g. 919562098483).
  static Future<ContactSaveResult> save(String name, String waNumber) async {
    if (!supported) return ContactSaveResult.unsupported;
    try {
      if (!await _permission()) return ContactSaveResult.denied;
      final found = await FlutterContacts.getAll(
        properties: {ContactProperty.phone},
        filter: ContactFilter.phone(key(waNumber)),
        limit: 5,
      );
      if (found.any((c) => c.phones.any((p) => key(p.normalizedNumber ?? p.number) == key(waNumber)))) {
        return ContactSaveResult.exists;
      }
      await FlutterContacts.create(_contact(name, waNumber));
      return ContactSaveResult.saved;
    } catch (e) {
      debugPrint('ContactSaver.save: $e');
      return ContactSaveResult.failed;
    }
  }

  /// Saves many customers ((name, waNumber) pairs) in one batch, skipping numbers already in the phone.
  /// Returns (saved, alreadyThere), or null when not allowed / not supported.
  static Future<(int, int)?> saveAll(List<(String, String)> people) async {
    if (!supported || !await _permission()) return null;
    final have = await _existing();
    final toAdd = <Contact>[];
    var skipped = 0;
    for (final (name, wa) in people) {
      if (have.add(key(wa))) {
        toAdd.add(_contact(name, wa));
      } else {
        skipped++;
      }
    }
    for (var i = 0; i < toAdd.length; i += 200) {
      await FlutterContacts.createAll(toAdd.sublist(i, i + 200 > toAdd.length ? toAdd.length : i + 200));
    }
    return (toAdd.length, skipped);
  }
}
