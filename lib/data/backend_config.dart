import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Result of probing `GET <baseUri>/healthz` against a deployed LonyoGang
/// Heritage backend API server.
class BackendHealthResult {
  final bool healthy;
  final int? statusCode;
  final int latencyMs;
  final String? version;
  final String message;

  const BackendHealthResult({
    required this.healthy,
    required this.latencyMs,
    required this.message,
    this.statusCode,
    this.version,
  });
}

/// Manages the active LonyoGang Heritage backend API base URL.
///
/// Resolution priority:
/// 1. Runtime user-configured URL persisted in [SharedPreferences]
///    (allows connecting an already-installed APK as soon as the online
///    services are deployed, without rebuilding).
/// 2. Build-time `--dart-define=LONYOGANG_BACKEND_URL=https://...` default.
class BackendConfigStore {
  static const String _prefKey = 'lg_backend_url_v1';

  static const String buildDefaultUrl = String.fromEnvironment(
    'LONYOGANG_BACKEND_URL',
    defaultValue: '',
  );

  /// Validates and normalizes a raw URL string. Accepts `https://` for any
  /// remote host and `http://` only for loopback / Android emulator dev hosts
  /// (`localhost`, `127.0.0.1`, `10.0.2.2`, `10.0.3.2`).
  static Uri? normalizeAndValidate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final parsed = Uri.tryParse(withScheme);
    if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      return null;
    }
    final scheme = parsed.scheme.toLowerCase();
    final host = parsed.host.toLowerCase();
    final isLocalDev = host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '10.0.2.2' ||
        host == '10.0.3.2';
    if (scheme != 'https' && !(scheme == 'http' && isLocalDev)) {
      return null;
    }
    var cleanedPath = parsed.path;
    while (cleanedPath.endsWith('/')) {
      cleanedPath = cleanedPath.substring(0, cleanedPath.length - 1);
    }
    return parsed.replace(path: cleanedPath, query: null, fragment: null);
  }

  /// Loads the currently active backend base URI, or `null` in local-only mode.
  Future<Uri?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefKey);
    if (saved != null) {
      return normalizeAndValidate(saved);
    }
    return normalizeAndValidate(buildDefaultUrl);
  }

  /// Persists a runtime backend URI. Pass `null` to return to local-only mode
  /// (explicitly stored as `''` so a build-time default can also be disabled).
  Future<void> save(Uri? uri) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, uri?.toString() ?? '');
  }

  /// Clears any runtime override and reverts to the build-time default.
  Future<void> clearOverride() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKey);
  }

  /// Probes `GET <baseUri>/healthz` on the LonyoGang Heritage backend API.
  static Future<BackendHealthResult> probeHealth(
    Uri baseUri, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final sw = Stopwatch()..start();
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final endpoint = baseUri.replace(
        path: '${baseUri.path}/healthz'.replaceAll('//', '/'),
      );
      final req = await client.getUrl(endpoint).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(timeout);
      final body = await utf8.decoder.bind(res).join().timeout(timeout);
      sw.stop();
      Map<String, dynamic>? decoded;
      try {
        final raw = jsonDecode(body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } catch (_) {}

      final ok = res.statusCode >= 200 &&
          res.statusCode < 300 &&
          (decoded == null || decoded['status'] == 'ok');
      final version = decoded?['version']?.toString();
      if (ok) {
        final verTag = version != null && version.isNotEmpty ? ' · v$version' : '';
        return BackendHealthResult(
          healthy: true,
          statusCode: res.statusCode,
          latencyMs: sw.elapsedMilliseconds,
          version: version,
          message: 'Connected$verTag (${sw.elapsedMilliseconds} ms)',
        );
      }
      return BackendHealthResult(
        healthy: false,
        statusCode: res.statusCode,
        latencyMs: sw.elapsedMilliseconds,
        version: version,
        message: 'Server returned HTTP ${res.statusCode}',
      );
    } on TimeoutException {
      sw.stop();
      return BackendHealthResult(
        healthy: false,
        latencyMs: sw.elapsedMilliseconds,
        message: 'Connection timed out after ${timeout.inSeconds}s',
      );
    } on SocketException catch (e) {
      sw.stop();
      return BackendHealthResult(
        healthy: false,
        latencyMs: sw.elapsedMilliseconds,
        message: 'Unreachable: ${e.message}',
      );
    } catch (e) {
      sw.stop();
      return BackendHealthResult(
        healthy: false,
        latencyMs: sw.elapsedMilliseconds,
        message: 'Health check failed: $e',
      );
    } finally {
      client.close(force: true);
    }
  }
}
