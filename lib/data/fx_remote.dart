import 'dart:convert';
import 'dart:io';

import '../domain/models.dart';

/// Thin HTTP client for the backend's public `/fx/rates` endpoint.
class FxRemoteClient {
  FxRemoteClient({
    required Uri baseUri,
    HttpClient? httpClient,
    Duration connectTimeout = const Duration(seconds: 10),
    this.requestDeadline = const Duration(seconds: 20),
  })  : _baseUri = baseUri,
        _http = httpClient ?? (HttpClient()..connectionTimeout = connectTimeout);

  final Uri _baseUri;
  final HttpClient _http;
  final Duration requestDeadline;

  Future<List<FxRate>> fetchRates({
    List<String>? currencies,
    DateTime? asOf,
  }) async {
    final query = <String, String>{};
    if (currencies != null && currencies.isNotEmpty) {
      query['currencies'] = currencies.map((c) => c.toUpperCase()).join(',');
    }
    if (asOf != null) {
      query['asOf'] =
          '${asOf.year.toString().padLeft(4, '0')}-${asOf.month.toString().padLeft(2, '0')}-${asOf.day.toString().padLeft(2, '0')}';
    }
    final uri = _baseUri
        .resolve('/fx/rates')
        .replace(queryParameters: query.isEmpty ? null : query);
    final req = await _http.getUrl(uri);
    final res = await req.close().timeout(requestDeadline);
    final body =
        await res.transform(utf8.decoder).join().timeout(requestDeadline);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('fx rates HTTP ${res.statusCode}: $body', uri: uri);
    }
    final json = jsonDecode(body) as Map<String, dynamic>;
    return (json['rates'] as List<dynamic>? ?? const []).map((r) {
      final m = Map<String, dynamic>.from(r as Map);
      return FxRate(
        currency: (m['currency'] as String).toUpperCase(),
        ugxPerUnit: (m['ugxPerUnit'] as num).toInt(),
        ugxPerUnitMicros: m['ugxPerUnitMicros'] == null
            ? null
            : (m['ugxPerUnitMicros'] as num).toInt(),
        asOf: DateTime.parse(m['asOf'] as String),
        source: 'server:${m['source'] ?? 'unknown'}',
      );
    }).toList();
  }

  void close() => _http.close(force: true);
}
