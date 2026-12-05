import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );
  runApp(const ProvodnikApp());
}

/* =========================================================================
   1. НАТИВНЫЙ МОСТ ANDROID (РАЗРЕШЕНИЯ, ТОМА, ОТКРЫТИЕ, ПОДЕЛИТЬСЯ, ПРЕВЬЮ)
   ========================================================================= */

class NativeBridge {
  static const MethodChannel _channel = MethodChannel('com.provodnik.app/native');

  static Future<bool> hasStoragePermission() async {
    try {
      final res = await _channel.invokeMethod<bool>('hasStoragePermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestStoragePermission() async {
    try {
      await _channel.invokeMethod('requestStoragePermission');
    } catch (_) {}
  }

  static Future<List<StorageVolume>> getStorageVolumes() async {
    try {
      final list = await _channel.invokeMethod<List<dynamic>>('getStorageVolumes');
      if (list == null || list.isEmpty) {
        return [
          StorageVolume(
            path: '/storage/emulated/0',
            label: 'Внутренняя память',
            totalBytes: 0,
            freeBytes: 0,
            isRemovable: false,
          ),
        ];
      }
      return list.map((raw) {
        final m = Map<String, dynamic>.from(raw as Map);
        return StorageVolume(
          path: (m['path'] as String?) ?? '/storage/emulated/0',
          label: (m['label'] as String?) ?? 'Накопитель',
          totalBytes: (m['totalBytes'] as num?)?.toInt() ?? 0,
          freeBytes: (m['freeBytes'] as num?)?.toInt() ?? 0,
          isRemovable: (m['isRemovable'] as bool?) ?? false,
        );
      }).toList();
    } catch (_) {
      return [
        StorageVolume(
          path: '/storage/emulated/0',
          label: 'Внутренняя память',
          totalBytes: 0,
          freeBytes: 0,
          isRemovable: false,
        ),
      ];
    }
  }

  static Future<bool> openFile(String path) async {
    try {
      final ok = await _channel.invokeMethod<bool>('openFile', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> shareFile(String path) async {
    try {
      final ok = await _channel.invokeMethod<bool>('shareFile', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> shareMultipleFiles(List<String> paths) async {
    if (paths.isEmpty) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'shareMultipleFiles',
        {'paths': paths},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> notifyMediaScanner(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _channel.invokeMethod('notifyMediaScanner', {'paths': paths});
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> createZip(
    List<String> paths,
    String outputPath,
  ) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('createZip', {
        'paths': paths,
        'outputPath': outputPath,
      });
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (_) {}
    return {'ok': false, 'error': 'Не удалось создать архив'};
  }

  static Future<List<ZipEntryInfo>> listZipEntries(String path) async {
    try {
      final list = await _channel.invokeMethod<List<dynamic>>(
        'listZipEntries',
        {'path': path},
      );
      if (list == null) return [];
      return list.map((raw) {
        final m = Map<String, dynamic>.from(raw as Map);
        return ZipEntryInfo(
          name: (m['name'] as String?) ?? '',
          size: (m['size'] as num?)?.toInt() ?? 0,
          compressedSize: (m['compressedSize'] as num?)?.toInt() ?? 0,
          isDirectory: (m['isDirectory'] as bool?) ?? false,
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Map<String, dynamic>> extractZip(
    String path,
    String destDir,
  ) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('extractZip', {
        'path': path,
        'destDir': destDir,
      });
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (_) {}
    return {'ok': false, 'error': 'Не удалось распаковать архив'};
  }

  static Future<bool> canUseBiometrics() async {
    try {
      final ok = await _channel.invokeMethod<bool>('canUseBiometrics');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticateBiometric({
    String title = 'Личный Сейф',
    String subtitle = 'Подтвердите вход отпечатком пальца',
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('authenticateBiometric', {
        'title': title,
        'subtitle': subtitle,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> audioPlay(String path) async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'audioPlay',
        {'path': path},
      );
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (_) {}
    return {'ok': false};
  }

  static Future<void> audioPause() async {
    try {
      await _channel.invokeMethod('audioPause');
    } catch (_) {}
  }

  static Future<void> audioResume() async {
    try {
      await _channel.invokeMethod('audioResume');
    } catch (_) {}
  }

  static Future<void> audioSeek(int positionMs) async {
    try {
      await _channel.invokeMethod('audioSeek', {'positionMs': positionMs});
    } catch (_) {}
  }

  static Future<void> audioStop() async {
    try {
      await _channel.invokeMethod('audioStop');
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> audioStatus() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('audioStatus');
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (_) {}
    return {
      'active': false,
      'isPlaying': false,
      'positionMs': 0,
      'durationMs': 0,
      'path': '',
    };
  }

  static Future<Uint8List?> getThumbnail(
    String path,
    String type, {
    int maxSize = 240,
  }) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('getThumbnail', {
        'path': path,
        'type': type,
        'maxSize': maxSize,
      });
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> getConfigDir() async {
    try {
      return await _channel.invokeMethod<String>('getConfigDir');
    } catch (_) {
      return null;
    }
  }

  static Future<String?> computeFileSha256(String path) async {
    try {
      final nativeHash = await _channel.invokeMethod<String>(
        'computeFileSha256',
        {'path': path},
      );
      if (nativeHash != null && nativeHash.length == 64) {
        return nativeHash;
      }
    } catch (_) {}
    return PureDartSha256.hashFile(path);
  }
}

/* =========================================================================
   2. ЦВЕТОВАЯ ПАЛИТРА И МОДЕЛИ ДАННЫХ
   ========================================================================= */

class FolderColorPalette {
  final String key;
  final String name;
  final Color primary;
  final Color secondary;

  const FolderColorPalette({
    required this.key,
    required this.name,
    required this.primary,
    required this.secondary,
  });

  LinearGradient get gradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [primary, secondary],
      );
}

const Map<String, FolderColorPalette> kPalette = {
  'indigo': FolderColorPalette(
    key: 'indigo',
    name: 'Индиго',
    primary: Color(0xFF6366F1),
    secondary: Color(0xFF4F46E5),
  ),
  'rose': FolderColorPalette(
    key: 'rose',
    name: 'Розовый',
    primary: Color(0xFFF43F5E),
    secondary: Color(0xFFDB2777),
  ),
  'violet': FolderColorPalette(
    key: 'violet',
    name: 'Фиолет',
    primary: Color(0xFF8B5CF6),
    secondary: Color(0xFF7C3AED),
  ),
  'emerald': FolderColorPalette(
    key: 'emerald',
    name: 'Изумруд',
    primary: Color(0xFF10B981),
    secondary: Color(0xFF0D9488),
  ),
  'blue': FolderColorPalette(
    key: 'blue',
    name: 'Синий',
    primary: Color(0xFF3B82F6),
    secondary: Color(0xFF2563EB),
  ),
  'amber': FolderColorPalette(
    key: 'amber',
    name: 'Янтарь',
    primary: Color(0xFFF59E0B),
    secondary: Color(0xFFEA580C),
  ),
  'cyan': FolderColorPalette(
    key: 'cyan',
    name: 'Бирюза',
    primary: Color(0xFF06B6D4),
    secondary: Color(0xFF0284C7),
  ),
  'orange': FolderColorPalette(
    key: 'orange',
    name: 'Оранж',
    primary: Color(0xFFF97316),
    secondary: Color(0xFFDC2626),
  ),
  'slate': FolderColorPalette(
    key: 'slate',
    name: 'Графит',
    primary: Color(0xFF64748B),
    secondary: Color(0xFF475569),
  ),
};

class StorageVolume {
  final String path;
  final String label;
  final int totalBytes;
  final int freeBytes;
  final bool isRemovable;

  StorageVolume({
    required this.path,
    required this.label,
    required this.totalBytes,
    required this.freeBytes,
    required this.isRemovable,
  });

  int get usedBytes => totalBytes > freeBytes ? totalBytes - freeBytes : 0;

  double get usedPercent =>
      totalBytes > 0 ? (usedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
}

enum FileCategory {
  folder,
  image,
  video,
  audio,
  doc,
  archive,
  apk,
  junk,
  other,
}

class ExplorerItem {
  final String path;
  final String name;
  final String parentPath;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime modified;
  final FileCategory category;
  final String? cleanupReason; // 'unused' | 'junk' | 'apk' | 'large'
  final String? reasonLabel;
  final bool isDownload;

  ExplorerItem({
    required this.path,
    required this.name,
    required this.parentPath,
    required this.isDirectory,
    required this.sizeBytes,
    required this.modified,
    required this.category,
    this.cleanupReason,
    this.reasonLabel,
    this.isDownload = false,
  });

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  int get daysSinceModified {
    final diff = DateTime.now().difference(modified).inDays;
    return diff < 0 ? 0 : diff;
  }
}

class TrashItem {
  final String id;
  final String trashPath;
  final String originalPath;
  final String originalParent;
  final String name;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime deletedAt;
  final FileCategory category;

  TrashItem({
    required this.id,
    required this.trashPath,
    required this.originalPath,
    required this.originalParent,
    required this.name,
    required this.isDirectory,
    required this.sizeBytes,
    required this.deletedAt,
    required this.category,
  });

  int daysRemaining(int retentionDays) {
    final elapsed = DateTime.now().difference(deletedAt).inDays;
    final rem = retentionDays - (elapsed < 0 ? 0 : elapsed);
    return rem < 0 ? 0 : rem;
  }

  bool isExpired(int retentionDays) {
    return DateTime.now().difference(deletedAt).inHours >= retentionDays * 24;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'trashPath': trashPath,
        'originalPath': originalPath,
        'originalParent': originalParent,
        'name': name,
        'isDirectory': isDirectory,
        'sizeBytes': sizeBytes,
        'deletedAt': deletedAt.toIso8601String(),
        'category': category.name,
      };

  static TrashItem? fromJson(Map<String, dynamic> m) {
    try {
      final catName = (m['category'] as String?) ?? 'other';
      final cat = FileCategory.values.firstWhere(
        (c) => c.name == catName,
        orElse: () => FileCategory.other,
      );
      return TrashItem(
        id: m['id'] as String,
        trashPath: m['trashPath'] as String,
        originalPath: m['originalPath'] as String,
        originalParent: m['originalParent'] as String,
        name: m['name'] as String,
        isDirectory: (m['isDirectory'] as bool?) ?? false,
        sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
        deletedAt: DateTime.tryParse((m['deletedAt'] as String?) ?? '') ?? DateTime.now(),
        category: cat,
      );
    } catch (_) {
      return null;
    }
  }
}

class DuplicateGroup {
  final String sha256;
  final int sizeBytes;
  final List<ExplorerItem> items;

  DuplicateGroup({
    required this.sha256,
    required this.sizeBytes,
    required this.items,
  });

  String get originalPath => items.first.path;
  int get reclaimableBytes => items.length > 1 ? sizeBytes * (items.length - 1) : 0;
}

class ZipEntryInfo {
  final String name;
  final int size;
  final int compressedSize;
  final bool isDirectory;

  const ZipEntryInfo({
    required this.name,
    required this.size,
    required this.compressedSize,
    required this.isDirectory,
  });
}

class VaultItem {
  final String id;
  final String vaultPath;
  final String originalPath;
  final String originalParent;
  final String name;
  final int sizeBytes;
  final DateTime movedAt;
  final FileCategory category;

  VaultItem({
    required this.id,
    required this.vaultPath,
    required this.originalPath,
    required this.originalParent,
    required this.name,
    required this.sizeBytes,
    required this.movedAt,
    required this.category,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'vaultPath': vaultPath,
        'originalPath': originalPath,
        'originalParent': originalParent,
        'name': name,
        'sizeBytes': sizeBytes,
        'movedAt': movedAt.toIso8601String(),
        'category': category.name,
      };

  static VaultItem? fromJson(Map<String, dynamic> m) {
    try {
      final catName = (m['category'] as String?) ?? 'other';
      final cat = FileCategory.values.firstWhere(
        (c) => c.name == catName,
        orElse: () => FileCategory.other,
      );
      return VaultItem(
        id: m['id'] as String,
        vaultPath: m['vaultPath'] as String,
        originalPath: m['originalPath'] as String,
        originalParent: m['originalParent'] as String,
        name: m['name'] as String,
        sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
        movedAt: DateTime.tryParse((m['movedAt'] as String?) ?? '') ?? DateTime.now(),
        category: cat,
      );
    } catch (_) {
      return null;
    }
  }
}

class FileTag {
  final String id;
  final String name;
  final String colorKey;
  final bool isFavorite;

  const FileTag({
    required this.id,
    required this.name,
    required this.colorKey,
    this.isFavorite = false,
  });

  FolderColorPalette get palette => kPalette[colorKey] ?? kPalette['indigo']!;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'colorKey': colorKey,
        'isFavorite': isFavorite,
      };

  static FileTag? fromJson(Map<String, dynamic> m) {
    try {
      return FileTag(
        id: m['id'] as String,
        name: m['name'] as String,
        colorKey: (m['colorKey'] as String?) ?? 'indigo',
        isFavorite: (m['isFavorite'] as bool?) ?? false,
      );
    } catch (_) {
      return null;
    }
  }
}

const List<FileTag> kDefaultTags = [
  FileTag(id: 'fav', name: 'Избранное', colorKey: 'amber', isFavorite: true),
  FileTag(id: 'important', name: '#Важное', colorKey: 'rose'),
  FileTag(id: 'receipts', name: '#Чеки', colorKey: 'emerald'),
  FileTag(id: 'work', name: '#Работа', colorKey: 'blue'),
  FileTag(id: 'trip', name: '#Поездка', colorKey: 'violet'),
];

class TreemapNode {
  final String path;
  final String name;
  final int sizeBytes;
  final bool isDirectory;
  final FileCategory category;
  final FolderColorPalette palette;
  final int fileCount;

  TreemapNode({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.isDirectory,
    required this.category,
    required this.palette,
    this.fileCount = 0,
  });
}

class TreemapRectItem {
  final TreemapNode node;
  final double x;
  final double y;
  final double w;
  final double h;
  final double percent;

  TreemapRectItem({
    required this.node,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.percent,
  });
}

List<TreemapRectItem> computeSquarifiedTreemap(
  List<TreemapNode> rawNodes,
  double width,
  double height,
) {
  final positive = rawNodes.where((n) => n.sizeBytes > 0).toList()
    ..sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
  if (positive.isEmpty || width <= 0 || height <= 0) return [];

  final totalSize = positive.fold<int>(0, (s, n) => s + n.sizeBytes);
  if (totalSize <= 0) return [];

  final totalArea = width * height;
  final scaled = positive
      .map((n) => (
            node: n,
            area: (n.sizeBytes / totalSize) * totalArea,
            percent: (n.sizeBytes / totalSize) * 100.0,
          ))
      .toList();

  double worstRatio(List<double> areas, double shortSide) {
    if (areas.isEmpty || shortSide <= 0) return double.infinity;
    final sum = areas.fold<double>(0.0, (a, b) => a + b);
    if (sum <= 0) return double.infinity;
    double maxA = areas.first;
    double minA = areas.first;
    for (final a in areas) {
      if (a > maxA) maxA = a;
      if (a < minA) minA = a;
    }
    final sideSq = shortSide * shortSide;
    final sumSq = sum * sum;
    return math.max((sideSq * maxA) / sumSq, sumSq / (sideSq * minA));
  }

  final rects = <TreemapRectItem>[];
  double rx = 0;
  double ry = 0;
  double rw = width;
  double rh = height;

  int i = 0;
  while (i < scaled.length) {
    final shortSide = math.min(rw, rh);
    final row = [scaled[i]];
    final rowAreas = [scaled[i].area];
    i++;

    while (i < scaled.length) {
      final nextArea = scaled[i].area;
      final curWorst = worstRatio(rowAreas, shortSide);
      final nextWorst = worstRatio([...rowAreas, nextArea], shortSide);
      if (nextWorst <= curWorst) {
        row.add(scaled[i]);
        rowAreas.add(nextArea);
        i++;
      } else {
        break;
      }
    }

    final rowSum = rowAreas.fold<double>(0.0, (a, b) => a + b);
    if (rw >= rh) {
      final stripW = rh > 0 ? rowSum / rh : 0.0;
      double yCursor = ry;
      for (final entry in row) {
        final cellH = stripW > 0 ? entry.area / stripW : 0.0;
        rects.add(TreemapRectItem(
          node: entry.node,
          x: rx,
          y: yCursor,
          w: stripW,
          h: cellH,
          percent: entry.percent,
        ));
        yCursor += cellH;
      }
      rx += stripW;
      rw = math.max(0.0, rw - stripW);
    } else {
      final stripH = rw > 0 ? rowSum / rw : 0.0;
      double xCursor = rx;
      for (final entry in row) {
        final cellW = stripH > 0 ? entry.area / stripH : 0.0;
        rects.add(TreemapRectItem(
          node: entry.node,
          x: xCursor,
          y: ry,
          w: cellW,
          h: stripH,
          percent: entry.percent,
        ));
        xCursor += cellW;
      }
      ry += stripH;
      rh = math.max(0.0, rh - stripH);
    }
  }

  return rects;
}

/// Чистый Dart SHA-256 (резервный вариант, если нативный канал недоступен)
class PureDartSha256 {
  static const List<int> _k = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

  static Future<String?> hashFile(String path) async {
    try {
      final f = File(path);
      if (!await f.exists()) return null;
      final h = <int>[
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
      ];
      final w = Uint32List(64);
      final block = Uint8List(64);
      int blockLen = 0;
      int totalBytes = 0;

      void compress(Uint8List b) {
        for (int i = 0; i < 16; i++) {
          final j = i * 4;
          w[i] = ((b[j] << 24) | (b[j + 1] << 16) | (b[j + 2] << 8) | b[j + 3]) & 0xffffffff;
        }
        for (int i = 16; i < 64; i++) {
          final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
          final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
          w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
        }
        int a = h[0], b0 = h[1], c = h[2], d = h[3], e = h[4], f0 = h[5], g = h[6], hh = h[7];
        for (int i = 0; i < 64; i++) {
          final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
          final ch = (e & f0) ^ ((~e & 0xffffffff) & g);
          final t1 = (hh + s1 + ch + _k[i] + w[i]) & 0xffffffff;
          final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
          final maj = (a & b0) ^ (a & c) ^ (b0 & c);
          final t2 = (s0 + maj) & 0xffffffff;
          hh = g;
          g = f0;
          f0 = e;
          e = (d + t1) & 0xffffffff;
          d = c;
          c = b0;
          b0 = a;
          a = (t1 + t2) & 0xffffffff;
        }
        h[0] = (h[0] + a) & 0xffffffff;
        h[1] = (h[1] + b0) & 0xffffffff;
        h[2] = (h[2] + c) & 0xffffffff;
        h[3] = (h[3] + d) & 0xffffffff;
        h[4] = (h[4] + e) & 0xffffffff;
        h[5] = (h[5] + f0) & 0xffffffff;
        h[6] = (h[6] + g) & 0xffffffff;
        h[7] = (h[7] + hh) & 0xffffffff;
      }

      await for (final chunk in f.openRead()) {
        int offset = 0;
        totalBytes += chunk.length;
        while (offset < chunk.length) {
          final take = math.min(64 - blockLen, chunk.length - offset);
          block.setRange(blockLen, blockLen + take, chunk, offset);
          blockLen += take;
          offset += take;
          if (blockLen == 64) {
            compress(block);
            blockLen = 0;
          }
        }
      }

      block[blockLen++] = 0x80;
      if (blockLen > 56) {
        block.fillRange(blockLen, 64, 0);
        compress(block);
        blockLen = 0;
      }
      block.fillRange(blockLen, 56, 0);
      final bitLen = totalBytes * 8;
      for (int i = 0; i < 8; i++) {
        block[56 + i] = (bitLen >>> (56 - i * 8)) & 0xff;
      }
      compress(block);

      final sb = StringBuffer();
      for (final v in h) {
        sb.write(v.toRadixString(16).padLeft(8, '0'));
      }
      return sb.toString();
    } catch (_) {
      return null;
    }
  }

  static String hashString(String input) {
    final data = utf8.encode(input);
    final h = <int>[
      0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ];
    final w = Uint32List(64);
    final block = Uint8List(64);
    int blockLen = 0;

    void compress(Uint8List b) {
      for (int i = 0; i < 16; i++) {
        final j = i * 4;
        w[i] = ((b[j] << 24) | (b[j + 1] << 16) | (b[j + 2] << 8) | b[j + 3]) & 0xffffffff;
      }
      for (int i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }
      int a = h[0], b0 = h[1], c = h[2], d = h[3], e = h[4], f0 = h[5], g = h[6], hh = h[7];
      for (int i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f0) ^ ((~e & 0xffffffff) & g);
        final t1 = (hh + s1 + ch + _k[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b0) ^ (a & c) ^ (b0 & c);
        final t2 = (s0 + maj) & 0xffffffff;
        hh = g;
        g = f0;
        f0 = e;
        e = (d + t1) & 0xffffffff;
        d = c;
        c = b0;
        b0 = a;
        a = (t1 + t2) & 0xffffffff;
      }
      h[0] = (h[0] + a) & 0xffffffff;
      h[1] = (h[1] + b0) & 0xffffffff;
      h[2] = (h[2] + c) & 0xffffffff;
      h[3] = (h[3] + d) & 0xffffffff;
      h[4] = (h[4] + e) & 0xffffffff;
      h[5] = (h[5] + f0) & 0xffffffff;
      h[6] = (h[6] + g) & 0xffffffff;
      h[7] = (h[7] + hh) & 0xffffffff;
    }

    int offset = 0;
    while (offset < data.length) {
      final take = math.min(64 - blockLen, data.length - offset);
      block.setRange(blockLen, blockLen + take, data, offset);
      blockLen += take;
      offset += take;
      if (blockLen == 64) {
        compress(block);
        blockLen = 0;
      }
    }
    block[blockLen++] = 0x80;
    if (blockLen > 56) {
      block.fillRange(blockLen, 64, 0);
      compress(block);
      blockLen = 0;
    }
    block.fillRange(blockLen, 56, 0);
    final bitLen = data.length * 8;
    for (int i = 0; i < 8; i++) {
      block[56 + i] = (bitLen >>> (56 - i * 8)) & 0xff;
    }
    compress(block);

    final sb = StringBuffer();
    for (final v in h) {
      sb.write(v.toRadixString(16).padLeft(8, '0'));
    }
    return sb.toString();
  }
}

String formatDurationMs(int ms) {
  if (ms <= 0) return '00:00';
  final totalSec = ms ~/ 1000;
  final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
  final secs = (totalSec % 60).toString().padLeft(2, '0');
  return '$mins:$secs';
}

/* =========================================================================
   3. ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ ФОРМАТИРОВАНИЯ И КЛАССИФИКАЦИИ
   ========================================================================= */

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 Б';
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) {
    return '${(bytes / gb).toStringAsFixed(2).replaceAll('.', ',')} ГБ';
  }
  if (bytes >= mb) {
    final val = bytes / mb;
    return '${val < 10 ? val.toStringAsFixed(1).replaceAll('.', ',') : val.round()} МБ';
  }
  if (bytes >= kb) {
    return '${(bytes / kb).round()} КБ';
  }
  return '$bytes Б';
}

String formatGb(int bytes) {
  final gb = bytes <= 0 ? 0.0 : bytes / (1024 * 1024 * 1024);
  return '${gb.toStringAsFixed(1).replaceAll('.', ',')} ГБ';
}

String pluralize(int count, String one, String few, String many) {
  final mod10 = count % 10;
  final mod100 = count % 100;
  if (mod10 == 1 && mod100 != 11) return '$count $one';
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 10 || mod100 >= 20)) {
    return '$count $few';
  }
  return '$count $many';
}

String formatDateRu(DateTime dt) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(dt.year, dt.month, dt.day);
  final diff = today.difference(date).inDays;
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  if (diff == 0) return 'Сегодня, $hh:$mm';
  if (diff == 1) return 'Вчера, $hh:$mm';
  const months = [
    '',
    'янв.',
    'фев.',
    'мар.',
    'апр.',
    'мая',
    'июн.',
    'июл.',
    'авг.',
    'сен.',
    'окт.',
    'нояб.',
    'дек.',
  ];
  if (dt.year == now.year) {
    return '${dt.day} ${months[dt.month]}';
  }
  return '${dt.day} ${months[dt.month]} ${dt.year}';
}

FileCategory detectCategory(String fileName, bool isDirectory) {
  if (isDirectory) return FileCategory.folder;
  final dot = fileName.lastIndexOf('.');
  final ext = (dot > 0 && dot < fileName.length - 1)
      ? fileName.substring(dot + 1).toLowerCase()
      : '';
  const images = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'heif'};
  const videos = {'mp4', 'mkv', 'avi', 'mov', 'webm', '3gp', 'm4v', 'flv'};
  const audios = {'mp3', 'wav', 'ogg', 'flac', 'aac', 'm4a', 'opus', 'amr'};
  const docs = {
    'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
    'txt', 'rtf', 'csv', 'md', 'epub', 'fb2', 'djvu', 'odt', 'json', 'xml',
  };
  const archives = {'zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz'};
  const apks = {'apk', 'apks', 'xapk', 'aab'};
  const junk = {'tmp', 'temp', 'log', 'bak', 'old', 'cache', 'dmp', 'part', 'crdownload'};

  if (images.contains(ext)) return FileCategory.image;
  if (videos.contains(ext)) return FileCategory.video;
  if (audios.contains(ext)) return FileCategory.audio;
  if (docs.contains(ext)) return FileCategory.doc;
  if (archives.contains(ext)) return FileCategory.archive;
  if (apks.contains(ext)) return FileCategory.apk;
  if (junk.contains(ext)) return FileCategory.junk;
  return FileCategory.other;
}

bool isTextPreviewable(String ext) {
  const exts = {
    'txt', 'log', 'tmp', 'temp', 'json', 'xml', 'csv', 'md',
    'ini', 'cfg', 'yaml', 'yml', 'html', 'css', 'js', 'dart', 'kt', 'py',
  };
  return exts.contains(ext.toLowerCase());
}

IconData iconForCategory(FileCategory cat) {
  switch (cat) {
    case FileCategory.folder:
      return Icons.folder_rounded;
    case FileCategory.image:
      return Icons.image_rounded;
    case FileCategory.video:
      return Icons.videocam_rounded;
    case FileCategory.audio:
      return Icons.music_note_rounded;
    case FileCategory.doc:
      return Icons.description_rounded;
    case FileCategory.archive:
      return Icons.folder_zip_rounded;
    case FileCategory.apk:
      return Icons.android_rounded;
    case FileCategory.junk:
      return Icons.cleaning_services_rounded;
    case FileCategory.other:
      return Icons.insert_drive_file_rounded;
  }
}

String defaultColorKeyForCategory(FileCategory cat, String name) {
  if (cat == FileCategory.folder) {
    final low = name.toLowerCase();
    if (low.contains('download') || low.contains('загруз')) return 'cyan';
    if (low.contains('dcim') || low.contains('picture') || low.contains('photo') || low.contains('фото')) {
      return 'rose';
    }
    if (low.contains('movie') || low.contains('video') || low.contains('видео')) return 'violet';
    if (low.contains('music') || low.contains('audio') || low.contains('музык')) return 'emerald';
    if (low.contains('doc') || low.contains('докум')) return 'blue';
    if (low.contains('telegram') || low.contains('whatsapp') || low.contains('viber')) return 'indigo';
    if (low.contains('apk') || low.contains('arch')) return 'orange';
    final keys = ['amber', 'indigo', 'emerald', 'violet', 'cyan', 'rose', 'blue', 'orange'];
    return keys[name.hashCode.abs() % keys.length];
  }
  switch (cat) {
    case FileCategory.image:
      return 'rose';
    case FileCategory.video:
      return 'violet';
    case FileCategory.audio:
      return 'emerald';
    case FileCategory.doc:
      return 'blue';
    case FileCategory.archive:
      return 'amber';
    case FileCategory.apk:
      return 'orange';
    case FileCategory.junk:
      return 'slate';
    case FileCategory.other:
      return 'indigo';
    case FileCategory.folder:
      return 'amber';
  }
}

String labelForCategory(FileCategory cat) {
  switch (cat) {
    case FileCategory.folder:
      return 'Папки';
    case FileCategory.image:
      return 'Фото';
    case FileCategory.video:
      return 'Видео';
    case FileCategory.audio:
      return 'Аудио';
    case FileCategory.doc:
      return 'Документы';
    case FileCategory.archive:
      return 'Архивы';
    case FileCategory.apk:
      return 'APK';
    case FileCategory.junk:
      return 'Кэш и логи';
    case FileCategory.other:
      return 'Прочее';
  }
}

/* =========================================================================
   4. КЭШ МИНИАТЮР И ВИДЖЕТ ЖИВОГО ПРЕВЬЮ ФАЙЛОВ
   ========================================================================= */

class ThumbnailCache {
  static final Map<String, Uint8List?> _bytesCache = {};
  static final Map<String, String?> _textCache = {};
  static const int _maxEntries = 180;

  static Future<Uint8List?> loadBytes(
    String path,
    String type, {
    int maxSize = 220,
  }) async {
    final key = '$type|$maxSize|$path';
    if (_bytesCache.containsKey(key)) return _bytesCache[key];
    final data = await NativeBridge.getThumbnail(path, type, maxSize: maxSize);
    if (_bytesCache.length >= _maxEntries) {
      _bytesCache.remove(_bytesCache.keys.first);
    }
    _bytesCache[key] = data;
    return data;
  }

  static Future<String?> loadTextSnippet(String path, {int maxChars = 160}) async {
    final key = '$maxChars|$path';
    if (_textCache.containsKey(key)) return _textCache[key];
    String? snippet;
    try {
      final f = File(path);
      if (await f.exists()) {
        final raf = await f.open();
        try {
          final raw = await raf.read(maxChars * 3);
          final decoded = utf8.decode(raw, allowMalformed: true).trim();
          if (decoded.isNotEmpty) {
            snippet = decoded.length > maxChars
                ? '${decoded.substring(0, maxChars)}…'
                : decoded;
          }
        } finally {
          await raf.close();
        }
      }
    } catch (_) {
      snippet = null;
    }
    if (_textCache.length >= _maxEntries) {
      _textCache.remove(_textCache.keys.first);
    }
    _textCache[key] = snippet;
    return snippet;
  }

  static void clear() {
    _bytesCache.clear();
    _textCache.clear();
  }
}

class FileThumbnailWidget extends StatefulWidget {
  final ExplorerItem item;
  final FolderColorPalette palette;
  final double size;
  final double borderRadius;
  final bool fill;

  const FileThumbnailWidget({
    super.key,
    required this.item,
    required this.palette,
    this.size = 56,
    this.borderRadius = 14,
    this.fill = false,
  });

  @override
  State<FileThumbnailWidget> createState() => _FileThumbnailWidgetState();
}

class _FileThumbnailWidgetState extends State<FileThumbnailWidget> {
  Uint8List? _thumbBytes;
  String? _textSnippet;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    _loadIfNeeded();
  }

  @override
  void didUpdateWidget(covariant FileThumbnailWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.path != widget.item.path || oldWidget.fill != widget.fill) {
      _thumbBytes = null;
      _textSnippet = null;
      _requested = false;
      _loadIfNeeded();
    }
  }

  Future<void> _loadIfNeeded() async {
    if (_requested || widget.item.isDirectory) return;
    _requested = true;

    final item = widget.item;
    final ext = item.extension;
    final targetPx = widget.fill
        ? 420
        : (widget.size * 2.6).round().clamp(140, 380);

    if (item.category == FileCategory.video) {
      final bytes = await ThumbnailCache.loadBytes(item.path, 'video', maxSize: targetPx);
      if (mounted && bytes != null) setState(() => _thumbBytes = bytes);
    } else if (ext == 'pdf') {
      final bytes = await ThumbnailCache.loadBytes(item.path, 'pdf', maxSize: targetPx);
      if (mounted && bytes != null) setState(() => _thumbBytes = bytes);
    } else if (item.category == FileCategory.apk) {
      final bytes = await ThumbnailCache.loadBytes(item.path, 'apk', maxSize: targetPx);
      if (mounted && bytes != null) setState(() => _thumbBytes = bytes);
    } else if (isTextPreviewable(ext) && (widget.fill || widget.size >= 56)) {
      final txt = await ThumbnailCache.loadTextSnippet(
        item.path,
        maxChars: widget.fill ? 220 : 110,
      );
      if (mounted && txt != null) setState(() => _textSnippet = txt);
    }
  }

  Widget _wrapSize(Widget child) {
    if (widget.fill) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: SizedBox.expand(child: child),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: child,
      ),
    );
  }

  Widget _buildFallbackBox() {
    final isFolder = widget.item.isDirectory;
    final iconSize = widget.fill ? 46.0 : widget.size * 0.48;
    return _wrapSize(
      Container(
        decoration: BoxDecoration(
          gradient: isFolder || widget.fill ? widget.palette.gradient : null,
          color: isFolder || widget.fill ? null : widget.palette.primary.withAlpha(34),
        ),
        child: Center(
          child: Icon(
            iconForCategory(widget.item.category),
            color: isFolder || widget.fill ? Colors.white : widget.palette.primary,
            size: iconSize,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    if (item.isDirectory) return _buildFallbackBox();

    // 1. Настоящие фотографии (на весь фрейм)
    if (item.category == FileCategory.image) {
      final cachePx = widget.fill ? 480 : (widget.size * 2.8).round().clamp(128, 420);
      return _wrapSize(
        Image.file(
          File(item.path),
          fit: BoxFit.cover,
          cacheWidth: cachePx,
          errorBuilder: (_, __, ___) => _buildFallbackBox(),
        ),
      );
    }

    // 2. Живой стоп-кадр видео (на весь фрейм)
    if (item.category == FileCategory.video && _thumbBytes != null) {
      final badgeSize = widget.fill ? 44.0 : (widget.size * 0.44).clamp(22.0, 38.0);
      return _wrapSize(
        Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(_thumbBytes!, fit: BoxFit.cover),
            Container(color: Colors.black.withAlpha(48)),
            Center(
              child: Container(
                width: badgeSize,
                height: badgeSize,
                decoration: BoxDecoration(
                  color: Colors.black.withAlpha(155),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withAlpha(170), width: 1.5),
                ),
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: badgeSize * 0.66,
                ),
              ),
            ),
            if (widget.fill)
              Positioned(
                left: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(160),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'ВИДЕО',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    // 3. Первая страница PDF
    if (item.extension == 'pdf' && _thumbBytes != null) {
      return _wrapSize(
        Stack(
          fit: StackFit.expand,
          children: [
            Container(color: Colors.white),
            Image.memory(_thumbBytes!, fit: BoxFit.cover),
            Positioned(
              right: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: const Text(
                  'PDF',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // 4. Иконка приложения из APK
    if (item.category == FileCategory.apk && _thumbBytes != null) {
      return _wrapSize(
        Container(
          padding: EdgeInsets.all(widget.fill ? 18 : widget.size * 0.12),
          color: widget.palette.primary.withAlpha(28),
          child: Center(child: Image.memory(_thumbBytes!, fit: BoxFit.contain)),
        ),
      );
    }

    // 5. Мини-лист текста для текстовых файлов и заметок
    if (_textSnippet != null && (widget.fill || widget.size >= 56)) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return _wrapSize(
        Container(
          padding: EdgeInsets.all(widget.fill ? 10 : 5),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1F2636) : const Color(0xFFF1F5F9),
            border: Border.all(
              color: widget.palette.primary.withAlpha(70),
              width: 1,
            ),
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
          child: Stack(
            children: [
              Text(
                _textSnippet!,
                maxLines: widget.fill ? 7 : 5,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: widget.fill ? 9.5 : 7.5,
                  height: 1.25,
                  fontFamily: 'monospace',
                  color: isDark ? Colors.white70 : Colors.black87,
                ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: widget.palette.primary,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    item.extension.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 7.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return _buildFallbackBox();
  }
}

class TreemapTileWidget extends StatefulWidget {
  final TreemapRectItem rectItem;
  final VoidCallback onTap;

  const TreemapTileWidget({
    super.key,
    required this.rectItem,
    required this.onTap,
  });

  @override
  State<TreemapTileWidget> createState() => _TreemapTileWidgetState();
}

class _TreemapTileWidgetState extends State<TreemapTileWidget> {
  Uint8List? _videoBytes;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _maybeLoadVideoFrame();
  }

  @override
  void didUpdateWidget(covariant TreemapTileWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rectItem.node.path != widget.rectItem.node.path) {
      _videoBytes = null;
      _loaded = false;
      _maybeLoadVideoFrame();
    }
  }

  Future<void> _maybeLoadVideoFrame() async {
    if (_loaded) return;
    _loaded = true;
    final node = widget.rectItem.node;
    if (!node.isDirectory && node.category == FileCategory.video) {
      final bytes = await ThumbnailCache.loadBytes(node.path, 'video', maxSize: 360);
      if (mounted && bytes != null) {
        setState(() => _videoBytes = bytes);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.rectItem;
    final node = r.node;
    final isImage = !node.isDirectory && node.category == FileCategory.image;
    final isVideo = !node.isDirectory && node.category == FileCategory.video;
    final hasVisualPreview = isImage || (isVideo && _videoBytes != null);
    final showName = r.w >= 54 && r.h >= 34;
    final showMeta = r.w >= 64 && r.h >= 54;

    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(
              decoration: BoxDecoration(gradient: node.palette.gradient),
            ),
            if (isImage)
              Image.file(
                File(node.path),
                fit: BoxFit.cover,
                cacheWidth: 360,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              )
            else if (isVideo && _videoBytes != null)
              Image.memory(
                _videoBytes!,
                fit: BoxFit.cover,
              ),
            if (hasVisualPreview)
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withAlpha(75),
                      Colors.black.withAlpha(25),
                      Colors.black.withAlpha(190),
                    ],
                  ),
                ),
              ),
            if (isVideo && r.w >= 42 && r.h >= 42)
              Center(
                child: Container(
                  width: math.min(34.0, math.min(r.w, r.h) * 0.42),
                  height: math.min(34.0, math.min(r.w, r.h) * 0.42),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(155),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withAlpha(190), width: 1.2),
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: math.min(22.0, math.min(r.w, r.h) * 0.28),
                  ),
                ),
              ),
            if (showName)
              Padding(
                padding: const EdgeInsets.all(7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      node.name,
                      maxLines: r.h >= 84 ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                        shadows: [
                          Shadow(
                            color: Color(0xBB000000),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                    if (showMeta)
                      Text(
                        '${formatBytes(node.sizeBytes)} • ${r.percent.round()}%',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withAlpha(245),
                          fontWeight: FontWeight.w800,
                          fontSize: 10.5,
                          shadows: const [
                            Shadow(
                              color: Color(0xCC000000),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/* =========================================================================
   5. КОРНЕВОЕ ПРИЛОЖЕНИЕ И КРАСИВАЯ АНИМИРОВАННАЯ ЗАСТАВКА
   ========================================================================= */

class ProvodnikApp extends StatefulWidget {
  const ProvodnikApp({super.key});

  @override
  State<ProvodnikApp> createState() => _ProvodnikAppState();
}

class _ProvodnikAppState extends State<ProvodnikApp> {
  ThemeMode _themeMode = ThemeMode.system;
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    _loadSavedTheme();
  }

  Future<void> _loadSavedTheme() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      final file = File('$dir/provodnik_theme.txt');
      if (await file.exists()) {
        final v = (await file.readAsString()).trim();
        if (!mounted) return;
        setState(() {
          if (v == 'dark') _themeMode = ThemeMode.dark;
          if (v == 'light') _themeMode = ThemeMode.light;
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleTheme(bool currentlyDark) async {
    final next = currentlyDark ? ThemeMode.light : ThemeMode.dark;
    setState(() => _themeMode = next);
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir != null) {
        await File('$dir/provodnik_theme.txt')
            .writeAsString(next == ThemeMode.dark ? 'dark' : 'light');
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Проводник',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6366F1),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F7FC),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6366F1),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0D1117),
      ),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: _showSplash
            ? SplashScreen(
                onFinished: () {
                  if (mounted) setState(() => _showSplash = false);
                },
              )
            : ExplorerHomeScreen(onToggleTheme: _toggleTheme),
      ),
    );
  }
}

class SplashScreen extends StatefulWidget {
  final VoidCallback onFinished;
  const SplashScreen({super.key, required this.onFinished});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _progressAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1850),
    );
    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.72, end: 1.06).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 50,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.06, end: 1.0).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 50,
      ),
    ]).animate(_controller);

    _fadeAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
    );

    _progressAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.15, 0.95, curve: Curves.easeInOutCubic),
    );

    _controller.forward().whenComplete(() {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF4F46E5),
              Color(0xFF7C3AED),
              Color(0xFFDB2777),
              Color(0xFFF97316),
            ],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              // Декоративные светящиеся круги
              Positioned(
                top: -60,
                right: -50,
                child: Container(
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withAlpha(24),
                  ),
                ),
              ),
              Positioned(
                bottom: -80,
                left: -60,
                child: Container(
                  width: 260,
                  height: 260,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withAlpha(20),
                  ),
                ),
              ),
              Center(
                child: FadeTransition(
                  opacity: _fadeAnim,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ScaleTransition(
                        scale: _scaleAnim,
                        child: Container(
                          width: 112,
                          height: 112,
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(42),
                            borderRadius: BorderRadius.circular(34),
                            border: Border.all(
                              color: Colors.white.withAlpha(110),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withAlpha(55),
                                blurRadius: 30,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.folder_special_rounded,
                            color: Colors.white,
                            size: 62,
                          ),
                        ),
                      ),
                      const SizedBox(height: 26),
                      const Text(
                        'Проводник',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Яркая навигация • Умная очистка',
                        style: TextStyle(
                          color: Colors.white.withAlpha(220),
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 44),
                      AnimatedBuilder(
                        animation: _progressAnim,
                        builder: (context, _) {
                          return SizedBox(
                            width: 180,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: LinearProgressIndicator(
                                value: _progressAnim.value,
                                minHeight: 6,
                                backgroundColor: Colors.white.withAlpha(65),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/* =========================================================================
   6. ГЛАВНЫЙ ЭКРАН ПРОВОДНИКА
   ========================================================================= */

class ExplorerHomeScreen extends StatefulWidget {
  final Future<void> Function(bool currentlyDark) onToggleTheme;
  const ExplorerHomeScreen({super.key, required this.onToggleTheme});

  @override
  State<ExplorerHomeScreen> createState() => _ExplorerHomeScreenState();
}

class _ExplorerHomeScreenState extends State<ExplorerHomeScreen>
    with WidgetsBindingObserver {
  bool _hasPermission = false;
  bool _isLoading = true;
  bool _isScanning = false;

  List<StorageVolume> _volumes = [];
  StorageVolume? _activeVolume;
  String _currentPath = '/storage/emulated/0';
  List<ExplorerItem> _currentEntries = [];
  List<ExplorerItem> _indexedFiles = [];
  List<ExplorerItem> _cleanupCandidates = [];
  List<ExplorerItem> _recentDownloads = [];

  Map<String, String> _customFolderColors = {};

  int _tabIndex = 0; // 0 Обзор, 1 Файлы, 2 Загрузки, 3 Очистка, 4 Корзина
  FileCategory? _activeCategoryFilter;
  bool _isGridView = true;
  String _sortBy = 'name'; // 'name' | 'date' | 'size'
  String _searchQuery = '';
  String _searchTypeFilter = 'all';
  String _cleanupSubTab = 'smart'; // 'smart' | 'duplicates' | 'treemap'
  String _cleanupFilter = 'all'; // 'all' | 'unused' | 'junk' | 'apk' | 'large'
  final Set<String> _selectedCleanupPaths = {};
  int _totalFreedBytesSession = 0;
  int _scannedEntriesCount = 0;

  // Безопасная корзина с таймером (.ProvodnikTrash)
  List<TrashItem> _trashItems = [];
  int _trashRetentionDays = 14; // 7 | 14 | 30

  // Поиск 100% дубликатов SHA-256
  bool _isScanningDuplicates = false;
  String _duplicateScanProgress = '';
  List<DuplicateGroup> _duplicateGroups = [];
  final Set<String> _selectedDuplicatePaths = {};

  // Визуальная тепловая карта памяти (Treemap)
  String _treemapPath = '/storage/emulated/0';
  bool _isLoadingTreemap = false;
  List<TreemapNode> _treemapNodes = [];

  // Режим перемещения (один или несколько объектов)
  List<ExplorerItem> _pendingMoveItems = [];
  bool _isMoving = false;

  // Множественный выбор (мультивыбор) + ZIP «на лету»
  final Set<String> _selectedPaths = {};
  bool get _isSelectionMode => _selectedPaths.isNotEmpty;
  bool _isWorkingZip = false;

  // Цветные теги и «Избранное»
  List<FileTag> _tags = List<FileTag>.from(kDefaultTags);
  Map<String, List<String>> _fileTags = {};
  String? _activeTagFilterId;

  // Личный «Сейф» (.ProvodnikVault + .nomedia + PIN / отпечаток)
  String? _vaultPinHash;
  List<VaultItem> _vaultItems = [];
  bool _canUseBiometrics = false;

  // Встроенный аудио-миниплеер
  ExplorerItem? _audioItem;
  List<ExplorerItem> _audioPlaylist = [];
  bool _audioPlaying = false;
  int _audioPositionMs = 0;
  int _audioDurationMs = 0;
  Timer? _audioTimer;

  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initExplorer();
  }

  @override
  void dispose() {
    _audioTimer?.cancel();
    NativeBridge.audioStop();
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionAfterResume();
    }
  }

  Future<void> _checkPermissionAfterResume() async {
    final granted = await NativeBridge.hasStoragePermission();
    if (granted && !_hasPermission) {
      await _initExplorer();
    }
  }

  Future<void> _initExplorer() async {
    setState(() => _isLoading = true);
    await _loadCustomColors();
    await _loadTrashConfigAndIndex();
    await _loadTags();
    await _loadVaultMeta();
    _canUseBiometrics = await NativeBridge.canUseBiometrics();
    final granted = await NativeBridge.hasStoragePermission();
    if (!mounted) return;
    if (!granted) {
      setState(() {
        _hasPermission = false;
        _isLoading = false;
      });
      return;
    }
    setState(() => _hasPermission = true);
    await _purgeExpiredTrash(silent: true);
    await _loadAllData();
  }

  Future<void> _loadCustomColors() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      final file = File('$dir/folder_colors.json');
      if (await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map) {
          _customFolderColors = raw.map((k, v) => MapEntry(k.toString(), v.toString()));
        }
      }
    } catch (_) {}
  }

  Future<void> _saveCustomColors() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      await File('$dir/folder_colors.json')
          .writeAsString(jsonEncode(_customFolderColors));
    } catch (_) {}
  }

  Future<void> _loadAllData() async {
    final volumes = await NativeBridge.getStorageVolumes();
    if (!mounted) return;
    final activeVol = _activeVolume != null &&
            volumes.any((v) => v.path == _activeVolume!.path)
        ? volumes.firstWhere((v) => v.path == _activeVolume!.path)
        : volumes.first;

    final targetPath = Directory(_currentPath).existsSync()
        ? _currentPath
        : activeVol.path;

    final treemapTarget = Directory(_treemapPath).existsSync()
        ? _treemapPath
        : activeVol.path;

    setState(() {
      _volumes = volumes;
      _activeVolume = activeVol;
      _currentPath = targetPath;
      _treemapPath = treemapTarget;
      _isLoading = false;
    });

    await _loadDirectory(targetPath);
    await _scanAllVolumes(showFeedback: false);
    if (_tabIndex == 3 && _cleanupSubTab == 'treemap') {
      await _loadTreemapDirectory(_treemapPath);
    }
  }

  Future<void> _loadDirectory(String dirPath) async {
    final items = <ExplorerItem>[];
    try {
      final dir = Directory(dirPath);
      if (await dir.exists()) {
        await for (final entity in dir.list(followLinks: false)) {
          final name = entity.path.split('/').last;
          if (name.startsWith('.')) continue;
          try {
            final stat = await entity.stat();
            final isDir = stat.type == FileSystemEntityType.directory;
            final cat = detectCategory(name, isDir);
            items.add(ExplorerItem(
              path: entity.path,
              name: name,
              parentPath: dirPath,
              isDirectory: isDir,
              sizeBytes: isDir ? 0 : stat.size,
              modified: stat.modified,
              category: cat,
            ));
          } catch (_) {}
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _currentPath = dirPath;
      _currentEntries = items;
    });
  }

  Future<void> _scanAllVolumes({bool showFeedback = false}) async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _scannedEntriesCount = 0;
    });
    // Даём интерфейсу отрисовать индикатор сканирования до обхода файлов
    await Future<void>.delayed(const Duration(milliseconds: 24));

    final freshVolumes = await NativeBridge.getStorageVolumes();
    if (!mounted) return;
    if (freshVolumes.isNotEmpty) {
      setState(() => _volumes = freshVolumes);
    }

    await _purgeExpiredTrash(silent: true);

    final indexed = <ExplorerItem>[];
    final downloads = <ExplorerItem>[];
    final candidates = <ExplorerItem>[];
    final now = DateTime.now();
    int visited = 0;

    Future<void> walk(Directory dir, int depth, bool insideDownload) async {
      if (depth > 5 || indexed.length >= 6000) return;
      List<FileSystemEntity> entries;
      try {
        entries = await dir.list(followLinks: false).toList();
      } catch (_) {
        return;
      }

      for (final entity in entries) {
        visited++;
        if (visited % 60 == 0) {
          if (mounted) {
            setState(() => _scannedEntriesCount = visited);
          }
          await Future<void>.delayed(Duration.zero);
        }

        final name = entity.path.split('/').last;
        if (name.isEmpty || name.startsWith('.')) continue;

        final lowPath = entity.path.toLowerCase();
        if (lowPath.contains('/android/data') ||
            lowPath.contains('/android/obb') ||
            lowPath.contains('/android/media') ||
            lowPath.contains('/.provodniktrash') ||
            lowPath.contains('/.provodnikvault')) {
          continue;
        }

        try {
          final stat = await entity.stat();
          final isDir = stat.type == FileSystemEntityType.directory;
          final parent = entity.parent.path;
          final cat = detectCategory(name, isDir);
          final isDlFolder =
              insideDownload || name.toLowerCase() == 'download' || name.toLowerCase() == 'downloads';

          if (isDir) {
            if (depth <= 2) {
              indexed.add(ExplorerItem(
                path: entity.path,
                name: name,
                parentPath: parent,
                isDirectory: true,
                sizeBytes: 0,
                modified: stat.modified,
                category: FileCategory.folder,
              ));
            }
            await walk(Directory(entity.path), depth + 1, isDlFolder);
          } else {
            final daysOld = now.difference(stat.modified).inDays;
            String? cleanupReason;
            String? reasonLabel;

            if (cat == FileCategory.junk) {
              cleanupReason = 'junk';
              reasonLabel = 'Временный или лог-файл';
            } else if (cat == FileCategory.apk && daysOld >= 14) {
              cleanupReason = 'apk';
              reasonLabel = 'Установочный APK ($daysOld дн.)';
            } else if (daysOld >= 120 && stat.size >= 512 * 1024) {
              cleanupReason = 'unused';
              reasonLabel = 'Не изменялся $daysOld дн.';
            } else if (stat.size >= 100 * 1024 * 1024 && daysOld >= 45) {
              cleanupReason = 'large';
              reasonLabel = 'Крупный файл ($daysOld дн.)';
            }

            final item = ExplorerItem(
              path: entity.path,
              name: name,
              parentPath: parent,
              isDirectory: false,
              sizeBytes: stat.size,
              modified: stat.modified,
              category: cat,
              cleanupReason: cleanupReason,
              reasonLabel: reasonLabel,
              isDownload: isDlFolder,
            );
            indexed.add(item);
            if (isDlFolder) downloads.add(item);
            if (cleanupReason != null) candidates.add(item);
          }
        } catch (_) {}
      }
    }

    for (final vol in _volumes) {
      await walk(Directory(vol.path), 0, false);
    }

    downloads.sort((a, b) => b.modified.compareTo(a.modified));
    candidates.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));

    if (!mounted) return;
    final validPaths = candidates.map((e) => e.path).toSet();
    _selectedCleanupPaths.removeWhere((p) => !validPaths.contains(p));

    setState(() {
      _indexedFiles = indexed;
      _recentDownloads = downloads;
      _cleanupCandidates = candidates;
      _scannedEntriesCount = visited;
      _isScanning = false;
    });

    if (showFeedback) {
      final totalCandBytes = candidates.fold<int>(0, (s, f) => s + f.sizeBytes);
      if (candidates.isNotEmpty) {
        _showSnack(
          'Сканирование завершено • Найдено ${pluralize(candidates.length, 'файл', 'файла', 'файлов')} (${formatBytes(totalCandBytes)})',
          isSuccess: true,
        );
      } else {
        _showSnack('Сканирование завершено • Ненужных файлов не найдено', isSuccess: true);
      }
    }
  }

  FolderColorPalette _colorForItem(ExplorerItem item) {
    if (item.isDirectory && _customFolderColors.containsKey(item.path)) {
      return kPalette[_customFolderColors[item.path]!] ?? kPalette['indigo']!;
    }
    final key = defaultColorKeyForCategory(item.category, item.name);
    return kPalette[key] ?? kPalette['blue']!;
  }

  String _formatReadablePath(String path) {
    for (final v in _volumes) {
      if (path == v.path) return v.label;
      if (path.startsWith('${v.path}/')) {
        return '${v.label} / ${path.substring(v.path.length + 1).replaceAll('/', ' / ')}';
      }
    }
    return path;
  }

  void _showSnack(String text, {bool isError = false, bool isSuccess = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError
            ? const Color(0xFFE11D48)
            : isSuccess
                ? const Color(0xFF059669)
                : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  /* =========================================================================
     ДЕЙСТВИЯ С ФАЙЛАМИ: ОТКРЫТИЕ, ПОДЕЛИТЬСЯ, ПЕРЕМЕЩЕНИЕ, СОЗДАНИЕ, УДАЛЕНИЕ
     ========================================================================= */

  Future<void> _openItem(ExplorerItem item) async {
    if (item.isDirectory) {
      await _loadDirectory(item.path);
      return;
    }
    final ok = await NativeBridge.openFile(item.path);
    if (!ok) {
      _showSnack('Нет подходящего приложения для открытия этого файла', isError: true);
    }
  }

  void _jumpToFolder(String folderPath) {
    final matchingVol = _volumes.where((v) => folderPath.startsWith(v.path)).toList();
    setState(() {
      if (matchingVol.isNotEmpty) _activeVolume = matchingVol.first;
      _tabIndex = 1;
      _activeCategoryFilter = null;
      _activeTagFilterId = null;
      _selectedPaths.clear();
      _searchQuery = '';
      _searchController.clear();
    });
    _loadDirectory(folderPath);
  }

  Future<void> _shareItem(ExplorerItem item) async {
    if (item.isDirectory) {
      _showSnack('Можно поделиться только файлом', isError: true);
      return;
    }
    final ok = await NativeBridge.shareFile(item.path);
    if (!ok) {
      _showSnack('Не удалось открыть меню «Поделиться»', isError: true);
    }
  }

  void _startMoveItem(ExplorerItem item) {
    _startMoveItems([item]);
  }

  void _startMoveItems(List<ExplorerItem> items) {
    if (items.isEmpty) return;
    setState(() {
      _pendingMoveItems = List<ExplorerItem>.from(items);
      _selectedPaths.clear();
      _tabIndex = 1;
      _activeCategoryFilter = null;
      _activeTagFilterId = null;
      _searchQuery = '';
      _searchController.clear();
    });
    _loadDirectory(items.first.parentPath);
    _showSnack(
      items.length == 1
          ? 'Откройте нужную папку и нажмите «Переместить сюда»'
          : 'Перемещение ${pluralize(items.length, 'объекта', 'объектов', 'объектов')}: откройте папку назначения',
    );
  }

  void _cancelMoveItem() {
    if (_isMoving) return;
    setState(() => _pendingMoveItems = []);
  }

  String _resolveUniquePath(String destDirPath, String originalName, bool isDir) {
    String candidate = '$destDirPath/$originalName';
    if (FileSystemEntity.typeSync(candidate) == FileSystemEntityType.notFound) {
      return candidate;
    }
    final dot = isDir ? -1 : originalName.lastIndexOf('.');
    final base = dot > 0 ? originalName.substring(0, dot) : originalName;
    final ext = dot > 0 ? originalName.substring(dot) : '';
    int counter = 1;
    while (FileSystemEntity.typeSync(candidate) != FileSystemEntityType.notFound) {
      candidate = '$destDirPath/$base ($counter)$ext';
      counter++;
    }
    return candidate;
  }

  Future<void> _copyDirectoryRecursive(Directory src, Directory dst) async {
    if (!await dst.exists()) {
      await dst.create(recursive: true);
    }
    await for (final entity in src.list(followLinks: false)) {
      final name = entity.path.split('/').last;
      final nextPath = '${dst.path}/$name';
      if (entity is Directory) {
        await _copyDirectoryRecursive(entity, Directory(nextPath));
      } else if (entity is File) {
        await entity.copy(nextPath);
      }
    }
  }

  void _remapMetadataOnMove(String oldPath, String newPath, bool isDirectory) {
    if (isDirectory) {
      final updatedColors = <String, String>{};
      bool colorsChanged = false;
      _customFolderColors.forEach((k, v) {
        if (k == oldPath) {
          updatedColors[newPath] = v;
          colorsChanged = true;
        } else if (k.startsWith('$oldPath/')) {
          updatedColors[k.replaceFirst(oldPath, newPath)] = v;
          colorsChanged = true;
        } else {
          updatedColors[k] = v;
        }
      });
      if (colorsChanged) {
        _customFolderColors = updatedColors;
        _saveCustomColors();
      }
    }
    final updatedTags = <String, List<String>>{};
    bool tagsChanged = false;
    _fileTags.forEach((k, v) {
      if (k == oldPath) {
        updatedTags[newPath] = v;
        tagsChanged = true;
      } else if (isDirectory && k.startsWith('$oldPath/')) {
        updatedTags[k.replaceFirst(oldPath, newPath)] = v;
        tagsChanged = true;
      } else {
        updatedTags[k] = v;
      }
    });
    if (tagsChanged) {
      _fileTags = updatedTags;
      _saveTags();
    }
  }

  Future<void> _executeMoveToCurrentFolder() async {
    final items = List<ExplorerItem>.from(_pendingMoveItems);
    if (items.isEmpty || _isMoving) return;

    final destDir = _currentPath;
    if (items.length == 1) {
      final item = items.first;
      if (destDir == item.parentPath) {
        _showSnack('Объект уже находится в этой папке');
        return;
      }
      if (item.isDirectory &&
          (destDir == item.path || destDir.startsWith('${item.path}/'))) {
        _showSnack('Нельзя переместить папку саму в себя', isError: true);
        return;
      }
    }

    setState(() => _isMoving = true);
    int movedCount = 0;
    String lastMovedName = '';
    final scanNotifyPaths = <String>[];

    try {
      for (final item in items) {
        if (destDir == item.parentPath) continue;
        if (item.isDirectory &&
            (destDir == item.path || destDir.startsWith('${item.path}/'))) {
          continue;
        }
        String targetPath = '$destDir/${item.name}';
        if (FileSystemEntity.typeSync(targetPath) != FileSystemEntityType.notFound) {
          if (items.length == 1) {
            final uniquePath = _resolveUniquePath(destDir, item.name, item.isDirectory);
            final uniqueName = uniquePath.split('/').last;
            setState(() => _isMoving = false);
            final proceed = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Имя уже занято'),
                content: Text(
                  'В этой папке уже есть «${item.name}». Переместить с новым именем «$uniqueName»?',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Отмена'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Переместить'),
                  ),
                ],
              ),
            );
            if (proceed != true) return;
            setState(() => _isMoving = true);
            targetPath = uniquePath;
          } else {
            targetPath = _resolveUniquePath(destDir, item.name, item.isDirectory);
          }
        }

        if (item.isDirectory) {
          try {
            await Directory(item.path).rename(targetPath);
          } catch (_) {
            await _copyDirectoryRecursive(Directory(item.path), Directory(targetPath));
            await Directory(item.path).delete(recursive: true);
          }
        } else {
          try {
            await File(item.path).rename(targetPath);
          } catch (_) {
            await File(item.path).copy(targetPath);
            await File(item.path).delete();
          }
        }
        _remapMetadataOnMove(item.path, targetPath, item.isDirectory);
        scanNotifyPaths.add(item.path);
        scanNotifyPaths.add(targetPath);
        movedCount++;
        lastMovedName = targetPath.split('/').last;
      }

      if (!mounted) return;
      setState(() {
        _pendingMoveItems = [];
        _isMoving = false;
      });
      await NativeBridge.notifyMediaScanner(scanNotifyPaths);
      ThumbnailCache.clear();
      await _loadAllData();
      if (movedCount == 1) {
        _showSnack('Перемещено: $lastMovedName', isSuccess: true);
      } else if (movedCount > 1) {
        _showSnack(
          'Перемещено ${pluralize(movedCount, 'объект', 'объекта', 'объектов')}',
          isSuccess: true,
        );
      } else {
        _showSnack('Объекты уже находятся в этой папке');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isMoving = false);
      _showSnack('Не удалось переместить (проверьте права записи)', isError: true);
    }
  }

  /* =========================================================================
     МУЛЬТИВЫБОР + ZIP «НА ЛЕТУ»
     ========================================================================= */

  void _toggleSelectItem(ExplorerItem item) {
    setState(() {
      if (_selectedPaths.contains(item.path)) {
        _selectedPaths.remove(item.path);
      } else {
        _selectedPaths.add(item.path);
      }
    });
  }

  void _clearSelection() {
    if (_selectedPaths.isEmpty) return;
    setState(() => _selectedPaths.clear());
  }

  List<ExplorerItem> _resolveSelectedItems(List<ExplorerItem> visibleItems) {
    final byPath = <String, ExplorerItem>{};
    for (final e in visibleItems) {
      byPath[e.path] = e;
    }
    for (final e in _currentEntries) {
      byPath.putIfAbsent(e.path, () => e);
    }
    for (final e in _indexedFiles) {
      byPath.putIfAbsent(e.path, () => e);
    }
    return _selectedPaths
        .map((p) => byPath[p])
        .whereType<ExplorerItem>()
        .toList();
  }

  Future<void> _shareSelectedItems(List<ExplorerItem> selected) async {
    final files = selected.where((e) => !e.isDirectory).map((e) => e.path).toList();
    if (files.isEmpty) {
      _showSnack('Выберите хотя бы один файл (папки можно упаковать в ZIP)', isError: true);
      return;
    }
    final ok = await NativeBridge.shareMultipleFiles(files);
    if (!ok) {
      _showSnack('Не удалось открыть меню «Поделиться»', isError: true);
    }
  }

  Future<void> _deleteSelectedItems(List<ExplorerItem> selected) async {
    if (selected.isEmpty) return;
    final totalBytes = selected.fold<int>(0, (s, e) => s + e.sizeBytes);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить ${pluralize(selected.length, 'объект', 'объекта', 'объектов')}?'),
        content: Text(
          'Выбранные элементы (${formatBytes(totalBytes)}) будут перенесены в безопасную корзину (.ProvodnikTrash).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('В корзину'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    int moved = 0;
    for (final item in selected) {
      if (await _moveItemToTrash(item)) moved++;
    }
    setState(() => _selectedPaths.clear());
    ThumbnailCache.clear();
    await _loadAllData();
    _showSnack(
      'В корзине ${pluralize(moved, 'объект', 'объекта', 'объектов')}',
      isSuccess: true,
    );
  }

  Future<void> _zipSelectedItems(List<ExplorerItem> selected) async {
    if (selected.isEmpty || _isWorkingZip) return;
    final now = DateTime.now();
    final defName = selected.length == 1
        ? '${selected.first.name}.zip'
        : 'Архив_${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}.zip';
    final ctrl = TextEditingController(text: defName);
    final archiveName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Упаковать в ZIP'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Выбрано: ${pluralize(selected.length, 'элемент', 'элемента', 'элементов')}',
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Имя архива',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            icon: const Icon(Icons.folder_zip_rounded, size: 18),
            label: const Text('Создать ZIP'),
          ),
        ],
      ),
    );
    if (archiveName == null || archiveName.isEmpty) return;

    final safeName = archiveName.toLowerCase().endsWith('.zip')
        ? archiveName
        : '$archiveName.zip';
    final targetDir = (_tabIndex == 1 &&
            _activeCategoryFilter == null &&
            _activeTagFilterId == null &&
            _searchQuery.isEmpty)
        ? _currentPath
        : selected.first.parentPath;
    final outPath = _resolveUniquePath(targetDir, safeName, false);

    setState(() => _isWorkingZip = true);
    _showSnack('Упаковываем в ZIP...');
    final res = await NativeBridge.createZip(
      selected.map((e) => e.path).toList(),
      outPath,
    );
    if (!mounted) return;
    setState(() {
      _isWorkingZip = false;
      _selectedPaths.clear();
    });

    if (res['ok'] == true) {
      await _loadAllData();
      final outName = outPath.split('/').last;
      final outSize = (res['sizeBytes'] as num?)?.toInt() ?? 0;
      _showSnack('Создан архив $outName (${formatBytes(outSize)})', isSuccess: true);
    } else {
      _showSnack(
        (res['error'] as String?) ?? 'Ошибка при создании ZIP',
        isError: true,
      );
    }
  }

  Future<void> _showZipInspectorSheet(ExplorerItem zipItem) async {
    final entries = await NativeBridge.listZipEntries(zipItem.path);
    if (!mounted) return;
    bool extracting = false;
    final fileCount = entries.where((e) => !e.isDirectory).length;
    final totalUnpacked = entries.fold<int>(0, (s, e) => s + e.size);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.grey.withAlpha(90),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: kPalette['amber']!.gradient,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.folder_zip_rounded, color: Colors.white),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                zipItem.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                              Text(
                                '${pluralize(fileCount, 'файл', 'файла', 'файлов')} • Внутри ${formatBytes(totalUnpacked)} (архив ${formatBytes(zipItem.sizeBytes)})',
                                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(ctx).size.height * 0.45,
                      ),
                      child: entries.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Center(
                                child: Text(
                                  'Архив пуст или защищён паролем',
                                  style: TextStyle(color: Colors.grey.shade500),
                                ),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: entries.length,
                              separatorBuilder: (_, __) => const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final e = entries[i];
                                final parts = e.name
                                    .split('/')
                                    .where((s) => s.isNotEmpty)
                                    .toList();
                                final entryLeaf = parts.isNotEmpty ? parts.last : e.name;
                                final cat = detectCategory(
                                  entryLeaf,
                                  e.isDirectory,
                                );
                                final pal = kPalette[defaultColorKeyForCategory(cat, entryLeaf)]!;
                                return ListTile(
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                                  leading: Icon(
                                    e.isDirectory ? Icons.folder_rounded : iconForCategory(cat),
                                    color: pal.primary,
                                    size: 22,
                                  ),
                                  title: Text(
                                    e.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                  trailing: e.isDirectory
                                      ? const Text('Папка', style: TextStyle(fontSize: 11))
                                      : Text(
                                          formatBytes(e.size),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: extracting
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    _shareItem(zipItem);
                                  },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.share_rounded, size: 18),
                            label: const Text('Поделиться'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            onPressed: extracting || entries.isEmpty
                                ? null
                                : () async {
                                    setModalState(() => extracting = true);
                                    final folderBase = zipItem.name.toLowerCase().endsWith('.zip')
                                        ? zipItem.name.substring(0, zipItem.name.length - 4)
                                        : '${zipItem.name}_распаковано';
                                    final destDir = _resolveUniquePath(
                                      zipItem.parentPath,
                                      folderBase,
                                      true,
                                    );
                                    final res = await NativeBridge.extractZip(zipItem.path, destDir);
                                    if (!ctx.mounted) return;
                                    Navigator.pop(ctx);
                                    if (res['ok'] == true) {
                                      final count = (res['count'] as num?)?.toInt() ?? 0;
                                      await _loadAllData();
                                      _jumpToFolder(destDir);
                                      _showSnack(
                                        'Распаковано ${pluralize(count, 'файл', 'файла', 'файлов')}',
                                        isSuccess: true,
                                      );
                                    } else {
                                      _showSnack(
                                        (res['error'] as String?) ?? 'Ошибка распаковки',
                                        isError: true,
                                      );
                                    }
                                  },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFF59E0B),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: extracting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.unarchive_rounded, size: 19),
                            label: Text(
                              extracting ? 'Распаковка...' : 'Распаковать в 1 клик',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /* =========================================================================
     ЦВЕТНЫЕ ТЕГИ И «ИЗБРАННОЕ»
     ========================================================================= */

  Future<void> _loadTags() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      final f = File('$dir/provodnik_tags.json');
      if (!await f.exists()) return;
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is Map) {
        final rawTags = decoded['tags'];
        if (rawTags is List && rawTags.isNotEmpty) {
          final parsed = <FileTag>[];
          for (final item in rawTags) {
            if (item is Map) {
              final t = FileTag.fromJson(Map<String, dynamic>.from(item));
              if (t != null) parsed.add(t);
            }
          }
          if (parsed.isNotEmpty) _tags = parsed;
        }
        final rawMap = decoded['fileTags'];
        if (rawMap is Map) {
          final loaded = <String, List<String>>{};
          rawMap.forEach((k, v) {
            if (v is List) {
              final list = v.map((e) => e.toString()).toList();
              if (list.isNotEmpty) loaded[k.toString()] = list;
            }
          });
          _fileTags = loaded;
        }
      }
    } catch (_) {}
  }

  Future<void> _saveTags() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      await File('$dir/provodnik_tags.json').writeAsString(jsonEncode({
        'tags': _tags.map((t) => t.toJson()).toList(),
        'fileTags': _fileTags,
      }));
    } catch (_) {}
  }

  List<FileTag> _tagsForPath(String path) {
    final ids = _fileTags[path];
    if (ids == null || ids.isEmpty) return const [];
    return _tags.where((t) => ids.contains(t.id)).toList();
  }

  Future<void> _toggleTagForPath(String path, String tagId) async {
    final list = List<String>.from(_fileTags[path] ?? const []);
    if (list.contains(tagId)) {
      list.remove(tagId);
    } else {
      list.add(tagId);
    }
    if (list.isEmpty) {
      _fileTags.remove(path);
    } else {
      _fileTags[path] = list;
    }
    await _saveTags();
    if (mounted) setState(() {});
  }

  List<ExplorerItem> _itemsForTag(String tagId) {
    final matchedPaths = _fileTags.entries
        .where((e) => e.value.contains(tagId))
        .map((e) => e.key)
        .toList();
    final byIndexed = <String, ExplorerItem>{
      for (final e in _indexedFiles) e.path: e,
    };
    final result = <ExplorerItem>[];
    for (final p in matchedPaths) {
      final existing = byIndexed[p];
      if (existing != null) {
        result.add(existing);
      } else {
        final type = FileSystemEntity.typeSync(p);
        if (type == FileSystemEntityType.notFound) continue;
        try {
          final isDir = type == FileSystemEntityType.directory;
          final stat = isDir ? Directory(p).statSync() : File(p).statSync();
          final name = p.split('/').last;
          result.add(ExplorerItem(
            path: p,
            name: name,
            parentPath: File(p).parent.path,
            isDirectory: isDir,
            sizeBytes: isDir ? 0 : stat.size,
            modified: stat.modified,
            category: detectCategory(name, isDir),
          ));
        } catch (_) {}
      }
    }
    return _sortedItems(result);
  }

  Future<void> _showTagPickerSheet(ExplorerItem item) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final assigned = _fileTags[item.path] ?? const [];
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.grey.withAlpha(90),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    Text(
                      'Теги и Избранное',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ..._tags.map((tag) {
                          final active = assigned.contains(tag.id);
                          return FilterChip(
                            selected: active,
                            avatar: Icon(
                              tag.isFavorite ? Icons.star_rounded : Icons.label_rounded,
                              size: 16,
                              color: active ? Colors.white : tag.palette.primary,
                            ),
                            selectedColor: tag.palette.primary,
                            checkmarkColor: Colors.white,
                            label: Text(
                              tag.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: active ? Colors.white : null,
                              ),
                            ),
                            onSelected: (_) async {
                              await _toggleTagForPath(item.path, tag.id);
                              setModalState(() {});
                            },
                          );
                        }),
                        ActionChip(
                          avatar: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('Свой тег'),
                          onPressed: () async {
                            await _showCreateTagDialog();
                            setModalState(() {});
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('Готово'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showCreateTagDialog() async {
    final ctrl = TextEditingController();
    String colorKey = 'cyan';
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Новый цветной тег'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Например: Документы, Учёба...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: kPalette.values.map((p) {
                  final sel = p.key == colorKey;
                  return GestureDetector(
                    onTap: () => setDlgState(() => colorKey = p.key),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        gradient: p.gradient,
                        shape: BoxShape.circle,
                        border: sel ? Border.all(color: Colors.white, width: 2.5) : null,
                      ),
                      child: sel ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Создать'),
            ),
          ],
        ),
      ),
    );
    if (created != true) return;
    final raw = ctrl.text.trim();
    if (raw.isEmpty) return;
    final formatted = raw.startsWith('#') ? raw : '#$raw';
    final newTag = FileTag(
      id: 'tag_${DateTime.now().millisecondsSinceEpoch}',
      name: formatted,
      colorKey: colorKey,
    );
    setState(() => _tags.add(newTag));
    await _saveTags();
    _showSnack('Тег $formatted создан', isSuccess: true);
  }

  /* =========================================================================
     ЛИЧНЫЙ «СЕЙФ» (.ProvodnikVault + .nomedia + PIN / ОТПЕЧАТОК)
     ========================================================================= */

  String _hashPin(String pin) => PureDartSha256.hashString('provodnik_vault_v1::$pin');

  Future<void> _loadVaultMeta() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      final pinFile = File('$dir/provodnik_vault_pin.txt');
      if (await pinFile.exists()) {
        final v = (await pinFile.readAsString()).trim();
        if (v.length == 64) _vaultPinHash = v;
      }
      final idxFile = File('$dir/provodnik_vault_index.json');
      if (await idxFile.exists()) {
        final decoded = jsonDecode(await idxFile.readAsString());
        if (decoded is List) {
          final loaded = <VaultItem>[];
          for (final raw in decoded) {
            if (raw is Map) {
              final item = VaultItem.fromJson(Map<String, dynamic>.from(raw));
              if (item != null &&
                  FileSystemEntity.typeSync(item.vaultPath) != FileSystemEntityType.notFound) {
                loaded.add(item);
              }
            }
          }
          _vaultItems = loaded;
        }
      }
    } catch (_) {}
  }

  Future<void> _saveVaultIndex() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      await File('$dir/provodnik_vault_index.json').writeAsString(
        jsonEncode(_vaultItems.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _saveVaultPin(String pin) async {
    final hashed = _hashPin(pin);
    _vaultPinHash = hashed;
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir != null) {
        await File('$dir/provodnik_vault_pin.txt').writeAsString(hashed);
      }
    } catch (_) {}
  }

  Future<bool> _moveItemToVault(ExplorerItem item) async {
    if (item.isDirectory) {
      _showSnack('В Сейф можно помещать файлы (фото, PDF, видео, документы)', isError: true);
      return false;
    }
    if (_vaultPinHash == null) {
      final createdPin = await _showPinDialog(isSetup: true);
      if (createdPin == null) return false;
      await _saveVaultPin(createdPin);
    }
    try {
      final volRoot = _volumeRootForPath(item.path);
      final vaultDir = Directory('$volRoot/.ProvodnikVault');
      if (!await vaultDir.exists()) {
        await vaultDir.create(recursive: true);
      }
      final nomedia = File('${vaultDir.path}/.nomedia');
      if (!await nomedia.exists()) {
        await nomedia.writeAsString('');
      }
      final id = '${DateTime.now().microsecondsSinceEpoch}_${item.name.hashCode.abs()}';
      final destPath = '${vaultDir.path}/${id}_${item.name}';
      try {
        await File(item.path).rename(destPath);
      } catch (_) {
        await File(item.path).copy(destPath);
        await File(item.path).delete();
      }
      _vaultItems.insert(
        0,
        VaultItem(
          id: id,
          vaultPath: destPath,
          originalPath: item.path,
          originalParent: item.parentPath,
          name: item.name,
          sizeBytes: item.sizeBytes,
          movedAt: DateTime.now(),
          category: item.category,
        ),
      );
      await _saveVaultIndex();
      await NativeBridge.notifyMediaScanner([item.path]);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _moveSelectedToVault(List<ExplorerItem> selected) async {
    final files = selected.where((e) => !e.isDirectory).toList();
    if (files.isEmpty) {
      _showSnack('Выберите хотя бы один файл для переноса в Сейф', isError: true);
      return;
    }
    if (_vaultPinHash == null) {
      final createdPin = await _showPinDialog(isSetup: true);
      if (createdPin == null) return;
      await _saveVaultPin(createdPin);
    }
    int moved = 0;
    for (final f in files) {
      if (await _moveItemToVault(f)) moved++;
    }
    setState(() => _selectedPaths.clear());
    ThumbnailCache.clear();
    await _loadAllData();
    _showSnack(
      'Скрыто в Сейф: ${pluralize(moved, 'файл', 'файла', 'файлов')} (не видны в Галерее)',
      isSuccess: true,
    );
  }

  Future<bool> _restoreFromVault(VaultItem item) async {
    try {
      final parent = Directory(item.originalParent);
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }
      final targetPath = _resolveUniquePath(item.originalParent, item.name, false);
      try {
        await File(item.vaultPath).rename(targetPath);
      } catch (_) {
        await File(item.vaultPath).copy(targetPath);
        await File(item.vaultPath).delete();
      }
      _vaultItems.removeWhere((v) => v.id == item.id);
      await _saveVaultIndex();
      await NativeBridge.notifyMediaScanner([targetPath]);
      ThumbnailCache.clear();
      await _loadAllData();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _deleteFromVault(VaultItem item) async {
    try {
      final f = File(item.vaultPath);
      if (await f.exists()) await f.delete();
      _vaultItems.removeWhere((v) => v.id == item.id);
      await _saveVaultIndex();
      if (mounted) setState(() {});
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _showPinDialog({required bool isSetup}) async {
    String firstPin = '';
    String entered = '';
    bool confirming = false;
    String errorText = '';

    return showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final title = isSetup
                ? (confirming ? 'Повторите PIN-код' : 'Задайте PIN для Сейфа')
                : 'Введите PIN от Сейфа';

            void onDigit(String d) {
              if (entered.length >= 4) return;
              setDlgState(() {
                errorText = '';
                entered += d;
              });
              if (entered.length == 4) {
                if (isSetup) {
                  if (!confirming) {
                    firstPin = entered;
                    Future.delayed(const Duration(milliseconds: 140), () {
                      if (!ctx.mounted) return;
                      setDlgState(() {
                        confirming = true;
                        entered = '';
                      });
                    });
                  } else {
                    if (entered == firstPin) {
                      Navigator.pop(ctx, entered);
                    } else {
                      setDlgState(() {
                        errorText = 'PIN-коды не совпадают';
                        entered = '';
                        confirming = false;
                        firstPin = '';
                      });
                    }
                  }
                } else {
                  if (_hashPin(entered) == _vaultPinHash) {
                    Navigator.pop(ctx, entered);
                  } else {
                    setDlgState(() {
                      errorText = 'Неверный PIN-код';
                      entered = '';
                    });
                  }
                }
              }
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
              title: Column(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: kPalette['violet']!.gradient,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.lock_rounded, color: Colors.white, size: 24),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(4, (i) {
                      final filled = i < entered.length;
                      return Container(
                        width: 16,
                        height: 16,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled ? const Color(0xFF7C3AED) : Colors.grey.withAlpha(60),
                        ),
                      );
                    }),
                  ),
                  if (errorText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorText,
                      style: const TextStyle(
                        color: Color(0xFFE11D48),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  ...[
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9'],
                  ].map((row) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: row.map((d) {
                          return SizedBox(
                            width: 60,
                            height: 48,
                            child: FilledButton.tonal(
                              onPressed: () => onDigit(d),
                              style: FilledButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: Text(
                                d,
                                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    );
                  }),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      SizedBox(
                        width: 60,
                        height: 48,
                        child: (!isSetup && _canUseBiometrics)
                            ? IconButton.filledTonal(
                                onPressed: () async {
                                  final ok = await NativeBridge.authenticateBiometric();
                                  if (ok && ctx.mounted) Navigator.pop(ctx, 'BIOMETRIC_OK');
                                },
                                icon: const Icon(Icons.fingerprint_rounded),
                                tooltip: 'Отпечаток пальца',
                              )
                            : const SizedBox.shrink(),
                      ),
                      SizedBox(
                        width: 60,
                        height: 48,
                        child: FilledButton.tonal(
                          onPressed: () => onDigit('0'),
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            '0',
                            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 60,
                        height: 48,
                        child: IconButton.filledTonal(
                          onPressed: entered.isEmpty
                              ? null
                              : () => setDlgState(
                                    () => entered = entered.substring(0, entered.length - 1),
                                  ),
                          icon: const Icon(Icons.backspace_outlined, size: 20),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Отмена'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openVaultFlow() async {
    if (_vaultPinHash == null) {
      final newPin = await _showPinDialog(isSetup: true);
      if (newPin == null) return;
      await _saveVaultPin(newPin);
      if (!mounted) return;
      _showSnack('PIN-код для Сейфа установлен', isSuccess: true);
    } else {
      bool unlocked = false;
      if (_canUseBiometrics) {
        unlocked = await NativeBridge.authenticateBiometric(
          title: 'Личный Сейф',
          subtitle: 'Приложите палец или нажмите «Ввести PIN»',
        );
      }
      if (!unlocked) {
        if (!mounted) return;
        final res = await _showPinDialog(isSetup: false);
        if (res == null) return;
      }
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VaultScreen(
          items: _vaultItems,
          colorForItem: _colorForItem,
          onOpenPhoto: (item, all) => _openPhotoGallery(item, all, isVault: true),
          onPlayAudio: (item, all) => _playAudioItem(item, playlist: all),
          onEditText: _openTextEditor,
          onOpenExternal: _openItem,
          onRestore: (vItem) async {
            final ok = await _restoreFromVault(vItem);
            if (ok) {
              _showSnack('Возвращено в ${_formatReadablePath(vItem.originalParent)}', isSuccess: true);
            }
            return ok;
          },
          onDelete: (vItem) async {
            final ok = await _deleteFromVault(vItem);
            if (ok) _showSnack('Удалено из Сейфа: ${vItem.name}', isSuccess: true);
            return ok;
          },
          onChangePin: () async {
            final pin = await _showPinDialog(isSetup: true);
            if (pin != null) {
              await _saveVaultPin(pin);
              _showSnack('PIN-код Сейфа обновлён', isSuccess: true);
            }
          },
          getLatestItems: () => _vaultItems,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /* =========================================================================
     ВСТРОЕННЫЙ АУДИО-МИНИПЛЕЕР, СВАЙП-ГАЛЕРЕЯ ФОТО И РЕДАКТОР .TXT ЗАМЕТОК
     ========================================================================= */

  Future<void> _playAudioItem(
    ExplorerItem item, {
    List<ExplorerItem>? playlist,
  }) async {
    final res = await NativeBridge.audioPlay(item.path);
    if (res['ok'] != true) {
      _showSnack('Не удалось воспроизвести аудио', isError: true);
      return;
    }
    final tracks = (playlist ?? _currentEntries)
        .where((e) => !e.isDirectory && e.category == FileCategory.audio)
        .toList();
    if (!tracks.any((e) => e.path == item.path)) {
      tracks.insert(0, item);
    }
    final dur = (res['durationMs'] as num?)?.toInt() ?? 0;
    _audioTimer?.cancel();
    _audioTimer = Timer.periodic(const Duration(milliseconds: 450), (_) async {
      final st = await NativeBridge.audioStatus();
      if (!mounted) return;
      if (st['active'] != true) {
        _audioTimer?.cancel();
        setState(() {
          _audioPlaying = false;
        });
        return;
      }
      setState(() {
        _audioPlaying = st['isPlaying'] == true;
        _audioPositionMs = (st['positionMs'] as num?)?.toInt() ?? 0;
        _audioDurationMs = (st['durationMs'] as num?)?.toInt() ?? _audioDurationMs;
      });
    });
    if (!mounted) return;
    setState(() {
      _audioItem = item;
      _audioPlaylist = tracks;
      _audioPlaying = true;
      _audioPositionMs = 0;
      _audioDurationMs = dur;
    });
  }

  Future<void> _toggleAudioPlayPause() async {
    if (_audioItem == null) return;
    if (_audioPlaying) {
      await NativeBridge.audioPause();
      setState(() => _audioPlaying = false);
    } else {
      await NativeBridge.audioResume();
      setState(() => _audioPlaying = true);
    }
  }

  Future<void> _seekAudio(int ms) async {
    final clamped = ms.clamp(0, _audioDurationMs > 0 ? _audioDurationMs : 0);
    await NativeBridge.audioSeek(clamped);
    if (mounted) setState(() => _audioPositionMs = clamped);
  }

  Future<void> _stopAudio() async {
    _audioTimer?.cancel();
    await NativeBridge.audioStop();
    if (mounted) {
      setState(() {
        _audioItem = null;
        _audioPlaying = false;
        _audioPositionMs = 0;
        _audioDurationMs = 0;
      });
    }
  }

  Future<void> _playNextPrevAudio(int delta) async {
    if (_audioItem == null || _audioPlaylist.length < 2) return;
    final idx = _audioPlaylist.indexWhere((e) => e.path == _audioItem!.path);
    if (idx < 0) return;
    final nextIdx = (idx + delta + _audioPlaylist.length) % _audioPlaylist.length;
    await _playAudioItem(_audioPlaylist[nextIdx], playlist: _audioPlaylist);
  }

  Future<void> _openPhotoGallery(
    ExplorerItem initialItem,
    List<ExplorerItem> sourceList, {
    bool isVault = false,
  }) async {
    final photos = sourceList
        .where((e) => !e.isDirectory && e.category == FileCategory.image)
        .toList();
    if (!photos.any((e) => e.path == initialItem.path)) {
      photos.insert(0, initialItem);
    }
    final initialIndex = photos.indexWhere((e) => e.path == initialItem.path);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoGalleryScreen(
          photos: photos,
          initialIndex: initialIndex < 0 ? 0 : initialIndex,
          isVault: isVault,
          isFavorite: (p) => (_fileTags[p] ?? const []).contains('fav'),
          onToggleFavorite: (item) => _toggleTagForPath(item.path, 'fav'),
          onShare: _shareItem,
          onOpenExternal: _openItem,
          onMoveToVault: isVault
              ? null
              : (item) async {
                  final ok = await _moveItemToVault(item);
                  if (ok) {
                    ThumbnailCache.clear();
                    await _loadAllData();
                    _showSnack('Скрыто в Сейф: ${item.name}', isSuccess: true);
                  }
                  return ok;
                },
          onDelete: (item) async {
            if (isVault) return false;
            final ok = await _moveItemToTrash(item);
            if (ok) {
              ThumbnailCache.clear();
              await _loadAllData();
              if (_tabIndex == 3 && _cleanupSubTab == 'treemap') {
                await _loadTreemapDirectory(_treemapPath);
              }
              _showSnack('В корзине: ${item.name}', isSuccess: true);
            }
            return ok;
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openTextEditor(ExplorerItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TextNoteEditorScreen(
          item: item,
          onSaved: () async {
            ThumbnailCache.clear();
            await _loadAllData();
          },
        ),
      ),
    );
  }

  Future<void> _showCreateNoteSheet() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая текстовая заметка'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Например: Список_покупок.txt',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final safeName = name.contains('.') ? name : '$name.txt';
    final targetPath = _resolveUniquePath(_currentPath, safeName, false);
    try {
      final f = File(targetPath);
      await f.writeAsString('', encoding: utf8);
      await _loadDirectory(_currentPath);
      final stat = await f.stat();
      if (!mounted) return;
      await _openTextEditor(ExplorerItem(
        path: targetPath,
        name: targetPath.split('/').last,
        parentPath: _currentPath,
        isDirectory: false,
        sizeBytes: stat.size,
        modified: stat.modified,
        category: FileCategory.doc,
      ));
    } catch (_) {
      _showSnack('Не удалось создать заметку', isError: true);
    }
  }

  Future<void> _handlePrimaryTap(
    ExplorerItem item,
    List<ExplorerItem> contextItems,
  ) async {
    if (_isSelectionMode) {
      _toggleSelectItem(item);
      return;
    }
    if (item.isDirectory) {
      await _openItem(item);
      return;
    }
    if (item.category == FileCategory.image) {
      await _openPhotoGallery(item, contextItems);
      return;
    }
    if (item.category == FileCategory.audio) {
      await _playAudioItem(item, playlist: contextItems);
      return;
    }
    if (item.extension == 'zip') {
      await _showZipInspectorSheet(item);
      return;
    }
    if (isTextPreviewable(item.extension)) {
      await _openTextEditor(item);
      return;
    }
    await _showPreviewSheet(item);
  }

  Future<void> _showCreateFolderSheet() async {
    final nameCtrl = TextEditingController();
    String chosenColor = 'indigo';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withAlpha(90),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Новая цветная папка',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatReadablePath(_currentPath),
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Например: Работа, Фото, Важное...',
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Выберите цвет',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: kPalette.values.map((pal) {
                      final selected = pal.key == chosenColor;
                      return GestureDetector(
                        onTap: () => setModalState(() => chosenColor = pal.key),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            gradient: pal.gradient,
                            shape: BoxShape.circle,
                            border: selected
                                ? Border.all(color: Colors.white, width: 3)
                                : null,
                            boxShadow: selected
                                ? [
                                    BoxShadow(
                                      color: pal.primary.withAlpha(140),
                                      blurRadius: 10,
                                    ),
                                  ]
                                : null,
                          ),
                          child: selected
                              ? const Icon(Icons.check_rounded, color: Colors.white, size: 20)
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text('Отмена'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            if (name.isEmpty) return;
                            try {
                              final newPath = '$_currentPath/$name';
                              await Directory(newPath).create(recursive: true);
                              _customFolderColors[newPath] = chosenColor;
                              await _saveCustomColors();
                              if (ctx.mounted) Navigator.pop(ctx);
                              await _loadDirectory(_currentPath);
                              _showSnack('Папка «$name» создана', isSuccess: true);
                            } catch (_) {
                              _showSnack('Не удалось создать папку', isError: true);
                            }
                          },
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text('Создать'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showRenameDialog(ExplorerItem item) async {
    final ctrl = TextEditingController(text: item.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (newName == null || newName.isEmpty || newName == item.name) return;

    try {
      final newPath = '${item.parentPath}/$newName';
      if (item.isDirectory) {
        await Directory(item.path).rename(newPath);
        if (_customFolderColors.containsKey(item.path)) {
          _customFolderColors[newPath] = _customFolderColors.remove(item.path)!;
          await _saveCustomColors();
        }
      } else {
        await File(item.path).rename(newPath);
      }
      await _loadAllData();
      _showSnack('Переименовано в «$newName»', isSuccess: true);
    } catch (_) {
      _showSnack('Ошибка переименования', isError: true);
    }
  }

  Future<void> _showChangeColorSheet(ExplorerItem folder) async {
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Цвет папки «${folder.name}»',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: kPalette.values.map((pal) {
                  return ActionChip(
                    avatar: CircleAvatar(backgroundColor: pal.primary, radius: 10),
                    label: Text(pal.name),
                    onPressed: () async {
                      _customFolderColors[folder.path] = pal.key;
                      await _saveCustomColors();
                      if (ctx.mounted) Navigator.pop(ctx);
                      setState(() {});
                      _showSnack('Цвет папки изменён', isSuccess: true);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }

  /* =========================================================================
     БЕЗОПАСНАЯ КОРЗИНА С ТАЙМЕРОМ (.ProvodnikTrash + .nomedia)
     ========================================================================= */

  String _volumeRootForPath(String path) {
    final sorted = List<StorageVolume>.from(_volumes)
      ..sort((a, b) => b.path.length.compareTo(a.path.length));
    for (final v in sorted) {
      if (path == v.path || path.startsWith('${v.path}/')) {
        return v.path;
      }
    }
    return _volumes.isNotEmpty ? _volumes.first.path : '/storage/emulated/0';
  }

  Future<void> _loadTrashConfigAndIndex() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      final daysFile = File('$dir/provodnik_trash_days.txt');
      if (await daysFile.exists()) {
        final parsed = int.tryParse((await daysFile.readAsString()).trim());
        if (parsed != null && (parsed == 7 || parsed == 14 || parsed == 30)) {
          _trashRetentionDays = parsed;
        }
      }
      final idxFile = File('$dir/provodnik_trash_index.json');
      if (await idxFile.exists()) {
        final decoded = jsonDecode(await idxFile.readAsString());
        if (decoded is List) {
          final loaded = <TrashItem>[];
          for (final raw in decoded) {
            if (raw is Map) {
              final item = TrashItem.fromJson(Map<String, dynamic>.from(raw));
              if (item != null &&
                  FileSystemEntity.typeSync(item.trashPath) != FileSystemEntityType.notFound) {
                loaded.add(item);
              }
            }
          }
          _trashItems = loaded;
        }
      }
    } catch (_) {}
  }

  Future<void> _saveTrashIndex() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      await File('$dir/provodnik_trash_index.json').writeAsString(
        jsonEncode(_trashItems.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _setTrashRetentionDays(int days) async {
    if (days != 7 && days != 14 && days != 30) return;
    setState(() => _trashRetentionDays = days);
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir != null) {
        await File('$dir/provodnik_trash_days.txt').writeAsString('$days');
      }
    } catch (_) {}
    await _purgeExpiredTrash(silent: false);
  }

  Future<int> _computeEntitySize(String entityPath, bool isDir) async {
    if (!isDir) {
      try {
        return await File(entityPath).length();
      } catch (_) {
        return 0;
      }
    }
    int total = 0;
    try {
      await for (final entity in Directory(entityPath).list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  Future<bool> _moveItemToTrash(ExplorerItem item) async {
    try {
      final volRoot = _volumeRootForPath(item.path);
      final trashDir = Directory('$volRoot/.ProvodnikTrash');
      if (!await trashDir.exists()) {
        await trashDir.create(recursive: true);
      }
      // Создаём .nomedia, чтобы Галерея Android не видела удалённые фото и видео
      final nomedia = File('${trashDir.path}/.nomedia');
      if (!await nomedia.exists()) {
        await nomedia.writeAsString('');
      }

      final id = '${DateTime.now().microsecondsSinceEpoch}_${item.name.hashCode.abs()}';
      final destPath = '${trashDir.path}/${id}_${item.name}';
      final totalBytes = item.isDirectory
          ? await _computeEntitySize(item.path, true)
          : item.sizeBytes;

      if (item.isDirectory) {
        try {
          await Directory(item.path).rename(destPath);
        } catch (_) {
          await _copyDirectoryRecursive(Directory(item.path), Directory(destPath));
          await Directory(item.path).delete(recursive: true);
        }
      } else {
        try {
          await File(item.path).rename(destPath);
        } catch (_) {
          await File(item.path).copy(destPath);
          await File(item.path).delete();
        }
      }

      _trashItems.insert(
        0,
        TrashItem(
          id: id,
          trashPath: destPath,
          originalPath: item.path,
          originalParent: item.parentPath,
          name: item.name,
          isDirectory: item.isDirectory,
          sizeBytes: totalBytes,
          deletedAt: DateTime.now(),
          category: item.category,
        ),
      );
      await _saveTrashIndex();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _restoreTrashItem(TrashItem item) async {
    try {
      final parentDir = Directory(item.originalParent);
      if (!await parentDir.exists()) {
        await parentDir.create(recursive: true);
      }
      final targetPath = _resolveUniquePath(item.originalParent, item.name, item.isDirectory);
      if (item.isDirectory) {
        try {
          await Directory(item.trashPath).rename(targetPath);
        } catch (_) {
          await _copyDirectoryRecursive(Directory(item.trashPath), Directory(targetPath));
          await Directory(item.trashPath).delete(recursive: true);
        }
      } else {
        try {
          await File(item.trashPath).rename(targetPath);
        } catch (_) {
          await File(item.trashPath).copy(targetPath);
          await File(item.trashPath).delete();
        }
      }
      _trashItems.removeWhere((t) => t.id == item.id);
      await _saveTrashIndex();
      ThumbnailCache.clear();
      await _loadAllData();
      _showSnack('Восстановлено в ${_formatReadablePath(item.originalParent)}', isSuccess: true);
    } catch (_) {
      _showSnack('Не удалось восстановить файл', isError: true);
    }
  }

  Future<void> _deleteTrashItemPermanently(TrashItem item) async {
    try {
      if (item.isDirectory) {
        final d = Directory(item.trashPath);
        if (await d.exists()) await d.delete(recursive: true);
      } else {
        final f = File(item.trashPath);
        if (await f.exists()) await f.delete();
      }
      _trashItems.removeWhere((t) => t.id == item.id);
      await _saveTrashIndex();
      _totalFreedBytesSession += item.sizeBytes;
      await _loadAllData();
      _showSnack('Удалено навсегда: ${item.name}', isSuccess: true);
    } catch (_) {
      _showSnack('Не удалось удалить окончательно', isError: true);
    }
  }

  Future<void> _emptyTrash() async {
    if (_trashItems.isEmpty) return;
    final totalBytes = _trashItems.fold<int>(0, (s, e) => s + e.sizeBytes);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистить корзину?'),
        content: Text(
          '${pluralize(_trashItems.length, 'объект', 'объекта', 'объектов')} (${formatBytes(totalBytes)}) будут удалены безвозвратно.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Очистить навсегда'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    int removed = 0;
    for (final item in List<TrashItem>.from(_trashItems)) {
      try {
        if (item.isDirectory) {
          final d = Directory(item.trashPath);
          if (await d.exists()) await d.delete(recursive: true);
        } else {
          final f = File(item.trashPath);
          if (await f.exists()) await f.delete();
        }
        removed++;
      } catch (_) {}
    }
    _trashItems.clear();
    await _saveTrashIndex();
    _totalFreedBytesSession += totalBytes;
    await _loadAllData();
    _showSnack('Корзина очищена • Удалено $removed • Освобождено ${formatBytes(totalBytes)}', isSuccess: true);
  }

  Future<void> _purgeExpiredTrash({bool silent = true}) async {
    final expired = _trashItems.where((t) => t.isExpired(_trashRetentionDays)).toList();
    if (expired.isEmpty) return;
    int freed = 0;
    for (final item in expired) {
      try {
        if (item.isDirectory) {
          final d = Directory(item.trashPath);
          if (await d.exists()) await d.delete(recursive: true);
        } else {
          final f = File(item.trashPath);
          if (await f.exists()) await f.delete();
        }
        freed += item.sizeBytes;
      } catch (_) {}
      _trashItems.removeWhere((t) => t.id == item.id);
    }
    await _saveTrashIndex();
    if (mounted) setState(() {});
    if (!silent) {
      _showSnack('Автоочистка корзины: удалено ${expired.length} (${formatBytes(freed)})', isSuccess: true);
    }
  }

  /* =========================================================================
     ПОИСК 100% ДУБЛИКАТОВ ПО СОДЕРЖИМОМУ (SHA-256)
     ========================================================================= */

  Future<void> _scanDuplicates({bool showFeedback = true}) async {
    if (_isScanningDuplicates) return;
    setState(() {
      _isScanningDuplicates = true;
      _duplicateScanProgress = 'Группировка файлов по размеру...';
    });
    await Future<void>.delayed(const Duration(milliseconds: 24));

    if (_indexedFiles.isEmpty) {
      await _scanAllVolumes(showFeedback: false);
    }

    // Фаза 1: группируем по точному размеру файла (> 0 Б)
    final bySize = <int, List<ExplorerItem>>{};
    for (final f in _indexedFiles) {
      if (f.isDirectory || f.sizeBytes <= 0) continue;
      bySize.putIfAbsent(f.sizeBytes, () => []).add(f);
    }

    final candidates = <ExplorerItem>[];
    for (final list in bySize.values) {
      if (list.length >= 2) {
        candidates.addAll(list);
      }
    }

    // Фаза 2: вычисляем SHA-256 для всех кандидатов одинакового размера
    final byHash = <String, List<ExplorerItem>>{};
    int done = 0;
    for (final file in candidates) {
      if (!mounted) return;
      done++;
      if (done == 1 || done % 4 == 0 || done == candidates.length) {
        setState(() {
          _duplicateScanProgress = 'SHA-256: $done из ${candidates.length} файлов...';
        });
      }
      final hash = await NativeBridge.computeFileSha256(file.path);
      if (hash != null && hash.isNotEmpty) {
        byHash.putIfAbsent(hash, () => []).add(file);
      }
    }

    final groups = <DuplicateGroup>[];
    final preselected = <String>{};
    for (final entry in byHash.entries) {
      if (entry.value.length < 2) continue;
      final sorted = List<ExplorerItem>.from(entry.value)
        ..sort((a, b) {
          final cmp = a.modified.compareTo(b.modified);
          return cmp != 0 ? cmp : a.path.length.compareTo(b.path.length);
        });
      groups.add(DuplicateGroup(
        sha256: entry.key,
        sizeBytes: sorted.first.sizeBytes,
        items: sorted,
      ));
      // Выделяем все лишние копии, оставляя самый ранний оригинал
      for (int i = 1; i < sorted.length; i++) {
        preselected.add(sorted[i].path);
      }
    }

    groups.sort((a, b) => b.reclaimableBytes.compareTo(a.reclaimableBytes));

    if (!mounted) return;
    setState(() {
      _duplicateGroups = groups;
      _selectedDuplicatePaths
        ..clear()
        ..addAll(preselected);
      _duplicateScanProgress = '';
      _isScanningDuplicates = false;
    });

    if (showFeedback) {
      final totalReclaim = groups.fold<int>(0, (s, g) => s + g.reclaimableBytes);
      if (groups.isNotEmpty) {
        _showSnack(
          'Найдено ${pluralize(groups.length, 'группа', 'группы', 'групп')} дубликатов • Можно освободить ${formatBytes(totalReclaim)}',
          isSuccess: true,
        );
      } else {
        _showSnack('Полных дубликатов по SHA-256 не найдено', isSuccess: true);
      }
    }
  }

  Future<void> _deleteDuplicates({bool keepOneOriginal = false}) async {
    if (keepOneOriginal) {
      _selectedDuplicatePaths.clear();
      for (final g in _duplicateGroups) {
        for (int i = 1; i < g.items.length; i++) {
          _selectedDuplicatePaths.add(g.items[i].path);
        }
      }
    }
    final allDupItems = _duplicateGroups.expand((g) => g.items).toList();
    final targets = allDupItems.where((e) => _selectedDuplicatePaths.contains(e.path)).toList();
    if (targets.isEmpty) return;

    final totalBytes = targets.fold<int>(0, (s, e) => s + e.sizeBytes);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переместить копии в корзину?'),
        content: Text(
          '${pluralize(targets.length, 'дубликат', 'дубликата', 'дубликатов')} (${formatBytes(totalBytes)}) будут перенесены в безопасную корзину .ProvodnikTrash. Оригиналы останутся нетронутыми.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('В корзину'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    int moved = 0;
    for (final item in targets) {
      final ok = await _moveItemToTrash(item);
      if (ok) moved++;
    }
    _selectedDuplicatePaths.clear();
    ThumbnailCache.clear();
    await _loadAllData();
    await _scanDuplicates(showFeedback: false);
    _showSnack(
      'В корзину перенесено ${pluralize(moved, 'копия', 'копии', 'копий')} (${formatBytes(totalBytes)})',
      isSuccess: true,
    );
  }

  /* =========================================================================
     ВИЗУАЛЬНАЯ ТЕПЛОВАЯ КАРТА ПАМЯТИ (TREEMAP)
     ========================================================================= */

  Future<void> _loadTreemapDirectory(String dirPath) async {
    setState(() {
      _treemapPath = dirPath;
      _isLoadingTreemap = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 16));

    final nodes = <TreemapNode>[];
    final colorOrder = ['indigo', 'rose', 'emerald', 'amber', 'cyan', 'violet', 'orange', 'blue'];
    int colorIdx = 0;

    try {
      final dir = Directory(dirPath);
      if (await dir.exists()) {
        final entries = await dir.list(followLinks: false).toList();
        for (final entity in entries) {
          final name = entity.path.split('/').last;
          if (name.isEmpty || name.startsWith('.')) continue;
          final lowPath = entity.path.toLowerCase();
          if (lowPath.contains('/android/data') ||
              lowPath.contains('/android/obb') ||
              lowPath.contains('/.provodniktrash') ||
              lowPath.contains('/.provodnikvault')) {
            continue;
          }
          try {
            final stat = await entity.stat();
            final isDir = stat.type == FileSystemEntityType.directory;
            if (isDir) {
              int folderBytes = 0;
              int count = 0;
              int steps = 0;
              Future<void> calcDir(Directory sub, int depth) async {
                if (depth > 6) return;
                List<FileSystemEntity> children;
                try {
                  children = await sub.list(followLinks: false).toList();
                } catch (_) {
                  return;
                }
                for (final child in children) {
                  steps++;
                  if (steps % 90 == 0) await Future<void>.delayed(Duration.zero);
                  final cname = child.path.split('/').last;
                  if (cname.startsWith('.')) continue;
                  try {
                    final cs = await child.stat();
                    if (cs.type == FileSystemEntityType.directory) {
                      await calcDir(Directory(child.path), depth + 1);
                    } else {
                      folderBytes += cs.size;
                      count++;
                    }
                  } catch (_) {}
                }
              }

              await calcDir(Directory(entity.path), 0);
              if (folderBytes > 0) {
                final customKey = _customFolderColors[entity.path] ??
                    colorOrder[colorIdx % colorOrder.length];
                colorIdx++;
                nodes.add(TreemapNode(
                  path: entity.path,
                  name: name,
                  sizeBytes: folderBytes,
                  isDirectory: true,
                  category: FileCategory.folder,
                  palette: kPalette[customKey] ?? kPalette['indigo']!,
                  fileCount: count,
                ));
              }
            } else if (stat.size > 0) {
              final cat = detectCategory(name, false);
              final palKey = defaultColorKeyForCategory(cat, name);
              nodes.add(TreemapNode(
                path: entity.path,
                name: name,
                sizeBytes: stat.size,
                isDirectory: false,
                category: cat,
                palette: kPalette[palKey] ?? kPalette['blue']!,
              ));
            }
          } catch (_) {}
        }
      }
    } catch (_) {}

    nodes.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
    if (!mounted) return;
    setState(() {
      _treemapNodes = nodes;
      _isLoadingTreemap = false;
    });
  }

  Future<void> _confirmDeleteSingle(ExplorerItem item) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить ${item.isDirectory ? 'папку' : 'файл'}?'),
        content: Text(
          '«${item.name}» будет перенесён в безопасную корзину (.ProvodnikTrash) с автоочисткой через $_trashRetentionDays дн. Вы сможете вернуть его в исходную папку одним нажатием.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'permanent'),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFE11D48)),
            child: const Text('Навсегда'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            onPressed: () => Navigator.pop(ctx, 'trash'),
            child: const Text('В корзину'),
          ),
        ],
      ),
    );
    if (choice == null || choice == 'cancel') return;

    if (choice == 'trash') {
      final ok = await _moveItemToTrash(item);
      if (ok) {
        _selectedCleanupPaths.remove(item.path);
        _selectedPaths.remove(item.path);
        await _loadAllData();
        if (_tabIndex == 3 && _cleanupSubTab == 'treemap') {
          await _loadTreemapDirectory(_treemapPath);
        }
        _showSnack('В корзине: ${item.name}', isSuccess: true);
      } else {
        _showSnack('Не удалось перенести в корзину', isError: true);
      }
      return;
    }

    try {
      if (item.isDirectory) {
        await Directory(item.path).delete(recursive: true);
      } else {
        await File(item.path).delete();
      }
      _selectedCleanupPaths.remove(item.path);
      _selectedPaths.remove(item.path);
      await NativeBridge.notifyMediaScanner([item.path]);
      await _loadAllData();
      if (_tabIndex == 3 && _cleanupSubTab == 'treemap') {
        await _loadTreemapDirectory(_treemapPath);
      }
      _showSnack('Удалено навсегда: ${item.name}', isSuccess: true);
    } catch (_) {
      _showSnack('Не удалось удалить объект', isError: true);
    }
  }

  Future<void> _showItemMenu(ExplorerItem item) async {
    final pal = _colorForItem(item);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final maxH = MediaQuery.of(ctx).size.height * 0.88;
        Widget actionTile({
          required IconData icon,
          required Color color,
          required String title,
          required VoidCallback onTap,
          bool isDestructive = false,
        }) {
          return ListTile(
            dense: true,
            visualDensity: const VisualDensity(vertical: -2),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            leading: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withAlpha(26),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 19),
            ),
            title: Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: isDestructive ? FontWeight.w800 : FontWeight.w600,
                color: isDestructive ? color : null,
              ),
            ),
            onTap: onTap,
          );
        }

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: Colors.grey.withAlpha(90),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  Row(
                    children: [
                      FileThumbnailWidget(item: item, palette: pal, size: 42, borderRadius: 12),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}',
                              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  if (!item.isDirectory && item.category == FileCategory.image)
                    actionTile(
                      icon: Icons.photo_library_rounded,
                      color: const Color(0xFFEC4899),
                      title: 'Открыть в галерее',
                      onTap: () {
                        Navigator.pop(ctx);
                        _openPhotoGallery(item, _currentEntries);
                      },
                    ),
                  if (!item.isDirectory && item.category == FileCategory.audio)
                    actionTile(
                      icon: Icons.play_circle_filled_rounded,
                      color: const Color(0xFF14B8A6),
                      title: 'Слушать в мини-плеере',
                      onTap: () {
                        Navigator.pop(ctx);
                        _playAudioItem(item, playlist: _currentEntries);
                      },
                    ),
                  if (!item.isDirectory && item.extension == 'zip')
                    actionTile(
                      icon: Icons.folder_zip_rounded,
                      color: const Color(0xFFF59E0B),
                      title: 'Содержимое ZIP-архива',
                      onTap: () {
                        Navigator.pop(ctx);
                        _showZipInspectorSheet(item);
                      },
                    ),
                  if (!item.isDirectory && isTextPreviewable(item.extension))
                    actionTile(
                      icon: Icons.edit_note_rounded,
                      color: const Color(0xFF0EA5E9),
                      title: 'Редактировать заметку',
                      onTap: () {
                        Navigator.pop(ctx);
                        _openTextEditor(item);
                      },
                    ),
                  if (!item.isDirectory)
                    actionTile(
                      icon: Icons.visibility_rounded,
                      color: const Color(0xFF6366F1),
                      title: 'Предпросмотр и свойства',
                      onTap: () {
                        Navigator.pop(ctx);
                        _showPreviewSheet(item);
                      },
                    ),
                  actionTile(
                    icon: Icons.open_in_new_rounded,
                    color: const Color(0xFF8B5CF6),
                    title: item.isDirectory ? 'Открыть папку' : 'Открыть внешним приложением',
                    onTap: () {
                      Navigator.pop(ctx);
                      _openItem(item);
                    },
                  ),
                  actionTile(
                    icon: Icons.checklist_rounded,
                    color: const Color(0xFF06B6D4),
                    title: _selectedPaths.contains(item.path)
                        ? 'Снять выделение'
                        : 'Выбрать несколько',
                    onTap: () {
                      Navigator.pop(ctx);
                      _toggleSelectItem(item);
                    },
                  ),
                  actionTile(
                    icon: Icons.label_rounded,
                    color: const Color(0xFFF59E0B),
                    title: 'Теги и Избранное',
                    onTap: () {
                      Navigator.pop(ctx);
                      _showTagPickerSheet(item);
                    },
                  ),
                  if (!item.isDirectory)
                    actionTile(
                      icon: Icons.lock_rounded,
                      color: const Color(0xFF7C3AED),
                      title: 'Убрать в Личный Сейф',
                      onTap: () async {
                        Navigator.pop(ctx);
                        final ok = await _moveItemToVault(item);
                        if (ok) {
                          ThumbnailCache.clear();
                          await _loadAllData();
                          _showSnack('Скрыто в Сейф: ${item.name}', isSuccess: true);
                        }
                      },
                    ),
                  if (item.isDirectory)
                    actionTile(
                      icon: Icons.palette_rounded,
                      color: const Color(0xFF9333EA),
                      title: 'Сменить цвет папки',
                      onTap: () {
                        Navigator.pop(ctx);
                        _showChangeColorSheet(item);
                      },
                    )
                  else
                    actionTile(
                      icon: Icons.folder_open_rounded,
                      color: const Color(0xFF06B6D4),
                      title: 'Показать в папке',
                      onTap: () {
                        Navigator.pop(ctx);
                        _jumpToFolder(item.parentPath);
                      },
                    ),
                  if (!item.isDirectory)
                    actionTile(
                      icon: Icons.share_rounded,
                      color: const Color(0xFF10B981),
                      title: 'Поделиться',
                      onTap: () {
                        Navigator.pop(ctx);
                        _shareItem(item);
                      },
                    ),
                  actionTile(
                    icon: Icons.folder_zip_outlined,
                    color: const Color(0xFFD97706),
                    title: 'Упаковать в ZIP',
                    onTap: () {
                      Navigator.pop(ctx);
                      _zipSelectedItems([item]);
                    },
                  ),
                  actionTile(
                    icon: Icons.drive_file_move_rounded,
                    color: const Color(0xFF3B82F6),
                    title: 'Переместить',
                    onTap: () {
                      Navigator.pop(ctx);
                      _startMoveItem(item);
                    },
                  ),
                  actionTile(
                    icon: Icons.drive_file_rename_outline_rounded,
                    color: const Color(0xFFF59E0B),
                    title: 'Переименовать',
                    onTap: () {
                      Navigator.pop(ctx);
                      _showRenameDialog(item);
                    },
                  ),
                  const Divider(height: 10),
                  actionTile(
                    icon: Icons.delete_outline_rounded,
                    color: const Color(0xFFE11D48),
                    title: 'Удалить в корзину',
                    isDestructive: true,
                    onTap: () {
                      Navigator.pop(ctx);
                      _confirmDeleteSingle(item);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /* =========================================================================
     УВЕЛИЧЕННЫЙ ПРЕДПРОСМОТР ФАЙЛА ВНУТРИ ПРИЛОЖЕНИЯ
     ========================================================================= */

  Future<void> _showPreviewSheet(ExplorerItem item, {bool fromCleanup = false}) async {
    final pal = _colorForItem(item);
    Uint8List? largeThumb;
    String? largeText;

    if (item.category == FileCategory.video) {
      largeThumb = await ThumbnailCache.loadBytes(item.path, 'video', maxSize: 640);
    } else if (item.extension == 'pdf') {
      largeThumb = await ThumbnailCache.loadBytes(item.path, 'pdf', maxSize: 640);
    } else if (item.category == FileCategory.apk) {
      largeThumb = await ThumbnailCache.loadBytes(item.path, 'apk', maxSize: 256);
    } else if (isTextPreviewable(item.extension)) {
      largeText = await ThumbnailCache.loadTextSnippet(item.path, maxChars: 1400);
    }

    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final isMarked = _selectedCleanupPaths.contains(item.path);

            Widget previewBox;
            if (item.category == FileCategory.image) {
              previewBox = ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: Image.file(
                    File(item.path),
                    width: double.infinity,
                    fit: BoxFit.contain,
                    cacheWidth: 900,
                    errorBuilder: (_, __, ___) => const SizedBox(
                      height: 120,
                      child: Center(child: Icon(Icons.broken_image_rounded, size: 48)),
                    ),
                  ),
                ),
              );
            } else if (item.category == FileCategory.video && largeThumb != null) {
              previewBox = ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Image.memory(
                      largeThumb,
                      width: double.infinity,
                      height: 220,
                      fit: BoxFit.cover,
                    ),
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: Colors.black.withAlpha(140),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                    ),
                  ],
                ),
              );
            } else if (item.extension == 'pdf' && largeThumb != null) {
              previewBox = ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  color: Colors.white,
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: Image.memory(largeThumb, fit: BoxFit.contain),
                ),
              );
            } else if (item.category == FileCategory.apk && largeThumb != null) {
              previewBox = Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 22),
                decoration: BoxDecoration(
                  color: pal.primary.withAlpha(24),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    Image.memory(largeThumb, width: 78, height: 78),
                    const SizedBox(height: 8),
                    const Text(
                      'Установочный пакет Android (APK)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ],
                ),
              );
            } else if (largeText != null) {
              previewBox = Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 210),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1A202E) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    largeText,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4),
                  ),
                ),
              );
            } else {
              previewBox = Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 28),
                decoration: BoxDecoration(
                  color: pal.primary.withAlpha(24),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  children: [
                    Icon(iconForCategory(item.category), color: pal.primary, size: 54),
                    const SizedBox(height: 8),
                    Text(
                      labelForCategory(item.category),
                      style: TextStyle(color: pal.primary, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              );
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withAlpha(90),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)} • ${_formatReadablePath(item.parentPath)}',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                    ),
                    if (item.reasonLabel != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF43F5E).withAlpha(28),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          item.reasonLabel!,
                          style: const TextStyle(
                            color: Color(0xFFE11D48),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    previewBox,
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        if (fromCleanup) ...[
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                setState(() {
                                  if (isMarked) {
                                    _selectedCleanupPaths.remove(item.path);
                                  } else {
                                    _selectedCleanupPaths.add(item.path);
                                  }
                                });
                                setModalState(() {});
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: isMarked
                                    ? const Color(0xFF475569)
                                    : const Color(0xFFE11D48),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: Icon(
                                isMarked ? Icons.remove_done_rounded : Icons.check_circle_outline_rounded,
                                size: 18,
                              ),
                              label: Text(isMarked ? 'Снять отметку' : 'На удаление'),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (item.category == FileCategory.image) ...[
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _openPhotoGallery(item, [item]);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF6366F1),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(Icons.fullscreen_rounded, size: 18),
                              label: const Text('Во весь экран'),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ] else if (item.category == FileCategory.audio) ...[
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _playAudioItem(item);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF14B8A6),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded, size: 18),
                              label: const Text('Слушать'),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ] else if (item.extension == 'zip') ...[
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _showZipInspectorSheet(item);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFF59E0B),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(Icons.folder_zip_rounded, size: 18),
                              label: const Text('Содержимое ZIP'),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ] else if (isTextPreviewable(item.extension)) ...[
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _openTextEditor(item);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0EA5E9),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(Icons.edit_note_rounded, size: 18),
                              label: const Text('Редактировать'),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: FilledButton.tonalIcon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _openItem(item);
                            },
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.open_in_new_rounded, size: 18),
                            label: const Text('Открыть'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _shareItem(item);
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.share_rounded, size: 17, color: Color(0xFF10B981)),
                            label: const Text('Поделиться', style: TextStyle(fontSize: 12.5)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _startMoveItem(item);
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.drive_file_move_rounded, size: 17, color: Color(0xFF3B82F6)),
                            label: const Text('Переместить', style: TextStyle(fontSize: 12.5)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _showTagPickerSheet(item);
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.label_rounded, size: 17, color: Color(0xFFF59E0B)),
                            label: const Text('Теги', style: TextStyle(fontSize: 12.5)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              final ok = await _moveItemToVault(item);
                              if (ok) {
                                ThumbnailCache.clear();
                                await _loadAllData();
                                if (_tabIndex == 3 && _cleanupSubTab == 'treemap') {
                                  await _loadTreemapDirectory(_treemapPath);
                                }
                                _showSnack('Скрыто в Сейф: ${item.name}', isSuccess: true);
                              }
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.lock_rounded, size: 17, color: Color(0xFF7C3AED)),
                            label: const Text('В Сейф', style: TextStyle(fontSize: 12.5)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _confirmDeleteSingle(item);
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFE11D48),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.delete_outline_rounded, size: 17),
                            label: const Text('Удалить', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  /* =========================================================================
     ПОДТВЕРЖДЕНИЕ УМНОЙ ОЧИСТКИ ПОЛЬЗОВАТЕЛЕМ
     ========================================================================= */

  Future<void> _showCleanupConfirmSheet() async {
    final selectedItems = _cleanupCandidates
        .where((e) => _selectedCleanupPaths.contains(e.path))
        .toList();
    if (selectedItems.isEmpty) return;

    final totalBytes = selectedItems.fold<int>(0, (s, e) => s + e.sizeBytes);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.grey.withAlpha(90),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF43F5E).withAlpha(30),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.delete_sweep_rounded,
                        color: Color(0xFFE11D48),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Подтвердите очистку',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            'Освободится ${formatBytes(totalBytes)} (${pluralize(selectedItems.length, 'файл', 'файла', 'файлов')})',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: selectedItems.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final item = selectedItems[idx];
                      final pal = _colorForItem(item);
                      return Row(
                        children: [
                          FileThumbnailWidget(
                            item: item,
                            palette: pal,
                            size: 44,
                            borderRadius: 12,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  item.reasonLabel ?? '',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFFE11D48),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            formatBytes(item.sizeBytes),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text('Отмена'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE11D48),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text(
                          'Подтвердить удаление',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (confirmed != true) return;

    int movedCount = 0;
    int freedBytes = 0;
    for (final item in selectedItems) {
      final ok = await _moveItemToTrash(item);
      if (ok) {
        movedCount++;
        freedBytes += item.sizeBytes;
      }
    }

    _selectedCleanupPaths.clear();
    _totalFreedBytesSession += freedBytes;
    ThumbnailCache.clear();
    await _loadAllData();

    _showSnack(
      'В корзине ${pluralize(movedCount, 'файл', 'файла', 'файлов')} • ${formatBytes(freedBytes)} (автоочистка $_trashRetentionDays дн.)',
      isSuccess: true,
    );
  }

  /* =========================================================================
     UI: ШАПКА, БАННЕР ПЕРЕМЕЩЕНИЯ, ПРАВА ДОСТУПА
     ========================================================================= */

  Widget _buildHeader(bool isDark) {
    final totalFreeBytes = _volumes.fold<int>(0, (s, v) => s + v.freeBytes);
    final totalCapacityBytes = _volumes.fold<int>(0, (s, v) => s + v.totalBytes);
    final hasSd = _volumes.any((v) => v.isRemovable);
    final subtitle = totalCapacityBytes > 0
        ? hasSd
            ? 'Свободно ${formatGb(totalFreeBytes)} из ${formatGb(totalCapacityBytes)} (Память + SD)'
            : 'Свободно ${formatGb(totalFreeBytes)} из ${formatGb(totalCapacityBytes)}'
        : 'Умный файловый менеджер';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0D1117) : const Color(0xFFF5F7FC),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF6366F1), Color(0xFFEC4899)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF6366F1).withAlpha(80),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.folder_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Проводник',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                    ),
                  ],
                ),
              ),
              if (_isScanning)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2),
                  ),
                ),
              IconButton.filledTonal(
                onPressed: () => widget.onToggleTheme(isDark),
                icon: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  size: 20,
                ),
                tooltip: 'Сменить тему',
              ),
            ],
          ),
          if (_hasPermission) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v.trim()),
              decoration: InputDecoration(
                hintText: 'Поиск файлов и папок...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _searchQuery = '';
                            _searchTypeFilter = 'all';
                          });
                        },
                      )
                    : null,
                filled: true,
                fillColor: isDark ? const Color(0xFF161B26) : Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMoveBanner(bool isDark) {
    final items = _pendingMoveItems;
    final first = items.first;
    final isSingle = items.length == 1;
    final pal = _colorForItem(first);
    final inBrowser = _tabIndex == 1 &&
        _activeCategoryFilter == null &&
        _activeTagFilterId == null &&
        _searchQuery.isEmpty;
    final allSameFolder =
        inBrowser && items.every((it) => _currentPath == it.parentPath);
    final anyIntoSelf = inBrowser &&
        items.any((it) =>
            it.isDirectory &&
            (_currentPath == it.path || _currentPath.startsWith('${it.path}/')));
    final canDropHere = inBrowser && !allSameFolder && !anyIntoSelf && !_isMoving;

    String buttonLabel;
    if (_isMoving) {
      buttonLabel = 'Перенос...';
    } else if (!inBrowser) {
      buttonLabel = 'К папкам';
    } else if (allSameFolder) {
      buttonLabel = 'Уже здесь';
    } else if (anyIntoSelf) {
      buttonLabel = 'Нельзя сюда';
    } else {
      buttonLabel = isSingle ? 'Переместить сюда' : 'Сюда (${items.length})';
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B2333) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF3B82F6).withAlpha(150),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3B82F6).withAlpha(40),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              FileThumbnailWidget(
                item: first,
                palette: pal,
                size: 40,
                borderRadius: 11,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSingle
                          ? 'Перемещение: ${first.name}'
                          : 'Перемещение: ${pluralize(items.length, 'объект', 'объекта', 'объектов')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      inBrowser
                          ? 'Куда: ${_formatReadablePath(_currentPath)}'
                          : 'Перейдите во вкладку «Файлы» и откройте папку',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _isMoving ? null : _cancelMoveItem,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isMoving ? null : _cancelMoveItem,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Отмена'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _isMoving
                      ? null
                      : !inBrowser
                          ? () {
                              setState(() {
                                _tabIndex = 1;
                                _activeCategoryFilter = null;
                                _activeTagFilterId = null;
                                _searchQuery = '';
                                _searchController.clear();
                              });
                            }
                          : canDropHere
                              ? _executeMoveToCurrentFolder
                              : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF3B82F6),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _isMoving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          inBrowser
                              ? Icons.drive_file_move_rounded
                              : Icons.folder_open_rounded,
                          size: 18,
                        ),
                  label: Text(
                    buttonLabel,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionRequestView(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF6366F1), Color(0xFFEC4899)],
                ),
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Icon(
                Icons.folder_open_rounded,
                color: Colors.white,
                size: 46,
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              'Нужен доступ к файлам',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 10),
            Text(
              'Чтобы проводник мог показывать ваши папки, искать загрузки и очищать ненужные файлы, разрешите доступ ко всем файлам на устройстве.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: Colors.grey.shade500, height: 1.45),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () async {
                await NativeBridge.requestStoragePermission();
              },
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              icon: const Icon(Icons.lock_open_rounded),
              label: const Text(
                'Разрешить доступ',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _initExplorer,
              child: const Text('Я уже разрешил — обновить'),
            ),
          ],
        ),
      ),
    );
  }

  /* =========================================================================
     ВКЛАДКИ: 0 ОБЗОР, 1 ФАЙЛЫ, 2 ЗАГРУЗКИ, 3 ОЧИСТКА, + ПОИСК
     ========================================================================= */

  Widget _buildActiveTab(bool isDark) {
    switch (_tabIndex) {
      case 0:
        return _buildOverviewTab(isDark);
      case 1:
        return _buildFilesTab(isDark);
      case 2:
        return _buildDownloadsTab(isDark);
      case 3:
        return _buildCleanupTab(isDark);
      case 4:
        return _buildTrashTab(isDark);
      default:
        return _buildOverviewTab(isDark);
    }
  }

  Widget _buildOverviewTab(bool isDark) {
    final cardColor = isDark ? const Color(0xFF161B26) : Colors.white;
    final cleanupBytes =
        _cleanupCandidates.fold<int>(0, (sum, e) => sum + e.sizeBytes);

    final cats = [
      (FileCategory.image, 'Фото', 'rose'),
      (FileCategory.video, 'Видео', 'violet'),
      (FileCategory.audio, 'Аудио', 'emerald'),
      (FileCategory.doc, 'Документы', 'blue'),
      (FileCategory.archive, 'Архивы', 'amber'),
      (FileCategory.apk, 'APK', 'orange'),
    ];

    final rootPath = _activeVolume?.path ?? '/storage/emulated/0';
    final rootFolders = _indexedFiles
        .where((e) => e.isDirectory && e.parentPath == rootPath)
        .take(10)
        .toList();

    return RefreshIndicator(
      onRefresh: _loadAllData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          // Карточки накопителей (Внутренняя память + SD-карта)
          ..._volumes.map((vol) {
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(isDark ? 35 : 10),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: (vol.isRemovable
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF6366F1))
                              .withAlpha(32),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          vol.isRemovable
                              ? Icons.sd_storage_rounded
                              : Icons.smartphone_rounded,
                          color: vol.isRemovable
                              ? const Color(0xFF10B981)
                              : const Color(0xFF6366F1),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              vol.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              'Занято ${formatBytes(vol.usedBytes)} из ${formatBytes(vol.totalBytes)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: () {
                          setState(() {
                            _activeVolume = vol;
                            _tabIndex = 1;
                            _activeCategoryFilter = null;
                          });
                          _loadDirectory(vol.path);
                        },
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Открыть'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: LinearProgressIndicator(
                      value: vol.usedPercent,
                      minHeight: 9,
                      backgroundColor: isDark
                          ? Colors.white.withAlpha(20)
                          : Colors.black.withAlpha(15),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        vol.usedPercent > 0.85
                            ? const Color(0xFFF43F5E)
                            : vol.isRemovable
                                ? const Color(0xFF10B981)
                                : const Color(0xFF6366F1),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),

          // Баннер Умной очистки
          GestureDetector(
            onTap: () => setState(() => _tabIndex = 3),
            child: Container(
              margin: const EdgeInsets.only(bottom: 18),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: _cleanupCandidates.isNotEmpty
                      ? const [Color(0xFFF43F5E), Color(0xFFEC4899), Color(0xFFF97316)]
                      : const [Color(0xFF10B981), Color(0xFF0D9488)],
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: (_cleanupCandidates.isNotEmpty
                            ? const Color(0xFFF43F5E)
                            : const Color(0xFF10B981))
                        .withAlpha(75),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(50),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      _cleanupCandidates.isNotEmpty
                          ? Icons.auto_awesome_rounded
                          : Icons.verified_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _cleanupCandidates.isNotEmpty
                              ? 'Можно освободить ${formatBytes(cleanupBytes)}'
                              : 'Память в порядке!',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _cleanupCandidates.isNotEmpty
                              ? '${pluralize(_cleanupCandidates.length, 'кандидат', 'кандидата', 'кандидатов')} на очистку • С превью и подтверждением'
                              : 'Давно неиспользуемых и временных файлов не найдено',
                          style: TextStyle(
                            color: Colors.white.withAlpha(230),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white),
                ],
              ),
            ),
          ),

          // Быстрый доступ: Тепловая карта, Дубликаты и Личный Сейф
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    setState(() {
                      _tabIndex = 3;
                      _cleanupSubTab = 'treemap';
                    });
                    _loadTreemapDirectory(_treemapPath);
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF6366F1).withAlpha(60)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF6366F1).withAlpha(30),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.grid_view_rounded,
                            color: Color(0xFF6366F1),
                            size: 19,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Карта',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        Text(
                          'Treemap',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    setState(() {
                      _tabIndex = 3;
                      _cleanupSubTab = 'duplicates';
                    });
                    if (_duplicateGroups.isEmpty && !_isScanningDuplicates) {
                      _scanDuplicates(showFeedback: false);
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF0EA5E9).withAlpha(60)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0EA5E9).withAlpha(30),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.copy_all_rounded,
                            color: Color(0xFF0284C7),
                            size: 19,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Дубликаты',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        Text(
                          'SHA-256',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: _openVaultFlow,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF8B5CF6).withAlpha(80)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            gradient: kPalette['violet']!.gradient,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.lock_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Сейф',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        Text(
                          _vaultItems.isEmpty ? 'PIN / Палец' : '${_vaultItems.length} скрыто',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),

          // Избранное и цветные теги на главном экране
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Избранное и теги',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
              TextButton.icon(
                onPressed: _showCreateTagDialog,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Тег'),
              ),
            ],
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _tags.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final tag = _tags[i];
                final count = _fileTags.values.where((v) => v.contains(tag.id)).length;
                return ActionChip(
                  avatar: Icon(
                    tag.isFavorite ? Icons.star_rounded : Icons.label_rounded,
                    size: 16,
                    color: tag.palette.primary,
                  ),
                  backgroundColor: cardColor,
                  side: BorderSide(color: tag.palette.primary.withAlpha(90)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  label: Text(
                    count > 0 ? '${tag.name} ($count)' : tag.name,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () {
                    setState(() {
                      _activeCategoryFilter = null;
                      _activeTagFilterId = tag.id;
                      _tabIndex = 1;
                    });
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 16),

          // Разноцветные категории
          const Text(
            'Категории',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.98,
            children: cats.map((c) {
              final items = _indexedFiles
                  .where((f) => !f.isDirectory && f.category == c.$1)
                  .toList();
              final bytes = items.fold<int>(0, (s, f) => s + f.sizeBytes);
              final pal = kPalette[c.$3]!;
              return GestureDetector(
                onTap: () {
                  setState(() {
                    _activeCategoryFilter = c.$1;
                    _tabIndex = 1;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(isDark ? 30 : 8),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: pal.primary.withAlpha(34),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              iconForCategory(c.$1),
                              color: pal.primary,
                              size: 20,
                            ),
                          ),
                          Text(
                            '${items.length}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: pal.primary,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            formatBytes(bytes),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),

          if (rootFolders.isNotEmpty) ...[
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Цветные папки',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _tabIndex = 1;
                      _activeCategoryFilter = null;
                    });
                    _loadDirectory(rootPath);
                  },
                  child: const Text('Все папки'),
                ),
              ],
            ),
            SizedBox(
              height: 108,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: rootFolders.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final folder = rootFolders[i];
                  final pal = _colorForItem(folder);
                  return GestureDetector(
                    onTap: () => _jumpToFolder(folder.path),
                    child: Container(
                      width: 118,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: pal.primary.withAlpha(65)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              gradient: pal.gradient,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.folder_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          Text(
                            folder.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          // Последние загрузки на главном экране
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Последние загрузки',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
              TextButton(
                onPressed: () => setState(() => _tabIndex = 2),
                child: const Text('Все →'),
              ),
            ],
          ),
          if (_recentDownloads.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'В папке Download пока нет файлов',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade500),
              ),
            )
          else
            ..._recentDownloads.take(4).map(
                  (f) => _buildFileListTile(
                    f,
                    isDark,
                    contextItems: _recentDownloads,
                  ),
                ),
        ],
      ),
    );
  }

  List<ExplorerItem> _sortedItems(List<ExplorerItem> source) {
    final list = List<ExplorerItem>.from(source);
    list.sort((a, b) {
      if (a.isDirectory && !b.isDirectory) return -1;
      if (!a.isDirectory && b.isDirectory) return 1;
      if (_sortBy == 'size') return b.sizeBytes.compareTo(a.sizeBytes);
      if (_sortBy == 'date') return b.modified.compareTo(a.modified);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  Widget _buildFilesTab(bool isDark) {
    final activeTag = _activeTagFilterId != null
        ? _tags.firstWhere(
            (t) => t.id == _activeTagFilterId,
            orElse: () => _tags.first,
          )
        : null;

    final items = activeTag != null
        ? _itemsForTag(activeTag.id)
        : _activeCategoryFilter != null
            ? _sortedItems(
                _indexedFiles
                    .where((e) => !e.isDirectory && e.category == _activeCategoryFilter)
                    .toList(),
              )
            : _sortedItems(_currentEntries);

    return Column(
      children: [
        // Баннер мультивыбора
        if (_isSelectionMode)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF4F46E5), Color(0xFF7C3AED)],
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _clearSelection,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Выбрано: ${_selectedPaths.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        final allSelected =
                            items.isNotEmpty && items.every((e) => _selectedPaths.contains(e.path));
                        if (allSelected) {
                          for (final e in items) {
                            _selectedPaths.remove(e.path);
                          }
                        } else {
                          for (final e in items) {
                            _selectedPaths.add(e.path);
                          }
                        }
                      });
                    },
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: Text(
                      items.isNotEmpty && items.every((e) => _selectedPaths.contains(e.path))
                          ? 'Снять всё'
                          : 'Выбрать всё',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          )
        // Баннер активного тега / Избранного
        else if (activeTag != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                gradient: activeTag.palette.gradient,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => setState(() => _activeTagFilterId = null),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  ),
                  Icon(
                    activeTag.isFavorite ? Icons.star_rounded : Icons.label_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${activeTag.name} (${items.length})',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        // Баннер активной категории или переключатель накопителей + хлебные крошки
        else if (_activeCategoryFilter != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                gradient: kPalette[defaultColorKeyForCategory(_activeCategoryFilter!, '')]!
                    .gradient,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => setState(() => _activeCategoryFilter = null),
                    icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${labelForCategory(_activeCategoryFilter!)} (${items.length})',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else ...[
          if (_volumes.length > 1)
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: _volumes.map((v) {
                  final active = _currentPath.startsWith(v.path);
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: active,
                      avatar: Icon(
                        v.isRemovable
                            ? Icons.sd_storage_rounded
                            : Icons.smartphone_rounded,
                        size: 16,
                      ),
                      label: Text(v.label),
                      onSelected: (_) {
                        setState(() => _activeVolume = v);
                        _loadDirectory(v.path);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          _buildBreadcrumbs(isDark),
        ],

        // Панель сортировки и переключения Сетка/Список
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              ...[('name', 'Имя'), ('date', 'Дата'), ('size', 'Размер')].map((s) {
                final active = _sortBy == s.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: active,
                    label: Text(s.$2, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _sortBy = s.$1),
                  ),
                );
              }),
              const Spacer(),
              IconButton(
                onPressed: () => setState(() => _isGridView = !_isGridView),
                icon: Icon(
                  _isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded,
                ),
                tooltip: _isGridView ? 'Списком' : 'Сеткой',
              ),
            ],
          ),
        ),

        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        activeTag != null
                            ? Icons.label_off_rounded
                            : Icons.folder_open_rounded,
                        size: 56,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        activeTag != null
                            ? 'С тегом «${activeTag.name}» пока нет файлов'
                            : 'Здесь пока пусто',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Colors.grey.shade500,
                        ),
                      ),
                      if (activeTag != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Нажмите ⋮ на любом файле → «Теги и Избранное»',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                        ),
                      ],
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadDirectory(_currentPath),
                  child: _isGridView
                      ? GridView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 120),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 0.78,
                          ),
                          itemCount: items.length,
                          itemBuilder: (_, i) => _buildFileGridTile(
                            items[i],
                            isDark,
                            contextItems: items,
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 120),
                          itemCount: items.length,
                          itemBuilder: (_, i) => _buildFileListTile(
                            items[i],
                            isDark,
                            showPath: activeTag != null || _activeCategoryFilter != null,
                            contextItems: items,
                          ),
                        ),
                ),
        ),
      ],
    );
  }

  Widget _buildBreadcrumbs(bool isDark) {
    final activeVol = _volumes.firstWhere(
      (v) => _currentPath.startsWith(v.path),
      orElse: () => _activeVolume ??
          StorageVolume(
            path: '/storage/emulated/0',
            label: 'Память',
            totalBytes: 0,
            freeBytes: 0,
            isRemovable: false,
          ),
    );
    final rel = _currentPath.length > activeVol.path.length
        ? _currentPath.substring(activeVol.path.length + 1)
        : '';
    final parts = rel.isEmpty ? <String>[] : rel.split('/');

    final crumbs = <(String, String)>[(activeVol.label, activeVol.path)];
    String acc = activeVol.path;
    for (final p in parts) {
      acc = '$acc/$p';
      crumbs.add((p, acc));
    }

    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: crumbs.length,
        separatorBuilder: (_, __) => const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Center(child: Icon(Icons.chevron_right_rounded, size: 18)),
        ),
        itemBuilder: (_, idx) {
          final isLast = idx == crumbs.length - 1;
          return Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _loadDirectory(crumbs[idx].$2),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isLast
                      ? const Color(0xFF6366F1)
                      : (isDark ? const Color(0xFF1A202E) : Colors.white),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  crumbs[idx].$1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isLast ? Colors.white : null,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFileGridTile(
    ExplorerItem item,
    bool isDark, {
    List<ExplorerItem> contextItems = const [],
  }) {
    final pal = _colorForItem(item);
    final isSelected = _selectedPaths.contains(item.path);
    final itemTags = _tagsForPath(item.path);

    return GestureDetector(
      onTap: () => _handlePrimaryTap(item, contextItems),
      onLongPress: () => _toggleSelectItem(item),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF6366F1).withAlpha(isDark ? 55 : 26)
              : (isDark ? const Color(0xFF161B26) : Colors.white),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF6366F1)
                : (isDark ? Colors.white.withAlpha(14) : Colors.black.withAlpha(10)),
            width: isSelected ? 2.2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(isDark ? 30 : 8),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    FileThumbnailWidget(
                      item: item,
                      palette: pal,
                      borderRadius: 15,
                      fill: true,
                    ),
                    // Чекбокс мультивыбора или точки тегов в левом верхнем углу
                    if (_isSelectionMode)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFF6366F1)
                                : Colors.black.withAlpha(120),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: isSelected
                              ? const Icon(Icons.check_rounded, color: Colors.white, size: 16)
                              : null,
                        ),
                      )
                    else if (itemTags.isNotEmpty)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(145),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: itemTags.take(3).map((t) {
                              return Padding(
                                padding: const EdgeInsets.only(right: 3),
                                child: t.isFavorite
                                    ? const Icon(Icons.star_rounded, color: Color(0xFFFBBF24), size: 12)
                                    : Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: t.palette.primary,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    // Кнопка меню в правом верхнем углу фрейма
                    if (!_isSelectionMode)
                      Positioned(
                        top: 5,
                        right: 5,
                        child: Material(
                          color: Colors.black.withAlpha(125),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => _showItemMenu(item),
                            child: const Padding(
                              padding: EdgeInsets.all(5),
                              child: Icon(
                                Icons.more_vert_rounded,
                                color: Colors.white,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.isDirectory
                        ? formatDateRu(item.modified)
                        : '${formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileListTile(
    ExplorerItem item,
    bool isDark, {
    bool showPath = false,
    List<ExplorerItem> contextItems = const [],
  }) {
    final pal = _colorForItem(item);
    final isSelected = _selectedPaths.contains(item.path);
    final itemTags = _tagsForPath(item.path);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isSelected
            ? const Color(0xFF6366F1).withAlpha(isDark ? 55 : 24)
            : (isDark ? const Color(0xFF161B26) : Colors.white),
        borderRadius: BorderRadius.circular(18),
        border: isSelected
            ? Border.all(color: const Color(0xFF6366F1), width: 1.8)
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 25 : 6),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _handlePrimaryTap(item, contextItems),
        onLongPress: () => _toggleSelectItem(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Stack(
                children: [
                  FileThumbnailWidget(
                    item: item,
                    palette: pal,
                    size: 62,
                    borderRadius: 14,
                  ),
                  if (_isSelectionMode)
                    Positioned(
                      top: 3,
                      left: 3,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFF6366F1)
                              : Colors.black.withAlpha(130),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.8),
                        ),
                        child: isSelected
                            ? const Icon(Icons.check_rounded, color: Colors.white, size: 14)
                            : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      showPath
                          ? '${_formatReadablePath(item.parentPath)} • ${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)}'
                          : '${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                    ),
                    if (itemTags.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 4,
                        runSpacing: 2,
                        children: itemTags.take(3).map((t) {
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: t.palette.primary.withAlpha(28),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              t.isFavorite ? '★ ${t.name}' : '#${t.name}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: t.palette.primary,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
              if (!_isSelectionMode)
                IconButton(
                  onPressed: () => _showItemMenu(item),
                  icon: Icon(Icons.more_vert_rounded, color: Colors.grey.shade500),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDownloadsTab(bool isDark) {
    final totalBytes =
        _recentDownloads.fold<int>(0, (sum, e) => sum + e.sizeBytes);
    final today = <ExplorerItem>[];
    final yesterday = <ExplorerItem>[];
    final week = <ExplorerItem>[];
    final older = <ExplorerItem>[];

    for (final f in _recentDownloads) {
      final d = f.daysSinceModified;
      if (d == 0) {
        today.add(f);
      } else if (d == 1) {
        yesterday.add(f);
      } else if (d <= 7) {
        week.add(f);
      } else {
        older.add(f);
      }
    }

    List<Widget> groupSection(String title, List<ExplorerItem> list) {
      if (list.isEmpty) return [];
      return [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 8, left: 4),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: Colors.grey.shade500,
            ),
          ),
        ),
        ...list.map(
          (f) => _buildFileListTile(
            f,
            isDark,
            contextItems: _recentDownloads,
          ),
        ),
      ];
    }

    return RefreshIndicator(
      onRefresh: _loadAllData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF06B6D4), Color(0xFF3B82F6)],
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Последние загрузки',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${pluralize(_recentDownloads.length, 'файл', 'файла', 'файлов')} • ${formatBytes(totalBytes)}',
                        style: TextStyle(
                          color: Colors.white.withAlpha(230),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(50),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.download_done_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
              ],
            ),
          ),
          if (_recentDownloads.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Center(
                child: Text(
                  'Загруженных файлов не найдено',
                  style: TextStyle(color: Colors.grey.shade500),
                ),
              ),
            )
          else ...[
            ...groupSection('Сегодня', today),
            ...groupSection('Вчера', yesterday),
            ...groupSection('На этой неделе', week),
            ...groupSection('Ранее', older),
          ],
        ],
      ),
    );
  }

  Widget _buildCleanupTab(bool isDark) {
    return Column(
      children: [
        // Переключатель инструментов: Умная очистка | Дубликаты SHA-256 | Карта памяти
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF161B26) : const Color(0xFFE8ECF4),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                ('smart', 'Очистка'),
                ('duplicates', 'Дубликаты'),
                ('treemap', 'Карта'),
              ].map((seg) {
                final active = _cleanupSubTab == seg.$1;
                return Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _cleanupSubTab = seg.$1);
                      if (seg.$1 == 'duplicates' && _duplicateGroups.isEmpty && !_isScanningDuplicates) {
                        _scanDuplicates(showFeedback: false);
                      } else if (seg.$1 == 'treemap' && _treemapNodes.isEmpty && !_isLoadingTreemap) {
                        _loadTreemapDirectory(_treemapPath);
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: active
                            ? (isDark ? const Color(0xFF252D3F) : Colors.white)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        seg.$2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                          color: active
                              ? (isDark ? Colors.white : const Color(0xFF0F172A))
                              : Colors.grey.shade500,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        Expanded(
          child: _cleanupSubTab == 'duplicates'
              ? _buildDuplicatesSubTab(isDark)
              : _cleanupSubTab == 'treemap'
                  ? _buildTreemapSubTab(isDark)
                  : _buildSmartCleanupSubTab(isDark),
        ),
      ],
    );
  }

  Widget _buildSmartCleanupSubTab(bool isDark) {
    final filtered = _cleanupCandidates.where((f) {
      if (_cleanupFilter == 'all') return true;
      return f.cleanupReason == _cleanupFilter;
    }).toList();

    final totalAvailable =
        _cleanupCandidates.fold<int>(0, (s, f) => s + f.sizeBytes);
    final selectedItems = _cleanupCandidates
        .where((f) => _selectedCleanupPaths.contains(f.path))
        .toList();
    final selectedBytes = selectedItems.fold<int>(0, (s, f) => s + f.sizeBytes);
    final allVisibleSelected = filtered.isNotEmpty &&
        filtered.every((f) => _selectedCleanupPaths.contains(f.path));

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _scanAllVolumes(showFeedback: true),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
              children: [
                // Главная карточка очистки с работающей кнопкой «Сканировать»
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: _cleanupCandidates.isNotEmpty
                          ? const [Color(0xFFE11D48), Color(0xFFF97316)]
                          : const [Color(0xFF10B981), Color(0xFF0D9488)],
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Умная очистка',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _isScanning
                                      ? 'Сканируем...'
                                      : _cleanupCandidates.isNotEmpty
                                          ? formatBytes(totalAvailable)
                                          : 'Память чиста!',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 25,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _isScanning
                                ? null
                                : () => _scanAllVolumes(showFeedback: true),
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white.withAlpha(55),
                              disabledBackgroundColor: Colors.white.withAlpha(35),
                              foregroundColor: Colors.white,
                              disabledForegroundColor: Colors.white70,
                            ),
                            icon: _isScanning
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.refresh_rounded, size: 18),
                            label: Text(_isScanning ? 'Поиск...' : 'Сканировать'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _isScanning
                            ? 'Проверено объектов: $_scannedEntriesCount...'
                            : _cleanupCandidates.isNotEmpty
                                ? 'Файлы безопасно переносятся в корзину .ProvodnikTrash с возможностью возврата.'
                                : _totalFreedBytesSession > 0
                                    ? 'За эту сессию освобождено ${formatBytes(_totalFreedBytesSession)}!'
                                    : 'Давно неиспользуемых и временных файлов не найдено.',
                        style: TextStyle(
                          color: Colors.white.withAlpha(235),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),

                if (_cleanupCandidates.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 38,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        ('all', 'Все (${_cleanupCandidates.length})'),
                        ('unused', 'Давно не открывались'),
                        ('junk', 'Кэш и логи'),
                        ('apk', 'Старые APK'),
                        ('large', 'Крупные'),
                      ].map((tab) {
                        final active = _cleanupFilter == tab.$1;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            selected: active,
                            label: Text(tab.$2, style: const TextStyle(fontSize: 12)),
                            onSelected: (_) => setState(() => _cleanupFilter = tab.$1),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            if (allVisibleSelected) {
                              for (final f in filtered) {
                                _selectedCleanupPaths.remove(f.path);
                              }
                            } else {
                              for (final f in filtered) {
                                _selectedCleanupPaths.add(f.path);
                              }
                            }
                          });
                        },
                        icon: Icon(
                          allVisibleSelected
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 20,
                        ),
                        label: Text(
                          allVisibleSelected ? 'Снять все' : 'Выбрать все показанные',
                        ),
                      ),
                      Text(
                        'Выбрано: ${selectedItems.length}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...filtered.map((item) {
                    final checked = _selectedCleanupPaths.contains(item.path);
                    final pal = _colorForItem(item);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF161B26) : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: checked
                              ? const Color(0xFFF43F5E)
                              : Colors.grey.withAlpha(35),
                          width: checked ? 1.8 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            value: checked,
                            activeColor: const Color(0xFFE11D48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                            onChanged: (_) {
                              setState(() {
                                if (checked) {
                                  _selectedCleanupPaths.remove(item.path);
                                } else {
                                  _selectedCleanupPaths.add(item.path);
                                }
                              });
                            },
                          ),
                          GestureDetector(
                            onTap: () => _showPreviewSheet(item, fromCleanup: true),
                            child: FileThumbnailWidget(
                              item: item,
                              palette: pal,
                              size: 64,
                              borderRadius: 15,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                setState(() {
                                  if (checked) {
                                    _selectedCleanupPaths.remove(item.path);
                                  } else {
                                    _selectedCleanupPaths.add(item.path);
                                  }
                                });
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF43F5E).withAlpha(28),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          item.reasonLabel ?? 'Давно не открывался',
                                          style: const TextStyle(
                                            color: Color(0xFFE11D48),
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        formatBytes(item.sizeBytes),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _formatReadablePath(item.parentPath),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey.shade500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () =>
                                _showPreviewSheet(item, fromCleanup: true),
                            icon: const Icon(Icons.visibility_rounded, size: 21),
                            tooltip: 'Увеличить превью',
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),

        if (_cleanupCandidates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: selectedItems.isEmpty ? null : _showCleanupConfirmSheet,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE11D48),
                  padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      selectedItems.isEmpty
                          ? 'Выберите файлы для очистки'
                          : 'В корзину (${selectedItems.length})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      formatBytes(selectedBytes),
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDuplicatesSubTab(bool isDark) {
    final totalReclaim = _duplicateGroups.fold<int>(0, (s, g) => s + g.reclaimableBytes);
    final selectedItems = _duplicateGroups
        .expand((g) => g.items)
        .where((e) => _selectedDuplicatePaths.contains(e.path))
        .toList();
    final selectedBytes = selectedItems.fold<int>(0, (s, e) => s + e.sizeBytes);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0284C7), Color(0xFF4F46E5)],
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '100% дубликаты (SHA-256)',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _isScanningDuplicates
                                    ? 'Считаем хэши...'
                                    : _duplicateGroups.isNotEmpty
                                        ? formatBytes(totalReclaim)
                                        : 'Дубликатов нет',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _isScanningDuplicates
                              ? null
                              : () => _scanDuplicates(showFeedback: true),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white.withAlpha(55),
                            foregroundColor: Colors.white,
                          ),
                          icon: _isScanningDuplicates
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.fingerprint_rounded, size: 18),
                          label: Text(_isScanningDuplicates ? 'Идёт...' : 'Искать'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _isScanningDuplicates
                          ? _duplicateScanProgress
                          : 'Сравнение по содержимому (контрольной сумме SHA-256), даже если имена файлов разные.',
                      style: TextStyle(color: Colors.white.withAlpha(235), fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (_duplicateGroups.isNotEmpty) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _deleteDuplicates(keepOneOriginal: true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 19),
                  label: Text(
                    'Оставить по 1 оригиналу (убрать ${formatBytes(totalReclaim)})',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 12),
                ..._duplicateGroups.map((group) {
                  final shortHash =
                      '${group.sha256.substring(0, 8)}…${group.sha256.substring(group.sha256.length - 4)}';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF161B26) : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.grey.withAlpha(35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${group.items.length} копии • ${formatBytes(group.sizeBytes)} каждая',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                            Text(
                              'SHA-256: $shortHash',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10.5,
                                color: Colors.grey.shade500,
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        ...group.items.map((item) {
                          final isOrig = item.path == group.originalPath;
                          final checked = _selectedDuplicatePaths.contains(item.path);
                          final pal = _colorForItem(item);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Checkbox(
                                  value: checked,
                                  activeColor: const Color(0xFFE11D48),
                                  onChanged: (_) {
                                    setState(() {
                                      if (checked) {
                                        _selectedDuplicatePaths.remove(item.path);
                                      } else {
                                        _selectedDuplicatePaths.add(item.path);
                                      }
                                    });
                                  },
                                ),
                                GestureDetector(
                                  onTap: () => _showPreviewSheet(item),
                                  child: FileThumbnailWidget(
                                    item: item,
                                    palette: pal,
                                    size: 48,
                                    borderRadius: 12,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              item.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                          if (isOrig)
                                            Container(
                                              margin: const EdgeInsets.only(left: 6),
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF10B981).withAlpha(30),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: const Text(
                                                'Оригинал',
                                                style: TextStyle(
                                                  color: Color(0xFF059669),
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      Text(
                                        _formatReadablePath(item.parentPath),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey.shade500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
        if (selectedItems.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => _deleteDuplicates(keepOneOriginal: false),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE11D48),
                  padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Удалить выбранные копии (${selectedItems.length})',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                    ),
                    Text(
                      formatBytes(selectedBytes),
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTreemapSubTab(bool isDark) {
    final totalDirBytes = _treemapNodes.fold<int>(0, (s, n) => s + n.sizeBytes);
    final isVolRoot = _volumes.any((v) => v.path == _treemapPath);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
      children: [
        if (_volumes.length > 1)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: _volumes.map((v) {
                final active = _treemapPath.startsWith(v.path);
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: active,
                    avatar: Icon(
                      v.isRemovable ? Icons.sd_storage_rounded : Icons.smartphone_rounded,
                      size: 16,
                    ),
                    label: Text(v.label, style: const TextStyle(fontSize: 12)),
                    onSelected: (_) => _loadTreemapDirectory(v.path),
                  ),
                );
              }).toList(),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            if (!isVolRoot)
              IconButton.filledTonal(
                onPressed: () => _loadTreemapDirectory(Directory(_treemapPath).parent.path),
                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                tooltip: 'На уровень выше',
              ),
            if (!isVolRoot) const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _formatReadablePath(_treemapPath),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                  Text(
                    'Занято в папке: ${formatBytes(totalDirBytes)} • Нажмите на блок, чтобы открыть',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: _isLoadingTreemap ? null : () => _loadTreemapDirectory(_treemapPath),
              icon: const Icon(Icons.refresh_rounded, size: 20),
              tooltip: 'Пересчитать карту',
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_isLoadingTreemap)
          Container(
            height: 290,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF161B26) : Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Расчёт весов папок...', style: TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          )
        else if (_treemapNodes.isEmpty)
          Container(
            height: 200,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF161B26) : Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Center(
              child: Text(
                'В этой папке нет файлов для карты',
                style: TextStyle(color: Colors.grey.shade500),
              ),
            ),
          )
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 330,
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final rects = computeSquarifiedTreemap(
                    _treemapNodes.take(14).toList(),
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  return Stack(
                    children: rects.map((r) {
                      return Positioned(
                        left: r.x + 1.5,
                        top: r.y + 1.5,
                        width: math.max(0.0, r.w - 3.0),
                        height: math.max(0.0, r.h - 3.0),
                        child: TreemapTileWidget(
                          rectItem: r,
                          onTap: () {
                            if (r.node.isDirectory) {
                              _loadTreemapDirectory(r.node.path);
                            } else {
                              final f = File(r.node.path);
                              DateTime mod = DateTime.now();
                              try {
                                mod = f.statSync().modified;
                              } catch (_) {}
                              _showPreviewSheet(ExplorerItem(
                                path: r.node.path,
                                name: r.node.name,
                                parentPath: f.parent.path,
                                isDirectory: false,
                                sizeBytes: r.node.sizeBytes,
                                modified: mod,
                                category: r.node.category,
                              ));
                            }
                          },
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ),
          ),
        const SizedBox(height: 14),
        const Text(
          'Крупнейшие элементы в папке',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        ..._treemapNodes.take(12).map((node) {
          final pct = totalDirBytes > 0 ? (node.sizeBytes / totalDirBytes) * 100.0 : 0.0;
          final f = File(node.path);
          DateTime mod = DateTime.now();
          if (!node.isDirectory) {
            try {
              mod = f.statSync().modified;
            } catch (_) {}
          }
          final explorerItem = ExplorerItem(
            path: node.path,
            name: node.name,
            parentPath: f.parent.path,
            isDirectory: node.isDirectory,
            sizeBytes: node.sizeBytes,
            modified: mod,
            category: node.category,
          );
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF161B26) : Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                if (node.isDirectory) {
                  _loadTreemapDirectory(node.path);
                } else {
                  _showPreviewSheet(explorerItem);
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    FileThumbnailWidget(
                      item: explorerItem,
                      palette: node.palette,
                      size: 54,
                      borderRadius: 12,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            node.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${pct.toStringAsFixed(1)}%${node.isDirectory ? ' • ${pluralize(node.fileCount, 'файл', 'файла', 'файлов')}' : ''}',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      formatBytes(node.sizeBytes),
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                    ),
                    if (!node.isDirectory) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        onPressed: () => _confirmDeleteSingle(explorerItem),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: Color(0xFFE11D48),
                          size: 20,
                        ),
                        tooltip: 'Удалить в корзину',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  /* =========================================================================
     ВКЛАДКА 4: БЕЗОПАСНАЯ КОРЗИНА С ТАЙМЕРОМ (.ProvodnikTrash)
     ========================================================================= */

  Widget _buildTrashTab(bool isDark) {
    final totalBytes = _trashItems.fold<int>(0, (s, e) => s + e.sizeBytes);
    final cardColor = isDark ? const Color(0xFF161B26) : Colors.white;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF475569), Color(0xFF1E293B)],
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Корзина (.ProvodnikTrash)',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _trashItems.isEmpty ? 'Корзина пуста' : formatBytes(totalBytes),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_trashItems.isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: _emptyTrash,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE11D48),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.delete_forever_rounded, size: 18),
                      label: const Text('Очистить'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Файлы скрыты от Галереи (.nomedia) и хранятся $_trashRetentionDays дн. перед автоудалением.',
                style: TextStyle(color: Colors.white.withAlpha(220), fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text(
              'Автоочистка:',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(width: 8),
            ...[7, 14, 30].map((days) {
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  selected: _trashRetentionDays == days,
                  label: Text('$days дн.', style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _setTrashRetentionDays(days),
                ),
              );
            }),
          ],
        ),
        const SizedBox(height: 10),
        if (_trashItems.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                Icon(Icons.restore_from_trash_rounded, size: 52, color: Colors.grey.shade400),
                const SizedBox(height: 10),
                const Text(
                  'Удалённых файлов нет',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  'При удалении файлы сначала попадут сюда — вы всегда сможете вернуть их ровно в исходную папку.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                ),
              ],
            ),
          )
        else
          ..._trashItems.map((item) {
            final daysLeft = item.daysRemaining(_trashRetentionDays);
            final fakeExplorer = ExplorerItem(
              path: item.trashPath,
              name: item.name,
              parentPath: item.originalParent,
              isDirectory: item.isDirectory,
              sizeBytes: item.sizeBytes,
              modified: item.deletedAt,
              category: item.category,
            );
            final pal = _colorForItem(fakeExplorer);
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      FileThumbnailWidget(
                        item: fakeExplorer,
                        palette: pal,
                        size: 48,
                        borderRadius: 13,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${formatBytes(item.sizeBytes)} • Осталось $daysLeft дн.',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFD97706),
                              ),
                            ),
                            Text(
                              'Из: ${_formatReadablePath(item.originalParent)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => _restoreTrashItem(item),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.restore_rounded, size: 17),
                          label: const Text('Восстановить', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        onPressed: () => _deleteTrashItemPermanently(item),
                        icon: const Icon(Icons.delete_forever_rounded, color: Color(0xFFE11D48), size: 20),
                        tooltip: 'Удалить навсегда',
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildSearchView(bool isDark) {
    final q = _searchQuery.toLowerCase();
    final results = _indexedFiles.where((f) {
      if (!f.name.toLowerCase().contains(q)) return false;
      if (_searchTypeFilter == 'all') return true;
      if (_searchTypeFilter == 'folder') return f.isDirectory;
      if (_searchTypeFilter == 'image') return f.category == FileCategory.image;
      if (_searchTypeFilter == 'video') return f.category == FileCategory.video;
      if (_searchTypeFilter == 'doc') return f.category == FileCategory.doc;
      if (_searchTypeFilter == 'audio') return f.category == FileCategory.audio;
      if (_searchTypeFilter == 'archive') {
        return f.category == FileCategory.archive || f.category == FileCategory.apk;
      }
      return true;
    }).toList();

    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              ('all', 'Все'),
              ('folder', 'Папки'),
              ('image', 'Фото'),
              ('video', 'Видео'),
              ('doc', 'Документы'),
              ('audio', 'Аудио'),
              ('archive', 'Архивы/APK'),
            ].map((t) {
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  selected: _searchTypeFilter == t.$1,
                  label: Text(t.$2, style: const TextStyle(fontSize: 12)),
                  onSelected: (_) => setState(() => _searchTypeFilter = t.$1),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: results.isEmpty
              ? Center(
                  child: Text(
                    'По запросу «$_searchQuery» ничего не найдено',
                    style: TextStyle(color: Colors.grey.shade500),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  itemCount: results.length,
                  itemBuilder: (_, i) => _buildFileListTile(
                    results[i],
                    isDark,
                    showPath: true,
                    contextItems: results,
                  ),
                ),
        ),
      ],
    );
  }

  /* =========================================================================
     НИЖНЯЯ ПАНЕЛЬ МУЛЬТИВЫБОРА, АУДИО МИНИ-ПЛЕЕР И FAB-МЕНЮ
     ========================================================================= */

  Widget _buildAudioMiniBar(bool isDark) {
    final item = _audioItem!;
    final dur = _audioDurationMs > 0 ? _audioDurationMs : 1;
    final pos = _audioPositionMs.clamp(0, dur);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF182030) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF14B8A6).withAlpha(110), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF14B8A6).withAlpha(35),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  gradient: kPalette['teal']!.gradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                    ),
                    Text(
                      '${formatDurationMs(_audioPositionMs)} / ${formatDurationMs(_audioDurationMs)}',
                      style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                    ),
                  ],
                ),
              ),
              if (_audioPlaylist.length > 1)
                IconButton(
                  onPressed: () => _playNextPrevAudio(-1),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.skip_previous_rounded, size: 22),
                ),
              IconButton(
                onPressed: () => _seekAudio(_audioPositionMs - 10000),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.replay_10_rounded, size: 20),
              ),
              IconButton.filled(
                onPressed: _toggleAudioPlayPause,
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFF14B8A6),
                  foregroundColor: Colors.white,
                ),
                icon: Icon(
                  _audioPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 22,
                ),
              ),
              IconButton(
                onPressed: () => _seekAudio(_audioPositionMs + 10000),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.forward_10_rounded, size: 20),
              ),
              if (_audioPlaylist.length > 1)
                IconButton(
                  onPressed: () => _playNextPrevAudio(1),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.skip_next_rounded, size: 22),
                ),
              IconButton(
                onPressed: _stopAudio,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 19),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: pos.toDouble(),
              max: dur.toDouble(),
              activeColor: const Color(0xFF14B8A6),
              onChanged: (v) => _seekAudio(v.round()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMultiSelectBar(bool isDark) {
    final selected = _resolveSelectedItems(_currentEntries);

    Widget btn({
      required IconData icon,
      required String label,
      required Color color,
      required VoidCallback? onTap,
    }) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 21),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B2333) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF6366F1).withAlpha(120), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withAlpha(35),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          btn(
            icon: Icons.drive_file_move_rounded,
            label: 'Переместить',
            color: const Color(0xFF3B82F6),
            onTap: selected.isEmpty ? null : () => _startMoveItems(selected),
          ),
          btn(
            icon: Icons.share_rounded,
            label: 'Поделиться',
            color: const Color(0xFF10B981),
            onTap: selected.isEmpty ? null : () => _shareSelectedItems(selected),
          ),
          btn(
            icon: Icons.folder_zip_rounded,
            label: _isWorkingZip ? 'ZIP...' : 'В ZIP',
            color: const Color(0xFFF59E0B),
            onTap: selected.isEmpty || _isWorkingZip ? null : () => _zipSelectedItems(selected),
          ),
          btn(
            icon: Icons.lock_rounded,
            label: 'В Сейф',
            color: const Color(0xFF7C3AED),
            onTap: selected.isEmpty ? null : () => _moveSelectedToVault(selected),
          ),
          btn(
            icon: Icons.delete_outline_rounded,
            label: 'Удалить',
            color: const Color(0xFFE11D48),
            onTap: selected.isEmpty ? null : () => _deleteSelectedItems(selected),
          ),
        ],
      ),
    );
  }

  Future<void> _showFabCreateSheet() async {
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.grey.withAlpha(90),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: kPalette['indigo']!.gradient,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(Icons.create_new_folder_rounded, color: Colors.white),
                ),
                title: const Text('Новая цветная папка', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text('Создать папку с выбором цвета'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showCreateFolderSheet();
                },
              ),
              const SizedBox(height: 6),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: kPalette['cyan']!.gradient,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(Icons.note_add_rounded, color: Colors.white),
                ),
                title: const Text('Новая заметка (.txt)', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text('Создать и открыть во встроенном редакторе'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showCreateNoteSheet();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /* =========================================================================
     СБОРКА ОСНОВНОГО SCAFFOLD И ОБРАБОТКА КНОПКИ "НАЗАД"
     ========================================================================= */

  bool _canPopApp() {
    if (_isSelectionMode) return false;
    if (_searchQuery.isNotEmpty) return false;
    if (_activeCategoryFilter != null) return false;
    if (_activeTagFilterId != null) return false;
    if (_tabIndex == 1) {
      final isRoot = _volumes.any((v) => v.path == _currentPath);
      if (!isRoot) return false;
    }
    if (_tabIndex == 3 && _cleanupSubTab == 'treemap') {
      final isRoot = _volumes.any((v) => v.path == _treemapPath);
      if (!isRoot) return false;
    }
    if (_tabIndex != 0) return false;
    return true;
  }

  void _handleBackNavigation() {
    if (_isSelectionMode) {
      _clearSelection();
      return;
    }
    if (_searchQuery.isNotEmpty) {
      _searchController.clear();
      setState(() => _searchQuery = '');
      return;
    }
    if (_activeTagFilterId != null) {
      setState(() => _activeTagFilterId = null);
      return;
    }
    if (_activeCategoryFilter != null) {
      setState(() => _activeCategoryFilter = null);
      return;
    }
    if (_tabIndex == 1) {
      final isRoot = _volumes.any((v) => v.path == _currentPath);
      if (!isRoot) {
        final parent = Directory(_currentPath).parent.path;
        _loadDirectory(parent);
        return;
      }
    }
    if (_tabIndex == 3 && _cleanupSubTab == 'treemap') {
      final isRoot = _volumes.any((v) => v.path == _treemapPath);
      if (!isRoot) {
        _loadTreemapDirectory(Directory(_treemapPath).parent.path);
        return;
      }
    }
    if (_tabIndex != 0) {
      setState(() => _tabIndex = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showFab = _hasPermission &&
        _tabIndex == 1 &&
        _activeCategoryFilter == null &&
        _activeTagFilterId == null &&
        _searchQuery.isEmpty &&
        !_isSelectionMode;

    return PopScope(
      canPop: _canPopApp(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBackNavigation();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(isDark),
              Expanded(
                child: _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : !_hasPermission
                        ? _buildPermissionRequestView(isDark)
                        : _searchQuery.isNotEmpty
                            ? _buildSearchView(isDark)
                            : _buildActiveTab(isDark),
              ),
              if (_hasPermission && _audioItem != null) _buildAudioMiniBar(isDark),
              if (_hasPermission && _isSelectionMode) _buildMultiSelectBar(isDark),
              if (_hasPermission && _pendingMoveItems.isNotEmpty)
                _buildMoveBanner(isDark),
            ],
          ),
        ),
        floatingActionButton: showFab
            ? FloatingActionButton.extended(
                onPressed: _showFabCreateSheet,
                backgroundColor: const Color(0xFF6366F1),
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: const Text(
                  'Создать',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              )
            : null,
        bottomNavigationBar: _hasPermission
            ? NavigationBar(
                selectedIndex: _tabIndex,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: (idx) {
                  setState(() {
                    _tabIndex = idx;
                    if (idx != 1) {
                      _activeCategoryFilter = null;
                      _activeTagFilterId = null;
                    }
                    if (_searchQuery.isNotEmpty) {
                      _searchQuery = '';
                      _searchController.clear();
                    }
                  });
                },
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard_rounded),
                    label: 'Обзор',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.folder_outlined),
                    selectedIcon: Icon(Icons.folder_rounded),
                    label: 'Файлы',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.download_outlined),
                    selectedIcon: Icon(Icons.download_rounded),
                    label: 'Загрузки',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: _cleanupCandidates.isNotEmpty,
                      label: Text('${_cleanupCandidates.length}'),
                      child: const Icon(Icons.cleaning_services_outlined),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: _cleanupCandidates.isNotEmpty,
                      label: Text('${_cleanupCandidates.length}'),
                      child: const Icon(Icons.cleaning_services_rounded),
                    ),
                    label: 'Очистка',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: _trashItems.isNotEmpty,
                      label: Text('${_trashItems.length}'),
                      child: const Icon(Icons.delete_outline_rounded),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: _trashItems.isNotEmpty,
                      label: Text('${_trashItems.length}'),
                      child: const Icon(Icons.delete_rounded),
                    ),
                    label: 'Корзина',
                  ),
                ],
              )
            : null,
      ),
    );
  }
}

/* ============================================================================
   ЭКРАН ЛИЧНОГО СЕЙФА (ЗАЩИТА PIN + ОТПЕЧАТОК, АВТОБЛОКИРОВКА В ФОНЕ)
   ============================================================================ */

class VaultScreen extends StatefulWidget {
  final List<VaultItem> items;
  final FolderColorPalette Function(ExplorerItem item) colorForItem;
  final Future<void> Function(ExplorerItem item, List<ExplorerItem> all) onOpenPhoto;
  final Future<void> Function(ExplorerItem item, List<ExplorerItem> all) onPlayAudio;
  final Future<void> Function(ExplorerItem item) onEditText;
  final Future<void> Function(ExplorerItem item) onOpenExternal;
  final Future<bool> Function(VaultItem item) onRestore;
  final Future<bool> Function(VaultItem item) onDelete;
  final Future<void> Function() onChangePin;
  final List<VaultItem> Function() getLatestItems;

  const VaultScreen({
    super.key,
    required this.items,
    required this.colorForItem,
    required this.onOpenPhoto,
    required this.onPlayAudio,
    required this.onEditText,
    required this.onOpenExternal,
    required this.onRestore,
    required this.onDelete,
    required this.onChangePin,
    required this.getLatestItems,
  });

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> with WidgetsBindingObserver {
  late List<VaultItem> _items;
  bool _poppingForLock = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _items = List<VaultItem>.from(widget.items);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_poppingForLock && mounted) {
      _poppingForLock = true;
      Navigator.of(context).maybePop();
    }
  }

  void _refresh() {
    if (mounted) {
      setState(() => _items = List<VaultItem>.from(widget.getLatestItems()));
    }
  }

  ExplorerItem _toExplorer(VaultItem v) {
    return ExplorerItem(
      path: v.vaultPath,
      name: v.name,
      parentPath: v.originalParent,
      isDirectory: false,
      sizeBytes: v.sizeBytes,
      modified: v.movedAt,
      category: v.category,
    );
  }

  Future<void> _openVaultItem(VaultItem v) async {
    final allExplorer = _items.map(_toExplorer).toList();
    final cur = _toExplorer(v);
    if (cur.category == FileCategory.image) {
      await widget.onOpenPhoto(cur, allExplorer);
    } else if (cur.category == FileCategory.audio) {
      await widget.onPlayAudio(cur, allExplorer);
    } else if (isTextPreviewable(cur.extension)) {
      await widget.onEditText(cur);
    } else {
      await widget.onOpenExternal(cur);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalBytes = _items.fold<int>(0, (s, e) => s + e.sizeBytes);

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.lock_open_rounded, size: 20, color: Color(0xFF7C3AED)),
            SizedBox(width: 8),
            Text('Личный Сейф', style: TextStyle(fontWeight: FontWeight.w900)),
          ],
        ),
        actions: [
          IconButton(
            onPressed: widget.onChangePin,
            icon: const Icon(Icons.pin_rounded),
            tooltip: 'Сменить PIN-код',
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: kPalette['violet']!.gradient,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                const Icon(Icons.verified_user_rounded, color: Colors.white, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _items.isEmpty
                            ? 'Сейф пуст'
                            : '${pluralize(_items.length, 'файл', 'файла', 'файлов')} • ${formatBytes(totalBytes)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Скрыто от Галереи (.nomedia) и поиска. Закрывается при сворачивании.',
                        style: TextStyle(color: Colors.white.withAlpha(225), fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 58, color: Colors.grey.shade400),
                          const SizedBox(height: 12),
                          const Text(
                            'Личных файлов пока нет',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Чтобы скрыть фото, видео или PDF, нажмите ⋮ на файле или выберите несколько файлов → «В Сейф».',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.74,
                    ),
                    itemCount: _items.length,
                    itemBuilder: (_, idx) {
                      final v = _items[idx];
                      final ex = _toExplorer(v);
                      final pal = widget.colorForItem(ex);
                      return Container(
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF161B26) : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0xFF7C3AED).withAlpha(60),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () => _openVaultItem(v),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                                  child: FileThumbnailWidget(
                                    item: ex,
                                    palette: pal,
                                    borderRadius: 15,
                                    fill: true,
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    v.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  Text(
                                    formatBytes(v.sizeBytes),
                                    style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: () async {
                                            await widget.onRestore(v);
                                            _refresh();
                                          },
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(vertical: 4),
                                            minimumSize: const Size(0, 30),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                          ),
                                          child: const Text(
                                            'Вернуть',
                                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      IconButton(
                                        onPressed: () async {
                                          final ok = await showDialog<bool>(
                                            context: context,
                                            builder: (ctx) => AlertDialog(
                                              title: const Text('Удалить из Сейфа навсегда?'),
                                              content: Text('Файл «${v.name}» будет удалён без возможности восстановления.'),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.pop(ctx, false),
                                                  child: const Text('Отмена'),
                                                ),
                                                FilledButton(
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor: const Color(0xFFE11D48),
                                                  ),
                                                  onPressed: () => Navigator.pop(ctx, true),
                                                  child: const Text('Удалить'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (ok == true) {
                                            await widget.onDelete(v);
                                            _refresh();
                                          }
                                        },
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(
                                          Icons.delete_forever_rounded,
                                          color: Color(0xFFE11D48),
                                          size: 20,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/* ============================================================================
   ВСТРОЕННАЯ ГАЛЕРЕЯ ФОТО С ПЕРЕЛИСТЫВАНИЕМ И ЗУМОМ (БЕЗ СТОРОННИХ ПРИЛОЖЕНИЙ)
   ============================================================================ */

class PhotoGalleryScreen extends StatefulWidget {
  final List<ExplorerItem> photos;
  final int initialIndex;
  final bool isVault;
  final bool Function(String path) isFavorite;
  final Future<void> Function(ExplorerItem item) onToggleFavorite;
  final Future<void> Function(ExplorerItem item) onShare;
  final Future<void> Function(ExplorerItem item) onOpenExternal;
  final Future<bool> Function(ExplorerItem item)? onMoveToVault;
  final Future<bool> Function(ExplorerItem item) onDelete;

  const PhotoGalleryScreen({
    super.key,
    required this.photos,
    required this.initialIndex,
    required this.isVault,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onShare,
    required this.onOpenExternal,
    required this.onMoveToVault,
    required this.onDelete,
  });

  @override
  State<PhotoGalleryScreen> createState() => _PhotoGalleryScreenState();
}

class _PhotoGalleryScreenState extends State<PhotoGalleryScreen> {
  late List<ExplorerItem> _photos;
  late PageController _pageController;
  late int _index;
  bool _showChrome = true;

  @override
  void initState() {
    super.initState();
    _photos = List<ExplorerItem>.from(widget.photos);
    _index = widget.initialIndex.clamp(0, math.max(0, _photos.length - 1));
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _removeCurrentAndAdvance() {
    if (_photos.length <= 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _photos.removeAt(_index);
      if (_index >= _photos.length) _index = _photos.length - 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_photos.isEmpty) {
      return const Scaffold(backgroundColor: Colors.black);
    }
    final current = _photos[_index];
    final fav = widget.isFavorite(current.path);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: _photos.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (_, i) {
              final p = _photos[i];
              return GestureDetector(
                onTap: () => setState(() => _showChrome = !_showChrome),
                child: InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 5.0,
                  child: Center(
                    child: Image.file(
                      File(p.path),
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.broken_image_rounded,
                        color: Colors.white54,
                        size: 64,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          if (_showChrome)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black.withAlpha(210), Colors.transparent],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                current.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                '${_index + 1} / ${_photos.length} • ${formatBytes(current.sizeBytes)}',
                                style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        if (!widget.isVault)
                          IconButton(
                            onPressed: () async {
                              await widget.onToggleFavorite(current);
                              setState(() {});
                            },
                            icon: Icon(
                              fav ? Icons.star_rounded : Icons.star_border_rounded,
                              color: fav ? const Color(0xFFFBBF24) : Colors.white,
                            ),
                            tooltip: 'В Избранное',
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_showChrome)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Colors.black.withAlpha(220), Colors.transparent],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _galleryBtn(
                          icon: Icons.share_rounded,
                          label: 'Поделиться',
                          onTap: () => widget.onShare(current),
                        ),
                        if (widget.onMoveToVault != null)
                          _galleryBtn(
                            icon: Icons.lock_rounded,
                            label: 'В Сейф',
                            onTap: () async {
                              final ok = await widget.onMoveToVault!(current);
                              if (ok && mounted) _removeCurrentAndAdvance();
                            },
                          ),
                        _galleryBtn(
                          icon: Icons.open_in_new_rounded,
                          label: 'Открыть',
                          onTap: () => widget.onOpenExternal(current),
                        ),
                        if (!widget.isVault)
                          _galleryBtn(
                            icon: Icons.delete_outline_rounded,
                            label: 'Удалить',
                            color: const Color(0xFFFB7185),
                            onTap: () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Удалить фото в корзину?'),
                                  content: Text('«${current.name}» будет перемещено в .ProvodnikTrash.'),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx, false),
                                      child: const Text('Отмена'),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFFE11D48),
                                      ),
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('В корзину'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed == true) {
                                final ok = await widget.onDelete(current);
                                if (ok && mounted) _removeCurrentAndAdvance();
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _galleryBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color color = Colors.white,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/* ============================================================================
   ВСТРОЕННЫЙ РЕДАКТОР .TXT / .MD / .JSON ЗАМЕТОК
   ============================================================================ */

class TextNoteEditorScreen extends StatefulWidget {
  final ExplorerItem item;
  final Future<void> Function() onSaved;

  const TextNoteEditorScreen({
    super.key,
    required this.item,
    required this.onSaved,
  });

  @override
  State<TextNoteEditorScreen> createState() => _TextNoteEditorScreenState();
}

class _TextNoteEditorScreenState extends State<TextNoteEditorScreen> {
  final TextEditingController _ctrl = TextEditingController();
  bool _loading = true;
  bool _dirty = false;
  bool _saving = false;
  bool _mono = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadContent();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _loadContent() async {
    try {
      final f = File(widget.item.path);
      final bytes = await f.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true);
      if (!mounted) return;
      _ctrl.text = text;
      setState(() {
        _loading = false;
        _dirty = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Не удалось открыть файл: $e';
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await File(widget.item.path).writeAsString(_ctrl.text, encoding: utf8);
      await widget.onSaved();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _dirty = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Заметка сохранена'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Color(0xFF059669),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ошибка сохранения файла'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Color(0xFFE11D48),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = _ctrl.text;
    final lines = text.isEmpty ? 0 : text.split('\n').length;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            Text(
              _dirty ? 'Есть несохранённые изменения • $lines стр.' : '$lines стр. • ${text.length} симв.',
              style: TextStyle(fontSize: 11, color: _dirty ? const Color(0xFFF59E0B) : Colors.grey.shade500),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => setState(() => _mono = !_mono),
            icon: Icon(_mono ? Icons.text_fields_rounded : Icons.code_rounded),
            tooltip: _mono ? 'Обычный шрифт' : 'Моноширинный шрифт',
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.save_rounded, size: 18),
              label: const Text('Сохранить'),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_error!, textAlign: TextAlign.center),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.all(14),
                  child: TextField(
                    controller: _ctrl,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    onChanged: (_) {
                      if (!_dirty) setState(() => _dirty = true);
                    },
                    style: TextStyle(
                      fontFamily: _mono ? 'monospace' : null,
                      fontSize: 14.5,
                      height: 1.5,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Введите текст заметки...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
    );
  }
}
