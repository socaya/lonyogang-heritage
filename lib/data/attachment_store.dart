import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import '../core/crypto.dart';
import '../domain/models.dart';

typedef DirectoryResolver = Future<Directory> Function();

/// Encrypted-at-rest attachment store. Files live under the application's
/// private documents directory in a subfolder named "vault-attachments" and
/// are AES-GCM encrypted under the vault key (or a derived per-file key
/// when the vault has no passphrase). Decryption happens on demand into a
/// temporary file that the caller is responsible for deleting.
class AttachmentStore {
  AttachmentStore({DirectoryResolver? resolveDirectory})
      : _resolveDirectory = resolveDirectory ?? _defaultResolver;

  static const subdirectory = 'vault-attachments';
  final DirectoryResolver _resolveDirectory;

  static Future<Directory> _defaultResolver() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/$subdirectory');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<Directory> _dir() async {
    final dir = await _resolveDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  Future<bool> exists(AttachmentRef ref) async {
    if (ref.relativePath.isEmpty) return false;
    final dir = await _dir();
    return File('${dir.path}/${ref.relativePath}').existsSync();
  }

  Future<AttachmentRef> write({
    required String documentId,
    required List<int> bytes,
    required String filename,
    required String mimeType,
    SecretKey? key,
  }) async {
    final dir = await _dir();
    final effectiveKey = key ?? await _fallbackKey(documentId);
    final blob = await VaultCrypto.encryptBytes(bytes, effectiveKey);
    final hash = await Sha256().hash(bytes);
    final relative = '$documentId-${DateTime.now().microsecondsSinceEpoch}.bin';
    final file = File('${dir.path}/$relative');
    await file.writeAsBytes(blob, flush: true);
    return AttachmentRef(
        originalFilename: filename,
        mimeType: mimeType,
        relativePath: relative,
        sizeBytes: bytes.length,
        sha256Hex: _hex(hash.bytes),
        addedAt: DateTime.now());
  }

  /// Reads and decrypts a stored attachment. Throws if the SHA-256 of the
  /// decrypted bytes disagrees with the recorded fingerprint.
  /// If [fallbackKey] is supplied and decryption with [key] fails (for example
  /// on legacy local files encrypted with a device-local key prior to syncing
  /// a shared content key), retries transparently with [fallbackKey].
  Future<Uint8List> read(
    AttachmentRef ref, {
    SecretKey? key,
    SecretKey? fallbackKey,
  }) async {
    final dir = await _dir();
    final file = File('${dir.path}/${ref.relativePath}');
    final blob = await file.readAsBytes();
    final effectiveKey =
        key ?? await _fallbackKey(_documentIdFromPath(ref.relativePath));
    Uint8List plain;
    try {
      plain = await VaultCrypto.decryptBytes(blob, effectiveKey);
    } catch (_) {
      if (fallbackKey != null && fallbackKey != effectiveKey) {
        plain = await VaultCrypto.decryptBytes(blob, fallbackKey);
      } else {
        rethrow;
      }
    }
    final hash = await Sha256().hash(plain);
    if (_hex(hash.bytes) != ref.sha256Hex) {
      throw const FormatException('Attachment integrity check failed');
    }
    return plain;
  }

  Future<void> delete(AttachmentRef ref) async {
    final dir = await _dir();
    final file = File('${dir.path}/${ref.relativePath}');
    if (file.existsSync()) file.deleteSync();
  }

  /// Returns the raw ciphertext for [ref] without decrypting. Used by the
  /// AttachmentSyncer so it can push the exact bytes the server will later
  /// hand back to another device.
  Future<Uint8List> readCiphertext(AttachmentRef ref) async {
    final dir = await _dir();
    final file = File('${dir.path}/${ref.relativePath}');
    return file.readAsBytes();
  }

  /// Writes previously-encrypted [ciphertext] pulled from the server into
  /// the local attachments directory under a fresh relative path. The
  /// returned AttachmentRef can then be stored on the DocumentRecord.
  Future<AttachmentRef> writeCiphertext({
    required String documentId,
    required Uint8List ciphertext,
    required String filename,
    required String mimeType,
    required int sizeBytes,
    required String sha256Hex,
    required String serverId,
  }) async {
    final dir = await _dir();
    final relative = '$documentId-${DateTime.now().microsecondsSinceEpoch}.bin';
    final file = File('${dir.path}/$relative');
    await file.writeAsBytes(ciphertext, flush: true);
    return AttachmentRef(
      originalFilename: filename,
      mimeType: mimeType,
      relativePath: relative,
      sizeBytes: sizeBytes,
      sha256Hex: sha256Hex,
      addedAt: DateTime.now(),
      serverId: serverId,
    );
  }

  /// Expose the hex helper so callers computing a hash elsewhere can
  /// render it in the same format we persist.
  static String hex(List<int> bytes) => _hex(bytes);

  /// Returns the SHA-256 digest of the stored ciphertext bytes so the
  /// backend can verify integrity of uploaded ciphertext without ever
  /// seeing the plaintext hash.
  Future<List<int>> ciphertextSha256(AttachmentRef ref) async {
    final ciphertext = await readCiphertext(ref);
    final hash = await Sha256().hash(ciphertext);
    return hash.bytes;
  }

  /// Re-encrypts an existing on-disk attachment when the vault key changes
  /// (enabling, rotating, or disabling a passphrase). Returns the unchanged
  /// [AttachmentRef] metadata if successful (plaintext size & SHA-256 remain
  /// identical while the ciphertext on disk is atomically replaced).
  Future<AttachmentRef> reencrypt(
    AttachmentRef ref, {
    SecretKey? fromKey,
    SecretKey? fromFallbackKey,
    SecretKey? toKey,
  }) async {
    final plain = await read(ref, key: fromKey, fallbackKey: fromFallbackKey);
    final dir = await _dir();
    final docId = _documentIdFromPath(ref.relativePath);
    final nextKey = toKey ?? await _fallbackKey(docId);
    final blob = await VaultCrypto.encryptBytes(plain, nextKey);
    final file = File('${dir.path}/${ref.relativePath}');
    final tmp = File('${dir.path}/${ref.relativePath}.tmp');
    await tmp.writeAsBytes(blob, flush: true);
    await tmp.rename(file.path);
    return ref;
  }

  /// Sanitizes an attachment filename before writing to a temp directory so
  /// path separators, drive prefixes, or `..` segments cannot escape [tmp].
  static String sanitizeFilename(String raw) {
    final base = raw
        .replaceAll('\\', '/')
        .split('/')
        .last
        .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
        .trim();
    if (base.isEmpty || base == '.' || base == '..') {
      return 'attachment.bin';
    }
    return base.replaceAll('..', '_');
  }

  /// Materializes the decrypted bytes into a temporary file so that
  /// [OpenFilex] (or similar) can hand them to the OS viewer. Call
  /// [cleanupTempPreviews] on startup and vault lock so plaintext copies do
  /// not linger in the system temp directory.
  Future<File> materialize(
    AttachmentRef ref, {
    SecretKey? key,
    SecretKey? fallbackKey,
  }) async {
    final bytes = await read(ref, key: key, fallbackKey: fallbackKey);
    final tmp = Directory.systemTemp.createTempSync('lonyogang-attachment-');
    final safeName = sanitizeFilename(ref.originalFilename);
    final file = File('${tmp.path}/$safeName');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Best-effort deletion of every temporary preview directory created by
  /// [materialize] and temporary exported PDF/CSV report files. Safe to invoke
  /// on app startup, backgrounding, or vault lock.
  static Future<int> cleanupTempPreviews() async {
    var removed = 0;
    void sweepDir(Directory root) {
      if (!root.existsSync()) return;
      for (final entity in root.listSync(followLinks: false)) {
        final name = entity.uri.pathSegments
                .where((s) => s.isNotEmpty)
                .lastOrNull ??
            '';
        if (name.startsWith('lonyogang-attachment') ||
            name == 'lonyogang-reports') {
          try {
            entity.deleteSync(recursive: true);
            removed += 1;
          } catch (_) {}
        }
      }
    }

    try {
      sweepDir(Directory.systemTemp);
    } catch (_) {}
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        final tempDir = await getTemporaryDirectory()
            .timeout(const Duration(milliseconds: 500));
        if (tempDir.path != Directory.systemTemp.path) {
          sweepDir(tempDir);
        }
      } catch (_) {}
    }
    return removed;
  }

  /// Fallback key for attachments created before a passphrase was set. It is
  /// derived from a device-stable hash of the document id and is deliberately
  /// weaker than a passphrase: the user is warned to enable encryption.
  Future<SecretKey> _fallbackKey(String documentId) async {
    final seed = 'lonyogang-fallback-$documentId';
    return VaultCrypto.deriveKey(seed, List<int>.filled(16, 7));
  }

  /// Extracts the original documentId from `<documentId>-<micros>.bin`.
  /// Uses [lastIndexOf] because [documentId] itself contains hyphens
  /// (e.g. `asset-<id>`, `event-<id>`, `expense-<id>`, or UUID/makeId values).
  String _documentIdFromPath(String relative) {
    final dash = relative.lastIndexOf('-');
    return dash <= 0 ? relative : relative.substring(0, dash);
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
