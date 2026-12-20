import 'dart:convert';
import '../core_service.dart';

class ServerExportService {
  ServerExportService._();

  static List<ServerEntry> filterExportableServers(List<ServerEntry> entries) {
    final seen = <String>{};
    final out = <ServerEntry>[];
    for (final entry in entries) {
      final link = entry.link.trim();
      if (link.isEmpty || !link.contains('://')) continue;
      if (!seen.add(link)) continue;
      out.add(entry);
    }
    return out;
  }

  static String formatLinksAsText(List<ServerEntry> entries) {
    final exportable = filterExportableServers(entries);
    return exportable.map((e) => e.link.trim()).join('\n');
  }

  static String encodeLinksAsBase64Bundle(List<ServerEntry> entries) {
    final text = formatLinksAsText(entries);
    if (text.isEmpty) return '';
    return base64.encode(utf8.encode(text));
  }
}
