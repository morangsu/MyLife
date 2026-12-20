import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/clock/clock.dart';
import '../../../core/database/database.dart';
import '../../../core/security/local_media_cipher.dart';

/// 重要附件（仅发票/保单的图片或 PDF）：本地文件用设备密钥（LocalMediaCipher）静态加密，
/// 元数据写入 attachments 表；跨设备媒体由 SyncMediaService 使用同步密钥加密同步。
class AttachmentService {
  final AppDatabase db;
  final Clock clock;
  final LocalMediaCipher mediaCipher;
  final Future<Directory> Function()? docsDirProvider;

  AttachmentService({required this.db, required this.clock, LocalMediaCipher? mediaCipher, this.docsDirProvider})
      : mediaCipher = mediaCipher ?? LocalMediaCipher();

  static const Set<String> allowedMimes = {'image/jpeg', 'image/png', 'image/webp', 'application/pdf'};
  static const int largeFileWarningBytes = 20 * 1024 * 1024;

  Future<Directory> _docsDir() async {
    final d = docsDirProvider != null ? await docsDirProvider!() : await getApplicationDocumentsDirectory();
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  File _fileFor(Directory docs, String localPath) => File(p.isAbsolute(localPath) ? localPath : p.join(docs.path, localPath));

  static String cleanFileName(String name) {
    final base = name.split(RegExp(r'[\\/]')).last.trim();
    final out = base.isEmpty ? 'attachment' : base;
    return out.length <= 120 ? out : out.substring(out.length - 120);
  }

  static String extFor(String fileName, String mime) {
    final dot = fileName.lastIndexOf('.');
    if (dot >= 0 && dot < fileName.length - 1) {
      final ext = fileName.substring(dot).toLowerCase();
      if (RegExp(r'^\.[a-z0-9]{1,8}$').hasMatch(ext)) return ext;
    }
    switch (mime.toLowerCase()) {
      case 'application/pdf':
        return '.pdf';
      case 'image/png':
        return '.png';
      case 'image/webp':
        return '.webp';
      case 'image/jpeg':
        return '.jpg';
      default:
        return '.bin';
    }
  }

  static String mimeForFileName(String fileName) {
    final l = fileName.toLowerCase();
    if (l.endsWith('.pdf')) return 'application/pdf';
    if (l.endsWith('.png')) return 'image/png';
    if (l.endsWith('.webp')) return 'image/webp';
    if (l.endsWith('.jpg') || l.endsWith('.jpeg')) return 'image/jpeg';
    return 'application/octet-stream';
  }

  static bool _isEncrypted(Uint8List raw) {
    const magic = [0x4d, 0x4c, 0x46, 0x49, 0x4c, 0x45, 0x31]; // MLFILE1
    if (raw.length < magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (raw[i] != magic[i]) return false;
    }
    return true;
  }

  Future<List<Attachment>> listFor(String ownerType, int ownerId) async {
    final q = db.select(db.attachments)
      ..where((a) => a.ownerType.equals(ownerType) & a.ownerId.equals(ownerId) & a.deletedAt.isNull())
      ..orderBy([(a) => OrderingTerm.desc(a.createdAt)]);
    return q.get();
  }

  Future<void> purgeFileIfUnused(String localPath) async {
    try {
      final rows = await (db.select(db.attachments)..where((a) => a.localPath.equals(localPath))).get();
      if (rows.isNotEmpty) return;
      final docs = await _docsDir();
      final f = _fileFor(docs, localPath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<bool> fileExists(String localPath) async {
    try {
      final docs = await _docsDir();
      return await _fileFor(docs, localPath).exists();
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List?> readPlainOrNull(String localPath) async {
    try {
      final docs = await _docsDir();
      final f = _fileFor(docs, localPath);
      if (!await f.exists()) return null;
      final raw = await f.readAsBytes();
      if (_isEncrypted(raw)) return await mediaCipher.decryptBytes(raw);
      return raw;
    } on FileSystemException {
      return null;
    }
  }

  Future<Attachment> addBytes({
    required String ownerType,
    required int ownerId,
    required Uint8List bytes,
    required String fileName,
    String mime = '',
  }) async {
    final name = cleanFileName(fileName);
    final cleanMime = mime.trim().toLowerCase().isEmpty ? mimeForFileName(name) : mime.trim().toLowerCase();
    final sha = crypto.sha256.convert(bytes).toString();
    final existing = await (db.select(db.attachments)
          ..where((a) =>
              a.ownerType.equals(ownerType) &
              a.ownerId.equals(ownerId) &
              a.sha256.equals(sha) &
              a.fileName.equals(name) &
              a.deletedAt.isNull()))
        .get();
    if (existing.isNotEmpty) return existing.first;
    final localPath = await persistPlainBytes(plain: bytes, sha: sha, mime: cleanMime, fileName: name);
    final now = clock.now().millisecondsSinceEpoch;
    final id = await db.into(db.attachments).insert(AttachmentsCompanion.insert(
          ownerType: ownerType,
          ownerId: ownerId,
          sha256: sha,
          fileName: name,
          mime: cleanMime,
          sizeBytes: Value(bytes.length),
          localPath: localPath,
          deletedAt: const Value(null),
          createdAt: now,
          updatedAt: now,
        ));
    return (db.select(db.attachments)..where((a) => a.id.equals(id))).getSingle();
  }

  /// 把明文媒体加密写入应用私有目录，返回相对 docs 的路径（供本地/远端媒体落地复用）。
  Future<String> persistPlainBytes({
    required Uint8List plain,
    required String sha,
    required String mime,
    required String fileName,
  }) async {
    final docs = await _docsDir();
    final dir = Directory(p.join(docs.path, 'images'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final ext = extFor(fileName, mime);
    final rel = 'images/attach_$sha$ext';
    final target = File(p.join(docs.path, rel));
    if (!await target.exists()) {
      final enc = await mediaCipher.encryptBytes(plain);
      await target.writeAsBytes(enc, flush: true);
    }
    return rel;
  }

  Future<Uint8List> readBytes(Attachment a) async {
    final docs = await _docsDir();
    final raw = await _fileFor(docs, a.localPath).readAsBytes();
    if (_isEncrypted(raw)) return mediaCipher.decryptBytes(raw);
    return raw;
  }

  Future<void> updateLegacyIdentity(Attachment a, {required String sha, required int size}) async {
    if (a.sha256 == sha && a.sizeBytes == size) return;
    await (db.update(db.attachments)..where((x) => x.id.equals(a.id))).write(AttachmentsCompanion(
      sha256: Value(sha),
      sizeBytes: Value(size),
      updatedAt: Value(clock.now().millisecondsSinceEpoch),
    ));
  }

  Future<void> softDelete(int id) async {
    final now = clock.now().millisecondsSinceEpoch;
    await (db.update(db.attachments)..where((a) => a.id.equals(id))).write(AttachmentsCompanion(
      deletedAt: Value(now),
      updatedAt: Value(now),
    ));
  }

  Future<void> restore(int id) async {
    final now = clock.now().millisecondsSinceEpoch;
    await (db.update(db.attachments)..where((a) => a.id.equals(id))).write(AttachmentsCompanion(
      deletedAt: const Value(null),
      updatedAt: Value(now),
    ));
  }

  /// 启动时清理上次运行遗留的明文预览临时文件（仅应用私有 preview 目录）。
  Future<void> cleanupPreviews() async {
    try {
      final docs = await _docsDir();
      final dir = Directory(p.join(docs.path, 'preview'));
      if (!await dir.exists()) return;
      await for (final ent in dir.list()) {
        if (ent is File) {
          try {
            await ent.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<Directory> previewDirectory() async {
    final docs = await _docsDir();
    final dir = Directory(p.join(docs.path, 'preview'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 生成明文预览/临时打开文件（应用私有 docs/preview 目录；退出后可清理）。
  Future<String> writePreview(Attachment a) async {
    final docs = await _docsDir();
    final dir = Directory(p.join(docs.path, 'preview'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final ext = extFor(a.fileName, a.mime);
    final name = '${a.sha256.isEmpty ? 'preview_${a.id}' : a.sha256}$ext';
    // 预览临时文件为明文，只保留当前打开的一份，减少私有目录内明文残留
    try {
      await for (final ent in dir.list()) {
        if (ent is File && p.basename(ent.path) != name) {
          try {
            await ent.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
    final plain = await readBytes(a);
    final f = File(p.join(dir.path, name));
    await f.writeAsBytes(plain, flush: true);
    return f.path;
  }
}