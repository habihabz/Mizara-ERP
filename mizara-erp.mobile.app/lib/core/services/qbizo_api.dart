import 'dart:convert';
import '../constants/api_constants.dart';
import 'api_service.dart';

/// The user's role cannot open Qbizo reports (server 403: needs the "qbizo-reports" menu).
class QbizoNoAccess implements Exception {
  const QbizoNoAccess();
}

/// The session ended (401): ApiService already sends the user back to sign in, so callers stay quiet.
class QbizoSignedOut implements Exception {
  const QbizoSignedOut();
}

/// The report failed: server message (e.g. "Cannot reach the Qbizo server in the shop …").
class QbizoFailed implements Exception {
  final String message;
  const QbizoFailed(this.message);
  @override
  String toString() => message;
}

typedef QbizoRow = Map<String, dynamic>;

/// Named read-only reports of the offline ERP (Qbizo, the shop till) through POST /api/Qbizo/getReport.
/// Report names and params: QbizoRepository.cs on the server (summary, daily, pattern, payments, topItems, groups,
/// itemSearch {q, limit}, itemDetail {id}, …).
class QbizoApi {
  /// Every result set of the report (most reports have one).
  static Future<List<List<QbizoRow>>> report(String name, Map<String, dynamic> params) async {
    final res = await ApiService.post(ApiConstants.qbizoReportEndpoint, body: {'name': name, 'params': params});
    if (res.statusCode == 403) throw const QbizoNoAccess();
    if (res.statusCode == 401) throw const QbizoSignedOut();
    Map<String, dynamic>? body;
    try {
      final j = jsonDecode(res.body);
      if (j is Map) body = Map<String, dynamic>.from(j);
    } catch (_) {}
    if (res.statusCode != 200 || body == null || body['ok'] != true) {
      final msg = body?['message']?.toString();
      throw QbizoFailed(msg != null && msg.isNotEmpty ? msg : 'Could not load from the shop till (${res.statusCode}).');
    }
    final sets = (body['sets'] as List?) ?? const [];
    return sets.map((s) => (s as List).map((r) => Map<String, dynamic>.from(r as Map)).toList()).toList();
  }

  /// First result set only.
  static Future<List<QbizoRow>> rows(String name, Map<String, dynamic> params) async {
    final sets = await report(name, params);
    return sets.isEmpty ? const [] : sets.first;
  }
}
