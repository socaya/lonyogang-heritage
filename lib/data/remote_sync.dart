import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'sync.dart';

/// Minimal credentials + keyset cursor state persisted in secure storage.
class RemoteSyncCredentials {
  final String accessToken;
  final String refreshToken;
  final String deviceId;
  final DateTime? cursor;
  final String? cursorEventId;
  const RemoteSyncCredentials({
    required this.accessToken,
    required this.refreshToken,
    required this.deviceId,
    this.cursor,
    this.cursorEventId,
  });

  RemoteSyncCredentials copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? cursor,
    String? cursorEventId,
  }) =>
      RemoteSyncCredentials(
        accessToken: accessToken ?? this.accessToken,
        refreshToken: refreshToken ?? this.refreshToken,
        deviceId: deviceId,
        cursor: cursor ?? this.cursor,
        cursorEventId: cursorEventId ?? this.cursorEventId,
      );

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'deviceId': deviceId,
        if (cursor != null) 'cursor': cursor!.toIso8601String(),
        if (cursorEventId != null) 'cursorEventId': cursorEventId,
      };

  factory RemoteSyncCredentials.fromJson(Map<String, dynamic> j) =>
      RemoteSyncCredentials(
        accessToken: j['accessToken'] as String,
        refreshToken: j['refreshToken'] as String,
        deviceId: j['deviceId'] as String,
        cursor:
            j['cursor'] == null ? null : DateTime.parse(j['cursor'] as String),
        cursorEventId: j['cursorEventId'] as String?,
      );
}

/// An event the client ships to the server. Payload is already AES-GCM
/// encrypted on the device; the server never sees the plaintext.
class RemoteSyncEvent {
  final String id;
  final String deviceId;
  final String payloadType;
  final Uint8List payload;
  final Uint8List? prevHash;
  final Map<String, dynamic>? integrity;
  final DateTime createdAt;
  const RemoteSyncEvent({
    required this.id,
    required this.deviceId,
    required this.payloadType,
    required this.payload,
    this.prevHash,
    this.integrity,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'deviceId': deviceId,
        'payloadType': payloadType,
        'payload': base64Encode(payload),
        'prevHash': prevHash == null ? null : base64Encode(prevHash!),
        if (integrity != null) 'integrity': integrity,
        'createdAt': createdAt.toIso8601String(),
      };
}

/// An event pulled back from the server.
class RemoteSyncEventRecord {
  final String id;
  final String deviceId;
  final String payloadType;
  final Uint8List payload;
  final Uint8List? prevHash;
  final Uint8List hash;
  final Map<String, dynamic>? integrity;
  final DateTime receivedAt;
  final DateTime createdAt;
  const RemoteSyncEventRecord({
    required this.id,
    required this.deviceId,
    required this.payloadType,
    required this.payload,
    required this.prevHash,
    required this.hash,
    required this.integrity,
    required this.receivedAt,
    required this.createdAt,
  });

  factory RemoteSyncEventRecord.fromJson(Map<String, dynamic> j) {
    return RemoteSyncEventRecord(
      id: j['id'] as String,
      deviceId: j['deviceId'] as String,
      payloadType: j['payloadType'] as String,
      payload: base64Decode(j['payload'] as String),
      prevHash: j['prevHash'] == null
          ? null
          : base64Decode(j['prevHash'] as String),
      hash: base64Decode(j['hash'] as String),
      integrity: j['integrity'] as Map<String, dynamic>?,
      receivedAt: DateTime.parse(j['receivedAt'] as String),
      createdAt: DateTime.parse(j['createdAt'] as String),
    );
  }
}

typedef OutboxLoader = Future<List<RemoteSyncEvent>> Function();
typedef OutboxAck = Future<void> Function(Iterable<String> ids);
typedef PullHandler = Future<dynamic> Function(RemoteSyncEventRecord record);

/// Real implementation of [SyncService] talking to the LonyoGang backend.
/// Handles chunked outbox pushing + acknowledgement, keyset-paginated event
/// pulls, serialized token refresh on HTTP 401, in-flight mutex, backoff,
/// and all authenticated account/sync/audit/billing/recovery APIs.
class RemoteSyncService implements SyncService {
  RemoteSyncService({
    required Uri baseUri,
    required this.credentialsLoader,
    required this.credentialsSaver,
    required this.outboxLoader,
    required this.pullHandler,
    this.outboxAck,
    HttpClient? httpClient,
    Duration connectTimeout = const Duration(seconds: 10),
    Duration idleTimeout = const Duration(seconds: 20),
    this.requestDeadline = const Duration(seconds: 30),
  })  : _baseUri = _validateBaseUri(baseUri),
        _http = httpClient ??
            (HttpClient()
              ..connectionTimeout = connectTimeout
              ..idleTimeout = idleTimeout);

  static Uri _validateBaseUri(Uri uri) {
    final isLoopback = uri.host == 'localhost' ||
        uri.host == '127.0.0.1' ||
        uri.host == '10.0.2.2' ||
        uri.host == '::1';
    if (kReleaseMode && uri.scheme != 'https' && !isLoopback) {
      throw ArgumentError(
          'Release builds require an https:// LONYOGANG_BACKEND_URL');
    }
    return uri;
  }

  static const int _maxPushBatch = 500;

  final Duration requestDeadline;
  final Uri _baseUri;
  Uri get baseUri => _baseUri;
  final HttpClient _http;
  final Future<RemoteSyncCredentials?> Function() credentialsLoader;
  final Future<void> Function(RemoteSyncCredentials) credentialsSaver;
  final OutboxLoader outboxLoader;
  final OutboxAck? outboxAck;
  final PullHandler pullHandler;

  final ValueNotifier<SyncStatus> _status =
      ValueNotifier<SyncStatus>(SyncStatus.disconnected);
  String? _lastError;

  Future<void>? _inFlightSync;
  Future<RemoteSyncCredentials>? _inFlightRefresh;
  int _consecutiveFailures = 0;
  DateTime? _nextRetryAfter;

  @override
  ValueListenable<SyncStatus> get status => _status;

  @override
  String? get lastError => _lastError;

  void close() => _http.close(force: true);

  @override
  Future<void> sync({bool force = false}) {
    if (_inFlightSync != null) return _inFlightSync!;
    if (!force &&
        _nextRetryAfter != null &&
        DateTime.now().isBefore(_nextRetryAfter!)) {
      return Future<void>.value();
    }
    final future = _runSync();
    _inFlightSync = future;
    return future.whenComplete(() {
      if (identical(_inFlightSync, future)) _inFlightSync = null;
    });
  }

  Future<void> _runSync() async {
    final creds = await credentialsLoader();
    if (creds == null) {
      _status.value = SyncStatus.disconnected;
      return;
    }
    _status.value = SyncStatus.syncing;
    try {
      final outbox = await outboxLoader();
      if (outbox.isNotEmpty) {
        // Chunk to <= 500 events per request (matching backend `.max(500)`)
        // and acknowledge each chunk immediately after the server accepts it.
        for (var i = 0; i < outbox.length; i += _maxPushBatch) {
          final end =
              (i + _maxPushBatch < outbox.length) ? i + _maxPushBatch : outbox.length;
          final chunk = outbox.sublist(i, end);
          final currentCreds = await credentialsLoader() ?? creds;
          await _postEvents(currentCreds, chunk);
          if (outboxAck != null) {
            await outboxAck!(chunk.map((e) => e.id));
          }
        }
      }
      final currentCreds = await credentialsLoader() ?? creds;
      final cursorResult = await _pullEvents(currentCreds);
      if (cursorResult != null) {
        final refreshedCreds = await credentialsLoader() ?? currentCreds;
        await credentialsSaver(refreshedCreds.copyWith(
          cursor: cursorResult.receivedAt,
          cursorEventId: cursorResult.eventId,
        ));
      }
      _consecutiveFailures = 0;
      _nextRetryAfter = null;
      _lastError = null;
      _status.value = SyncStatus.ready;
    } on SocketException catch (e) {
      _recordBackoff();
      _lastError = 'Network unavailable: ${e.message}';
      _status.value = SyncStatus.offline;
    } catch (e) {
      _recordBackoff();
      _lastError = '$e';
      _status.value = SyncStatus.error;
      rethrow;
    }
  }

  void _recordBackoff() {
    _consecutiveFailures = (_consecutiveFailures + 1).clamp(1, 6);
    final delaySeconds = 5 * (1 << (_consecutiveFailures - 1));
    _nextRetryAfter = DateTime.now().add(Duration(seconds: delaySeconds));
  }

  @override
  Future<void> wipeLocalCredentials() async {
    _consecutiveFailures = 0;
    _nextRetryAfter = null;
    _status.value = SyncStatus.disconnected;
    _lastError = null;
  }

  Future<({DateTime receivedAt, String eventId})?> _pullEvents(
      RemoteSyncCredentials creds) async {
    DateTime? cursor = creds.cursor;
    String? cursorId = creds.cursorEventId;
    var advanced = false;
    while (true) {
      final uri = _baseUri.resolve('/sync/events').replace(queryParameters: {
        if (cursor != null) 'since': cursor.toUtc().toIso8601String(),
        if (cursorId != null && cursor != null) 'sinceId': cursorId,
        'limit': '500',
      });
      final active = await credentialsLoader() ?? creds;
      final raw = await _request('GET', uri, active);
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final events = (decoded['events'] as List<dynamic>? ?? const [])
          .map((e) => RemoteSyncEventRecord.fromJson(e as Map<String, dynamic>))
          .toList();
      if (events.isEmpty) break;
      for (final event in events) {
        try {
          final outcome = await pullHandler(event);
          if (outcome == false) {
            // Vault is locked or content key unavailable — stop here so the
            // cursor never advances past undecrypted events.
            return (!advanced || cursor == null || cursorId == null)
                ? null
                : (receivedAt: cursor, eventId: cursorId);
          }
        } catch (err) {
          // Never wedge the sync cursor on a single malformed peer event.
          debugPrint('[remote_sync] skipped event ${event.id}: $err');
        }
        cursor = event.receivedAt;
        cursorId = event.id;
        advanced = true;
      }
      if (events.length < 500) break;
    }
    if (!advanced || cursor == null || cursorId == null) return null;
    return (receivedAt: cursor, eventId: cursorId);
  }

  Future<void> _postEvents(
      RemoteSyncCredentials creds, List<RemoteSyncEvent> events) async {
    final uri = _baseUri.resolve('/sync/events');
    final body = jsonEncode({'events': events.map((e) => e.toJson()).toList()});
    await _request('POST', uri, creds, body: body);
  }

  /// Refreshes the stored session credentials. Serialized so concurrent 401
  /// responses across sync, attachments, and UI screens share one rotation
  /// rather than racing and invalidating the refresh token.
  Future<RemoteSyncCredentials> refreshAccessToken(
      RemoteSyncCredentials creds) {
    if (_inFlightRefresh != null) return _inFlightRefresh!;
    final future = _doRefreshTokens(creds);
    _inFlightRefresh = future;
    return future.whenComplete(() {
      if (identical(_inFlightRefresh, future)) _inFlightRefresh = null;
    });
  }

  Future<String> _request(
    String method,
    Uri uri,
    RemoteSyncCredentials creds, {
    String? body,
    bool allowRefresh = true,
  }) async {
    final request = await _http.openUrl(method, uri);
    request.headers.set('authorization', 'Bearer ${creds.accessToken}');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(body);
    }
    final response = await request.close().timeout(requestDeadline);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(requestDeadline);
    if (response.statusCode == 401 && allowRefresh) {
      final refreshed = await refreshAccessToken(creds);
      return _request(method, uri, refreshed, body: body, allowRefresh: false);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Sync HTTP ${response.statusCode}: $text', uri: uri);
    }
    return text;
  }

  Future<RemoteSyncCredentials> _doRefreshTokens(
      RemoteSyncCredentials creds) async {
    final uri = _baseUri.resolve('/identity/sessions/refresh');
    final request = await _http.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'refreshToken': creds.refreshToken}));
    final response = await request.close().timeout(requestDeadline);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(requestDeadline);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Refresh failed: $text', uri: uri);
    }
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final refreshed = creds.copyWith(
      accessToken: decoded['accessToken'] as String,
      refreshToken: decoded['refreshToken'] as String,
    );
    await credentialsSaver(refreshed);
    return refreshed;
  }

  // ---------- Key Envelope (Cross-device E2E sync bootstrap) ----------

  Future<void> putEnvelope({
    required Uint8List wrappedContentKey,
    int version = 1,
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/sync/envelope');
    await _request(
      'PUT',
      uri,
      creds,
      body: jsonEncode({
        'wrappedContentKey': base64Encode(wrappedContentKey),
        'version': version,
      }),
    );
  }

  Future<({Uint8List wrappedContentKey, int version, DateTime rotatedAt})?>
      getEnvelope() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/sync/envelope');
    try {
      final text = await _request('GET', uri, creds);
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      final b64 = decoded['wrappedContentKey'] as String? ?? '';
      if (b64.isEmpty) return null;
      final bytes = base64Decode(b64);
      if (bytes.isEmpty) return null;
      return (
        wrappedContentKey: bytes,
        version: (decoded['version'] as num?)?.toInt() ?? 1,
        rotatedAt: DateTime.parse(decoded['rotatedAt'] as String),
      );
    } on HttpException catch (e) {
      if (e.message.contains('HTTP 404')) return null;
      rethrow;
    }
  }

  // ---------- Identity & Account ----------

  Future<RemoteSyncAccount> signUp({
    required String email,
    required String password,
    String? phone,
    String? displayName,
  }) async {
    final uri = _baseUri.resolve('/identity/accounts');
    final request = await _http.postUrl(uri);
    request.headers.contentType = ContentType.json;
    final trimmedPhone = phone?.trim();
    final trimmedName = displayName?.trim();
    request.write(jsonEncode({
      'email': email,
      'password': password,
      if (trimmedPhone != null && trimmedPhone.isNotEmpty)
        'phone': trimmedPhone,
      if (trimmedName != null && trimmedName.isNotEmpty)
        'displayName': trimmedName,
    }));
    final response = await request.close().timeout(requestDeadline);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(requestDeadline);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Sign-up failed: $text', uri: uri);
    }
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final dispatched = decoded['dispatched'] as Map<String, dynamic>?;
    return RemoteSyncAccount(
      accountId: decoded['accountId'] as String,
      emailCode: decoded['emailCode'] as String?,
      phoneCode: decoded['phoneCode'] as String?,
      emailDispatched: dispatched?['email'] == true,
      phoneDispatched: dispatched?['phone'] == true,
    );
  }

  Future<void> verify({
    required String accountId,
    required String channel,
    required String code,
  }) async {
    final uri = _baseUri.resolve('/identity/accounts/verify');
    final request = await _http.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(
        jsonEncode({'accountId': accountId, 'channel': channel, 'code': code}));
    final response = await request.close().timeout(requestDeadline);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(requestDeadline);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Verify failed: $text', uri: uri);
    }
  }

  Future<void> resendOtp({
    required String accountId,
    required String channel,
  }) async {
    final uri = _baseUri.resolve('/identity/accounts/verify/resend');
    final request = await _http.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'accountId': accountId, 'channel': channel}));
    final response = await request.close().timeout(requestDeadline);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(requestDeadline);
    if (response.statusCode != 202 && response.statusCode != 200) {
      throw HttpException('Resend failed: $text', uri: uri);
    }
  }

  Future<void> beginPasswordReset({required String email}) async {
    final uri = _baseUri.resolve('/identity/password/reset/begin');
    final request = await _http.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({'email': email}));
    final response = await request.close().timeout(requestDeadline);
    await response.drain<void>().timeout(requestDeadline);
    if (response.statusCode >= 500) {
      throw HttpException('Reset begin failed: ${response.statusCode}',
          uri: uri);
    }
  }

  Future<void> completePasswordReset({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    final uri = _baseUri.resolve('/identity/password/reset/complete');
    final request = await _http.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({
      'email': email,
      'token': token,
      'newPassword': newPassword,
    }));
    final response = await request.close().timeout(requestDeadline);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(requestDeadline);
    if (response.statusCode != 204 && response.statusCode != 200) {
      throw HttpException('Reset complete failed: $text', uri: uri);
    }
  }

  Future<RemoteSyncCredentials> signIn({
    required String email,
    required String password,
    required String deviceId,
    String? totpCode,
  }) async {
    final uri = _baseUri.resolve('/identity/sessions');
    final request = await _http.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode({
      'email': email,
      'password': password,
      'deviceId': deviceId,
      if (totpCode != null) 'totpCode': totpCode,
    }));
    final response = await request.close().timeout(requestDeadline);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(requestDeadline);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Sign-in failed: $text', uri: uri);
    }
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final creds = RemoteSyncCredentials(
      accessToken: decoded['accessToken'] as String,
      refreshToken: decoded['refreshToken'] as String,
      deviceId: deviceId,
    );
    await credentialsSaver(creds);
    _status.value = SyncStatus.ready;
    return creds;
  }

  Future<List<RemoteSyncSession>> listSessions() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/identity/sessions');
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['sessions'] as List<dynamic>? ?? const [])
        .map((e) => RemoteSyncSession.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<int> revokeOtherSessions() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/identity/sessions/revoke-others');
    final text = await _request('POST', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['revoked'] as num?)?.toInt() ?? 0;
  }

  Future<void> revokeSession(String sessionId) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/identity/sessions/$sessionId');
    await _request('DELETE', uri, creds);
  }

  // ---------- TOTP ----------

  Future<({String secret, String otpauthUrl})> enrollTotp(
      {String? password}) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/identity/totp');
    final text = await _request(
      'POST',
      uri,
      creds,
      body: password == null ? null : jsonEncode({'password': password}),
    );
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (
      secret: decoded['secret'] as String,
      otpauthUrl: decoded['otpauthUrl'] as String,
    );
  }

  Future<void> confirmTotp(String code) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/identity/totp/confirm');
    await _request('POST', uri, creds, body: jsonEncode({'code': code}));
  }

  Future<void> disableTotp(String code) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/identity/totp');
    await _request('DELETE', uri, creds, body: jsonEncode({'code': code}));
  }

  // ---------- DPPA 2019 Data-Subject Rights ----------

  Future<Map<String, dynamic>> fetchMe() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/me');
    final text = await _request('GET', uri, creds);
    return jsonDecode(text) as Map<String, dynamic>;
  }

  Future<void> patchMe({
    String? displayName,
    String? phone,
    bool? marketingConsent,
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/me');
    final payload = <String, dynamic>{};
    if (displayName != null) payload['displayName'] = displayName;
    if (phone != null) payload['phone'] = phone;
    if (marketingConsent != null) {
      payload['marketingConsent'] = marketingConsent;
    }
    await _request('PATCH', uri, creds, body: jsonEncode(payload));
  }

  Future<String> exportMe() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/me/export');
    return _request('GET', uri, creds);
  }

  Future<void> eraseMe({required String password}) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/me');
    await _request('DELETE', uri, creds,
        body: jsonEncode({'password': password}));
  }

  // ---------- Shamir Recovery ----------

  Future<({Uint8List wrapKey, String deviceShare, String printableShare})>
      enrollRecovery({
    required String password,
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/recovery/enroll');
    final text = await _request('POST', uri, creds,
        body: jsonEncode({'password': password}));
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (
      wrapKey: decoded['wrapKey'] is String
          ? base64Decode(decoded['wrapKey'] as String)
          : Uint8List(0),
      deviceShare: decoded['deviceShare'] as String,
      printableShare: decoded['printableShare'] as String,
    );
  }

  Future<void> putRecoveryEnvelope(Uint8List recoveryWrappedKey) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/recovery/envelope');
    await _request(
      'PUT',
      uri,
      creds,
      body: jsonEncode({
        'recoveryWrappedKey': base64Encode(recoveryWrappedKey),
      }),
    );
  }

  Future<
      ({
        Uint8List wrapKey,
        String serverShare,
        Uint8List? recoveryWrappedKey,
      })> redeemRecoveryEnvelope({
    required String printableShare,
    required String password,
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/recovery/redeem');
    final text = await _request(
      'POST',
      uri,
      creds,
      body: jsonEncode({
        'printableShare': printableShare,
        'password': password,
      }),
    );
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final rawWrap = decoded['wrapKey'] as String?;
    final rawShare = decoded['serverShare'] as String? ?? '';
    final rawWrapped = decoded['recoveryWrappedKey'] as String?;
    return (
      wrapKey: rawWrap != null ? base64Decode(rawWrap) : Uint8List(0),
      serverShare: rawShare,
      recoveryWrappedKey:
          rawWrapped != null && rawWrapped.isNotEmpty
              ? base64Decode(rawWrapped)
              : null,
    );
  }

  Future<Uint8List> redeemRecovery({
    required String printableShare,
    required String password,
  }) async {
    final res = await redeemRecoveryEnvelope(
      printableShare: printableShare,
      password: password,
    );
    return res.wrapKey;
  }

  // ---------- Resources REST Layer ----------

  Future<RemoteResourcePage> listResourcesPage(
    String kind, {
    DateTime? since,
    String? sinceId,
    int limit = 500,
    bool includeDeleted = false,
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final query = <String, String>{
      'limit': '${limit.clamp(1, 2000)}',
      if (includeDeleted) 'includeDeleted': 'true',
      if (since != null) 'since': since.toUtc().toIso8601String(),
      if (sinceId != null && since != null) 'sinceId': sinceId,
    };
    final uri =
        _baseUri.resolve('/resources/$kind').replace(queryParameters: query);
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return RemoteResourcePage(
      resources: (decoded['resources'] as List<dynamic>? ?? const [])
          .map((e) => RemoteResource.fromJson(e as Map<String, dynamic>))
          .toList(),
      hasMore: decoded['hasMore'] == true,
      nextSince: decoded['nextSince'] == null
          ? null
          : DateTime.parse(decoded['nextSince'] as String),
      nextSinceId: decoded['nextSinceId'] as String?,
    );
  }

  Future<List<RemoteResource>> listResources(
    String kind, {
    DateTime? since,
    int pageSize = 500,
    bool includeDeleted = false,
  }) async {
    final collected = <RemoteResource>[];
    DateTime? cursor = since;
    String? cursorId;
    for (var i = 0; i < 1000; i += 1) {
      final page = await listResourcesPage(
        kind,
        since: cursor,
        sinceId: cursorId,
        limit: pageSize,
        includeDeleted: includeDeleted,
      );
      collected.addAll(page.resources);
      if (!page.hasMore || page.nextSince == null) break;
      if (cursor != null &&
          page.nextSince!.isAtSameMomentAs(cursor) &&
          page.nextSinceId == cursorId) {
        break;
      }
      cursor = page.nextSince;
      cursorId = page.nextSinceId;
    }
    return collected;
  }

  Future<RemoteResource> putResource({
    required String kind,
    required String id,
    required Uint8List ciphertext,
    required String deviceId,
    Uint8List? prevHash,
    Map<String, dynamic>? integrity,
    int? expectedVersion,
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final encodedId = Uri.encodeComponent(id);
    final uri = _baseUri.resolve('/resources/$kind/$encodedId');
    final body = jsonEncode({
      'ciphertext': base64Encode(ciphertext),
      if (integrity != null) 'integrity': integrity,
      if (prevHash != null) 'prevHash': base64Encode(prevHash),
      'deviceId': deviceId,
      if (expectedVersion != null) 'expectedVersion': expectedVersion,
    });
    final text = await _request('PUT', uri, creds, body: body);
    return RemoteResource.fromJson(jsonDecode(text) as Map<String, dynamic>);
  }

  Future<int> clearResourceKind({
    required String kind,
    required String deviceId,
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/resources/$kind');
    final text = await _request('DELETE', uri, creds,
        body: jsonEncode({'deviceId': deviceId}));
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['cleared'] as num?)?.toInt() ?? 0;
  }

  Future<void> deleteResource({
    required String kind,
    required String id,
    required String deviceId,
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final encodedId = Uri.encodeComponent(id);
    final uri = _baseUri.resolve('/resources/$kind/$encodedId');
    await _request('DELETE', uri, creds,
        body: jsonEncode({'deviceId': deviceId}));
  }

  Future<Map<String, int>> countResources() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/resources');
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    final counts = decoded['counts'] as Map<String, dynamic>? ?? const {};
    return counts.map((k, v) => MapEntry(k, (v as num).toInt()));
  }

  // ---------- Bank Aggregation ----------

  Future<List<String>> listBankProviders() async {
    final uri = _baseUri.resolve('/bank/providers');
    final request = await _http.getUrl(uri);
    final response = await request.close().timeout(requestDeadline);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(requestDeadline);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('Providers HTTP ${response.statusCode}: $text',
          uri: uri);
    }
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['providers'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
  }

  Future<List<Map<String, dynamic>>> listBankConnections() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/bank/connections');
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['connections'] as List<dynamic>? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<String> linkBankConnection({
    required String provider,
    required String providerAccountId,
    String? providerToken,
    String? displayLabel,
    List<String> scopes = const ['accounts:read', 'transactions:read'],
  }) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/bank/connections');
    final text = await _request(
      'POST',
      uri,
      creds,
      body: jsonEncode({
        'provider': provider,
        'providerAccountId': providerAccountId,
        if (providerToken != null && providerToken.isNotEmpty)
          'providerToken': providerToken,
        if (displayLabel != null && displayLabel.isNotEmpty)
          'displayLabel': displayLabel,
        'scopes': scopes,
      }),
    );
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return decoded['connectionId'] as String;
  }

  Future<int> syncBankConnection(String connectionId) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/bank/connections/$connectionId/sync');
    final text = await _request('POST', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['imported'] as num?)?.toInt() ?? 0;
  }

  Future<void> revokeBankConnection(String connectionId) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/bank/connections/$connectionId');
    await _request('DELETE', uri, creds);
  }

  Future<List<Map<String, dynamic>>> listPendingBankImports() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/bank/pending-imports');
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['imports'] as List<dynamic>? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Future<void> markBankImportDone(String importId, String eventId) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri
        .resolve('/bank/pending-imports/${Uri.encodeComponent(importId)}/imported');
    await _request('POST', uri, creds, body: jsonEncode({'eventId': eventId}));
  }

  Future<void> dismissBankImport(String importId) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri
        .resolve('/bank/pending-imports/${Uri.encodeComponent(importId)}/dismiss');
    await _request('POST', uri, creds);
  }

  // ---------- Audit & Transparency ----------

  Future<List<RemoteAuditEntry>> listAuditEntries({int limit = 50}) async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri
        .resolve('/audit/entries')
        .replace(queryParameters: {'limit': '${limit.clamp(1, 500)}'});
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['entries'] as List<dynamic>? ?? const [])
        .map((e) => RemoteAuditEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<RemoteAuditAnchor>> listAuditAnchors() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/audit/anchors');
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return (decoded['anchors'] as List<dynamic>? ?? const [])
        .map((e) => RemoteAuditAnchor.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<RemoteAuditAnchor?> runAuditAnchor() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/audit/anchors/run');
    final text = await _request('POST', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    if (decoded['anchored'] == false) return null;
    return RemoteAuditAnchor.fromJson({
      ...decoded,
      'id': decoded['id'] ?? '',
      'createdAt':
          decoded['createdAt'] ?? DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<RemoteAuditChain> verifyAuditChain() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/audit/chain');
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return RemoteAuditChain.fromJson(decoded);
  }

  // ---------- Billing ----------

  Future<RemoteSubscription> getSubscription() async {
    final creds = await credentialsLoader();
    if (creds == null) throw StateError('Not signed in');
    final uri = _baseUri.resolve('/billing/subscription');
    final text = await _request('GET', uri, creds);
    final decoded = jsonDecode(text) as Map<String, dynamic>;
    return RemoteSubscription.fromJson(decoded);
  }
}

/// One row from `GET /identity/sessions`.
class RemoteSyncSession {
  final String id;
  final String deviceId;
  final String? userAgent;
  final DateTime createdAt;
  final DateTime? refreshedAt;
  final DateTime? revokedAt;
  final DateTime expiresAt;
  const RemoteSyncSession({
    required this.id,
    required this.deviceId,
    required this.userAgent,
    required this.createdAt,
    required this.refreshedAt,
    required this.revokedAt,
    required this.expiresAt,
  });
  bool get isActive =>
      revokedAt == null && expiresAt.isAfter(DateTime.now().toUtc());
  factory RemoteSyncSession.fromJson(Map<String, dynamic> j) =>
      RemoteSyncSession(
        id: j['id'] as String,
        deviceId: j['device_id'] as String? ?? j['deviceId'] as String? ?? '',
        userAgent: j['user_agent'] as String? ?? j['userAgent'] as String?,
        createdAt: DateTime.parse(
            (j['created_at'] ?? j['createdAt']) as String),
        refreshedAt: (j['refreshed_at'] ?? j['refreshedAt']) == null
            ? null
            : DateTime.parse((j['refreshed_at'] ?? j['refreshedAt']) as String),
        revokedAt: (j['revoked_at'] ?? j['revokedAt']) == null
            ? null
            : DateTime.parse((j['revoked_at'] ?? j['revokedAt']) as String),
        expiresAt: DateTime.parse(
            (j['expires_at'] ?? j['expiresAt']) as String),
      );
}

class RemoteResourcePage {
  final List<RemoteResource> resources;
  final bool hasMore;
  final DateTime? nextSince;
  final String? nextSinceId;
  const RemoteResourcePage({
    required this.resources,
    required this.hasMore,
    required this.nextSince,
    this.nextSinceId,
  });
}

class RemoteResource {
  final String kind;
  final String id;
  final Uint8List ciphertext;
  final Map<String, dynamic>? integrity;
  final Uint8List? prevHash;
  final String deviceId;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  const RemoteResource({
    required this.kind,
    required this.id,
    required this.ciphertext,
    required this.integrity,
    required this.prevHash,
    required this.deviceId,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
  });
  bool get isDeleted => deletedAt != null;
  factory RemoteResource.fromJson(Map<String, dynamic> j) => RemoteResource(
        kind: j['kind'] as String,
        id: j['id'] as String,
        ciphertext: base64Decode(j['ciphertext'] as String),
        integrity: j['integrity'] as Map<String, dynamic>?,
        prevHash: j['prevHash'] == null
            ? null
            : base64Decode(j['prevHash'] as String),
        deviceId: j['deviceId'] as String,
        version: (j['version'] as num).toInt(),
        createdAt: DateTime.parse(j['createdAt'] as String),
        updatedAt: DateTime.parse(j['updatedAt'] as String),
        deletedAt: j['deletedAt'] == null
            ? null
            : DateTime.parse(j['deletedAt'] as String),
      );
}

class RemoteAuditEntry {
  final String id;
  final String action;
  final String? resource;
  final DateTime createdAt;
  final Map<String, dynamic>? context;
  final String hashBase64;
  final String? prevHashBase64;
  const RemoteAuditEntry({
    required this.id,
    required this.action,
    required this.resource,
    required this.createdAt,
    required this.context,
    required this.hashBase64,
    required this.prevHashBase64,
  });
  factory RemoteAuditEntry.fromJson(Map<String, dynamic> j) =>
      RemoteAuditEntry(
        id: j['id'] as String,
        action: j['action'] as String,
        resource: j['resource'] as String?,
        createdAt: DateTime.parse(j['createdAt'] as String),
        context: j['context'] as Map<String, dynamic>?,
        hashBase64: j['hash'] as String,
        prevHashBase64: j['prevHash'] as String?,
      );
}

class RemoteAuditAnchor {
  final String id;
  final String tipHashBase64;
  final int entryCount;
  final bool verified;
  final String? brokenAt;
  final String? proofBase64;
  final String? source;
  final DateTime createdAt;
  const RemoteAuditAnchor({
    required this.id,
    required this.tipHashBase64,
    required this.entryCount,
    required this.verified,
    required this.brokenAt,
    required this.proofBase64,
    required this.source,
    required this.createdAt,
  });
  factory RemoteAuditAnchor.fromJson(Map<String, dynamic> j) =>
      RemoteAuditAnchor(
        id: (j['id'] ?? '').toString(),
        tipHashBase64: (j['tipHash'] ?? '').toString(),
        entryCount: (j['entryCount'] as num?)?.toInt() ?? 0,
        verified: j['verified'] == true,
        brokenAt: j['brokenAt'] as String?,
        proofBase64: j['proof'] as String?,
        source: j['source'] as String?,
        createdAt: DateTime.parse(
            (j['createdAt'] ?? DateTime.now().toUtc().toIso8601String())
                as String),
      );
}

class RemoteAuditChain {
  final bool verified;
  final int count;
  final String? tipHashBase64;
  final String? brokenAt;
  const RemoteAuditChain({
    required this.verified,
    required this.count,
    required this.tipHashBase64,
    required this.brokenAt,
  });
  factory RemoteAuditChain.fromJson(Map<String, dynamic> j) =>
      RemoteAuditChain(
        verified: j['verified'] == true,
        count: (j['count'] as num?)?.toInt() ?? 0,
        tipHashBase64: j['tipHash'] as String?,
        brokenAt: j['brokenAt'] as String?,
      );
}

class RemoteSubscription {
  final String tier;
  final String status;
  final DateTime? currentPeriodEnd;
  final String? provider;
  const RemoteSubscription({
    required this.tier,
    required this.status,
    required this.currentPeriodEnd,
    required this.provider,
  });
  factory RemoteSubscription.fromJson(Map<String, dynamic> j) =>
      RemoteSubscription(
        tier: (j['tier'] ?? 'free').toString(),
        status: (j['status'] ?? 'active').toString(),
        currentPeriodEnd: (j['currentPeriodEnd'] ?? j['current_period_end']) ==
                null
            ? null
            : DateTime.parse((j['currentPeriodEnd'] ??
                j['current_period_end']) as String),
        provider: (j['provider']) as String?,
      );
}

class RemoteSyncAccount {
  final String accountId;
  final String? emailCode;
  final String? phoneCode;
  final bool emailDispatched;
  final bool phoneDispatched;
  const RemoteSyncAccount({
    required this.accountId,
    this.emailCode,
    this.phoneCode,
    this.emailDispatched = true,
    this.phoneDispatched = false,
  });
}
