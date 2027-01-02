import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'credentials_store.dart';
import 'remote_sync.dart';

typedef TokenRefresher = Future<RemoteSyncCredentials> Function(
    RemoteSyncCredentials expired);

/// Drives the three-phase upload against the backend's `/sync/attachments`
/// endpoint: presign → PUT ciphertext to the signed URL → commit. Supports
/// transparent HTTP 401 refresh via [tokenRefresher].
class AttachmentSyncer {
  AttachmentSyncer({
    required Uri baseUri,
    required this.credentials,
    this.tokenRefresher,
    HttpClient? httpClient,
    Duration connectTimeout = const Duration(seconds: 10),
    this.controlDeadline = const Duration(seconds: 30),
    this.transferDeadline = const Duration(minutes: 5),
  })  : _baseUri = baseUri,
        _http = httpClient ??
            (HttpClient()..connectionTimeout = connectTimeout);

  final Uri _baseUri;
  final CredentialsStore credentials;
  final TokenRefresher? tokenRefresher;
  final HttpClient _http;
  final Duration controlDeadline;
  final Duration transferDeadline;

  Future<({int statusCode, String body})> _controlRequest(
    String method,
    Uri uri, {
    String? body,
    bool allowRefresh = true,
  }) async {
    final creds = await _requireCreds();
    final req = await _http.openUrl(method, uri);
    req.headers.set('authorization', 'Bearer ${creds.accessToken}');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(body);
    }
    final res = await req.close().timeout(controlDeadline);
    final text = await res.transform(utf8.decoder).join().timeout(controlDeadline);
    if (res.statusCode == 401 && allowRefresh && tokenRefresher != null) {
      await tokenRefresher!(creds);
      return _controlRequest(method, uri, body: body, allowRefresh: false);
    }
    return (statusCode: res.statusCode, body: text);
  }

  /// Uploads [bytes] (already AES-GCM encrypted by the vault) and returns
  /// the server-assigned attachment id. [sha256] MUST be the SHA-256 of
  /// [bytes] (the ciphertext).
  Future<String> uploadCiphertext({
    required List<int> bytes,
    required List<int> sha256,
    required String mimeType,
  }) async {
    final presignUri = _baseUri.resolve('/sync/attachments');
    final presignRes = await _controlRequest(
      'POST',
      presignUri,
      body: jsonEncode({
        'sizeBytes': bytes.length,
        'sha256': base64Encode(sha256),
        'mimeType': mimeType,
      }),
    );
    if (presignRes.statusCode < 200 || presignRes.statusCode >= 300) {
      throw HttpException(
          'presign HTTP ${presignRes.statusCode}: ${presignRes.body}',
          uri: presignUri);
    }
    final presign = jsonDecode(presignRes.body) as Map<String, dynamic>;
    final attachmentId = presign['attachmentId'] as String;
    final uploadUrl = Uri.parse(presign['uploadUrl'] as String);

    final putReq = await _http.putUrl(uploadUrl);
    putReq.headers.contentType = ContentType.parse(mimeType);
    putReq.headers.set('content-length', bytes.length.toString());
    putReq.add(bytes);
    final putRes = await putReq.close().timeout(transferDeadline);
    await putRes.drain<void>().timeout(transferDeadline);
    if (putRes.statusCode < 200 || putRes.statusCode >= 300) {
      throw HttpException('upload HTTP ${putRes.statusCode}', uri: uploadUrl);
    }

    final commitUri = _baseUri.resolve('/sync/attachments/$attachmentId/commit');
    final commitRes = await _controlRequest('POST', commitUri);
    if (commitRes.statusCode != 204 && commitRes.statusCode != 200) {
      throw HttpException('commit HTTP ${commitRes.statusCode}: ${commitRes.body}',
          uri: commitUri);
    }
    return attachmentId;
  }

  /// Downloads the ciphertext for [serverId] via the signed-URL dance.
  Future<Uint8List> downloadCiphertext(String serverId) async {
    final presignUri = _baseUri.resolve('/sync/attachments/$serverId');
    final presignRes = await _controlRequest('GET', presignUri);
    if (presignRes.statusCode < 200 || presignRes.statusCode >= 300) {
      throw HttpException(
          'presign HTTP ${presignRes.statusCode}: ${presignRes.body}',
          uri: presignUri);
    }
    final presign = jsonDecode(presignRes.body) as Map<String, dynamic>;
    final downloadUrl = Uri.parse(presign['downloadUrl'] as String);
    final getReq = await _http.getUrl(downloadUrl);
    final getRes = await getReq.close().timeout(transferDeadline);
    if (getRes.statusCode < 200 || getRes.statusCode >= 300) {
      throw HttpException('download HTTP ${getRes.statusCode}',
          uri: downloadUrl);
    }
    final chunks = <int>[];
    await getRes.forEach(chunks.addAll).timeout(transferDeadline);
    return Uint8List.fromList(chunks);
  }

  Future<void> deleteRemote(String serverId) async {
    final uri = _baseUri.resolve('/sync/attachments/${Uri.encodeComponent(serverId)}');
    final res = await _controlRequest('DELETE', uri);
    if (res.statusCode != 204 &&
        res.statusCode != 200 &&
        res.statusCode != 404) {
      throw HttpException('delete HTTP ${res.statusCode}: ${res.body}',
          uri: uri);
    }
  }

  Future<RemoteSyncCredentials> _requireCreds() async {
    final creds = await credentials.load();
    if (creds == null) {
      throw StateError('No online credentials; connect account first');
    }
    return creds;
  }

  void close() => _http.close(force: true);
}
