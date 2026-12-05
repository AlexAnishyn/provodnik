import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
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

  static Future<Map<String, dynamic>> getExtractProgress() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getExtractProgress');
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (_) {}
    return {
      'active': false,
      'currentFile': '',
      'done': 0,
      'total': 0,
      'percent': 0,
    };
  }

  static Future<Map<String, dynamic>?> getPendingExternalIntent() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getPendingExternalIntent');
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (_) {}
    return null;
  }

  static Future<void> Function(Map<String, dynamic> payload)? _externalIntentCb;
  static VoidCallback? _hotspotStoppedCb;
  static bool _channelHandlerBound = false;

  static void _ensureMethodCallHandler() {
    if (_channelHandlerBound) return;
    _channelHandlerBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onExternalIntent' && call.arguments is Map) {
        final cb = _externalIntentCb;
        if (cb != null) {
          final data = Map<String, dynamic>.from(call.arguments as Map);
          await cb(data);
        }
      } else if (call.method == 'onHotspotStopped') {
        _hotspotStoppedCb?.call();
      }
      return null;
    });
  }

  static void setExternalIntentHandler(
    Future<void> Function(Map<String, dynamic> payload) onIntent,
  ) {
    _externalIntentCb = onIntent;
    _ensureMethodCallHandler();
  }

  static void setHotspotStoppedHandler(VoidCallback? onStopped) {
    _hotspotStoppedCb = onStopped;
    _ensureMethodCallHandler();
  }

  static Future<Map<String, dynamic>> startLocalHotspot() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('startLocalHotspot');
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (e) {
      return {'ok': false, 'code': 'exception', 'message': 'Ошибка запуска точки доступа: $e'};
    }
    return {'ok': false, 'code': 'empty', 'message': 'Не удалось запустить точку доступа'};
  }

  static Future<void> stopLocalHotspot() async {
    try {
      await _channel.invokeMethod('stopLocalHotspot');
    } catch (_) {}
  }

  static Future<bool> openHotspotSettings() async {
    try {
      final ok = await _channel.invokeMethod<bool>('openHotspotSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> getHotspotIp() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getHotspotIp');
      if (res != null) return Map<String, dynamic>.from(res);
    } catch (_) {}
    return null;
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
    String subtitle = 'Приложите палец для входа',
    String negativeText = 'Отмена',
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('authenticateBiometric', {
        'title': title,
        'subtitle': subtitle,
        'negativeText': negativeText,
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

  static Future<int> getPdfPageCount(String path) async {
    try {
      final count = await _channel.invokeMethod<int>(
        'getPdfPageCount',
        {'path': path},
      );
      return count ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<Map<String, dynamic>?> getPdfInfo(String path) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getPdfInfo',
        {'path': path},
      );
      if (raw == null) return null;
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> renderPdfPage(
    String path,
    int pageIndex, {
    int maxWidth = 1180,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>('renderPdfPage', {
        'path': path,
        'pageIndex': pageIndex,
        'widthPx': maxWidth,
        'maxWidth': maxWidth,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<String?> renderPdfPageToFile(
    String path,
    int pageIndex, {
    int widthPx = 1280,
  }) async {
    try {
      return await _channel.invokeMethod<String>('renderPdfPageToFile', {
        'path': path,
        'pageIndex': pageIndex,
        'widthPx': widthPx,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<void> closePdfDocument() async {
    try {
      await _channel.invokeMethod('closePdfDocument');
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> extractDocumentText(String path) async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'extractDocumentText',
        {'path': path},
      );
      if (raw == null) return null;
      return Map<String, dynamic>.from(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, Map<String, dynamic>>> getAudioMetadataBatch(
    List<String> paths,
  ) async {
    if (paths.isEmpty) return {};
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getAudioMetadataBatch',
        {'paths': paths},
      );
      if (raw == null) return {};
      final out = <String, Map<String, dynamic>>{};
      raw.forEach((k, v) {
        if (k is String && v is Map) {
          out[k] = Map<String, dynamic>.from(v);
        }
      });
      return out;
    } catch (_) {
      return {};
    }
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
  'android': FolderColorPalette(
    key: 'android',
    name: 'Андроид',
    primary: Color(0xFF22C55E),
    secondary: Color(0xFF15803D),
  ),
  'whatsapp': FolderColorPalette(
    key: 'whatsapp',
    name: 'WhatsApp',
    primary: Color(0xFF25D366),
    secondary: Color(0xFF128C7E),
  ),
  'telegram': FolderColorPalette(
    key: 'telegram',
    name: 'Telegram',
    primary: Color(0xFF2AABEE),
    secondary: Color(0xFF1D89C8),
  ),
  'teal': FolderColorPalette(
    key: 'teal',
    name: 'Морской',
    primary: Color(0xFF14B8A6),
    secondary: Color(0xFF0F766E),
  ),
  'fuchsia': FolderColorPalette(
    key: 'fuchsia',
    name: 'Фуксия',
    primary: Color(0xFFD946EF),
    secondary: Color(0xFFA21CAF),
  ),
  'coral': FolderColorPalette(
    key: 'coral',
    name: 'Коралл',
    primary: Color(0xFFFB7185),
    secondary: Color(0xFFE11D48),
  ),
  'plum': FolderColorPalette(
    key: 'plum',
    name: 'Слива',
    primary: Color(0xFF9333EA),
    secondary: Color(0xFF6B21A8),
  ),
  'gold': FolderColorPalette(
    key: 'gold',
    name: 'Золото',
    primary: Color(0xFFEAB308),
    secondary: Color(0xFFCA8A04),
  ),
  'cobalt': FolderColorPalette(
    key: 'cobalt',
    name: 'Кобальт',
    primary: Color(0xFF2563EB),
    secondary: Color(0xFF1E40AF),
  ),
  'mint': FolderColorPalette(
    key: 'mint',
    name: 'Мята',
    primary: Color(0xFF34D399),
    secondary: Color(0xFF059669),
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

class AudioTrackMeta {
  final String artist;
  final String title;
  final String album;
  final int durationMs;
  final String artPath;

  const AudioTrackMeta({
    required this.artist,
    required this.title,
    required this.album,
    required this.durationMs,
    this.artPath = '',
  });
}

class AudioPlaylist {
  final String id;
  final String name;
  final List<String> trackPaths;
  final DateTime createdAt;

  const AudioPlaylist({
    required this.id,
    required this.name,
    required this.trackPaths,
    required this.createdAt,
  });

  AudioPlaylist copyWith({String? name, List<String>? trackPaths}) =>
      AudioPlaylist(
        id: id,
        name: name ?? this.name,
        trackPaths: trackPaths ?? this.trackPaths,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'trackPaths': trackPaths,
        'createdAt': createdAt.toIso8601String(),
      };

  static AudioPlaylist? fromJson(Map<String, dynamic> m) {
    try {
      final rawPaths = (m['trackPaths'] as List?) ?? const [];
      return AudioPlaylist(
        id: m['id'] as String,
        name: m['name'] as String,
        trackPaths: rawPaths.map((e) => e.toString()).toList(),
        createdAt:
            DateTime.tryParse((m['createdAt'] as String?) ?? '') ?? DateTime.now(),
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
  final FolderVisual? folderVisual;
  final int fileCount;

  TreemapNode({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.isDirectory,
    required this.category,
    required this.palette,
    this.folderVisual,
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

bool isDocumentReadable(String ext) {
  const exts = {'doc', 'docx', 'rtf', 'odt'};
  return exts.contains(ext.toLowerCase());
}

// 8 выразительных зелёных градиентов (чередуются светлые и глубокие оттенки)
// для аудиофайлов без встроенной обложки, чтобы соседние треки отличались по тону
const List<FolderColorPalette> kAudioGreenPalettes = [
  FolderColorPalette(
    key: 'audio_g0',
    name: 'Изумрудный',
    primary: Color(0xFF10B981),
    secondary: Color(0xFF047857),
  ),
  FolderColorPalette(
    key: 'audio_g1',
    name: 'Светлая мята',
    primary: Color(0xFF4ADE80),
    secondary: Color(0xFF16A34A),
  ),
  FolderColorPalette(
    key: 'audio_g2',
    name: 'Тёмная хвоя',
    primary: Color(0xFF0F766E),
    secondary: Color(0xFF064E3B),
  ),
  FolderColorPalette(
    key: 'audio_g3',
    name: 'Сочный лайм',
    primary: Color(0xFF84CC16),
    secondary: Color(0xFF15803D),
  ),
  FolderColorPalette(
    key: 'audio_g4',
    name: 'Бирюзовый нефрит',
    primary: Color(0xFF14B8A6),
    secondary: Color(0xFF0D9488),
  ),
  FolderColorPalette(
    key: 'audio_g5',
    name: 'Глубокий лес',
    primary: Color(0xFF15803D),
    secondary: Color(0xFF14532D),
  ),
  FolderColorPalette(
    key: 'audio_g6',
    name: 'Весенний лист',
    primary: Color(0xFF34D399),
    secondary: Color(0xFF059669),
  ),
  FolderColorPalette(
    key: 'audio_g7',
    name: 'Оливковый мох',
    primary: Color(0xFF65A30D),
    secondary: Color(0xFF166534),
  ),
];

FolderColorPalette audioGreenPaletteForIndex(int index) {
  return kAudioGreenPalettes[index.abs() % kAudioGreenPalettes.length];
}

FolderColorPalette audioGreenPaletteForPath(String path) {
  int h = 0;
  for (final code in path.codeUnits) {
    h = ((h * 31) + code) & 0x7FFFFFFF;
  }
  return kAudioGreenPalettes[h % kAudioGreenPalettes.length];
}

Map<String, FolderColorPalette> buildAudioPalettesForList(List<ExplorerItem> items) {
  final out = <String, FolderColorPalette>{};
  int audioIdx = 0;
  for (final item in items) {
    if (!item.isDirectory && item.category == FileCategory.audio) {
      out[item.path] = kAudioGreenPalettes[audioIdx % kAudioGreenPalettes.length];
      audioIdx++;
    }
  }
  return out;
}

class FolderVisual {
  final IconData icon;
  final String colorKey;
  final String? brandKind; // 'whatsapp' | 'telegram' | null

  const FolderVisual({
    required this.icon,
    required this.colorKey,
    this.brandKind,
  });
}

// Группировка оттенков по контрастным семействам, чтобы соседние папки
// (слева/справа и сверху/снизу в сетке) всегда были разного цвета
const Map<String, String> kFolderColorFamily = {
  'indigo': 'blue',
  'blue': 'blue',
  'cobalt': 'blue',
  'cyan': 'cyan',
  'telegram': 'cyan',
  'emerald': 'green',
  'mint': 'green',
  'android': 'green',
  'whatsapp': 'green',
  'teal': 'green',
  'rose': 'red',
  'coral': 'red',
  'violet': 'purple',
  'plum': 'purple',
  'fuchsia': 'purple',
  'amber': 'warm',
  'orange': 'warm',
  'gold': 'warm',
  'slate': 'neutral',
};

// Цикл контрастных цветов: каждый следующий ключ принадлежит другому семейству
const List<String> kDistinctFolderColorKeys = [
  'indigo',
  'amber',
  'emerald',
  'rose',
  'cyan',
  'orange',
  'violet',
  'mint',
  'coral',
  'cobalt',
  'gold',
  'plum',
  'teal',
  'fuchsia',
  'blue',
  'android',
  'slate',
];

const List<IconData> kDistinctFolderFallbackIcons = [
  Icons.folder_special_rounded,
  Icons.bookmarks_rounded,
  Icons.widgets_rounded,
  Icons.layers_rounded,
  Icons.cases_rounded,
  Icons.cloud_rounded,
  Icons.star_rounded,
  Icons.explore_rounded,
  Icons.extension_rounded,
  Icons.hub_rounded,
  Icons.workspaces_rounded,
  Icons.topic_rounded,
  Icons.snippet_folder_rounded,
  Icons.dashboard_rounded,
  Icons.auto_awesome_rounded,
  Icons.source_rounded,
  Icons.folder_copy_rounded,
  Icons.folder_rounded,
];

FolderVisual? knownFolderVisualForName(String name) {
  final low = name.trim().toLowerCase();
  if (low == 'android' || low.startsWith('android')) {
    return const FolderVisual(icon: Icons.android_rounded, colorKey: 'android');
  }
  if (low.contains('whatsapp') || low.contains('wa_') || low == 'wa') {
    return const FolderVisual(
      icon: Icons.perm_phone_msg_rounded,
      colorKey: 'whatsapp',
      brandKind: 'whatsapp',
    );
  }
  if (low.contains('telegram') || low == 'tg') {
    return const FolderVisual(
      icon: Icons.send_rounded,
      colorKey: 'telegram',
      brandKind: 'telegram',
    );
  }
  if (low.contains('viber')) {
    return const FolderVisual(icon: Icons.phone_in_talk_rounded, colorKey: 'plum');
  }
  if (low == 'vk' || low.contains('vkontakte')) {
    return const FolderVisual(icon: Icons.groups_rounded, colorKey: 'cobalt');
  }
  if (low.contains('instagram') || low.contains('insta')) {
    return const FolderVisual(icon: Icons.camera_rounded, colorKey: 'fuchsia');
  }
  if (low.contains('tiktok') || low.contains('youtube') || low.contains('reels')) {
    return const FolderVisual(icon: Icons.smart_display_rounded, colorKey: 'coral');
  }
  if (low.contains('download') || low.contains('загруз')) {
    return const FolderVisual(icon: Icons.download_rounded, colorKey: 'cyan');
  }
  if (low.contains('doc') || low.contains('докум') || low.contains('office')) {
    return const FolderVisual(icon: Icons.description_rounded, colorKey: 'blue');
  }
  if (low.contains('music') || low.contains('музык') || low.contains('mp3')) {
    return const FolderVisual(icon: Icons.music_note_rounded, colorKey: 'emerald');
  }
  if (low.contains('screenshot') || low.contains('скрин')) {
    return const FolderVisual(icon: Icons.screenshot_rounded, colorKey: 'fuchsia');
  }
  if (low.contains('dcim') || low.contains('camera') || low.contains('камер')) {
    return const FolderVisual(icon: Icons.camera_alt_rounded, colorKey: 'coral');
  }
  if (low.contains('picture') || low.contains('photo') || low.contains('фото') || low.contains('изображ')) {
    return const FolderVisual(icon: Icons.photo_library_rounded, colorKey: 'rose');
  }
  if (low.contains('movie') || low.contains('video') || low.contains('видео') || low.contains('film')) {
    return const FolderVisual(icon: Icons.movie_rounded, colorKey: 'violet');
  }
  if (low.contains('record') || low.contains('voice') || low.contains('audio') || low.contains('диктоф')) {
    return const FolderVisual(icon: Icons.mic_rounded, colorKey: 'teal');
  }
  if (low.contains('podcast') || low.contains('audiobook')) {
    return const FolderVisual(icon: Icons.headphones_rounded, colorKey: 'plum');
  }
  if (low.contains('alarm') || low.contains('notif') || low.contains('ringtone')) {
    return const FolderVisual(icon: Icons.notifications_active_rounded, colorKey: 'gold');
  }
  if (low.contains('book') || low.contains('pdf') || low.contains('книг') || low.contains('read')) {
    return const FolderVisual(icon: Icons.menu_book_rounded, colorKey: 'indigo');
  }
  if (low.contains('backup') || low.contains('arch') || low.contains('zip') || low.contains('rar')) {
    return const FolderVisual(icon: Icons.inventory_2_rounded, colorKey: 'amber');
  }
  if (low.contains('apk') || low.contains('app') || low.contains('install')) {
    return const FolderVisual(icon: Icons.apps_rounded, colorKey: 'orange');
  }
  if (low.contains('bluetooth')) {
    return const FolderVisual(icon: Icons.bluetooth_rounded, colorKey: 'cobalt');
  }
  if (low.contains('game') || low.contains('obb')) {
    return const FolderVisual(icon: Icons.sports_esports_rounded, colorKey: 'mint');
  }
  if (low.contains('work') || low.contains('работ') || low.contains('project')) {
    return const FolderVisual(icon: Icons.work_rounded, colorKey: 'slate');
  }
  return null;
}

FolderVisual folderVisualForName(String name) {
  final known = knownFolderVisualForName(name);
  if (known != null) return known;
  final h = name.toLowerCase().hashCode.abs();
  return FolderVisual(
    icon: kDistinctFolderFallbackIcons[h % kDistinctFolderFallbackIcons.length],
    colorKey: kDistinctFolderColorKeys[h % kDistinctFolderColorKeys.length],
  );
}

Map<String, FolderVisual> buildSiblingFolderVisuals(
  List<ExplorerItem> orderedItems,
  Map<String, String> customColors,
) {
  final result = <String, FolderVisual>{};
  final usedColors = <String>{};
  final usedIcons = <int>{};
  // Сохраняем точный порядок отображения на экране (по имени / дате / размеру),
  // чтобы гарантированно чередовать контрастные оттенки между соседями (i-1 и i-2 в 2-колоночной сетке)
  final dirs = orderedItems.where((e) => e.isDirectory).toList();
  final assignedKeys = <String>[];

  String familyOf(String key) => kFolderColorFamily[key] ?? key;

  for (int i = 0; i < dirs.length; i++) {
    final d = dirs[i];
    final known = knownFolderVisualForName(d.name);
    final custom = customColors[d.path];

    final forbiddenFamilies = <String>{};
    if (i >= 1) forbiddenFamilies.add(familyOf(assignedKeys[i - 1]));
    if (i >= 2) forbiddenFamilies.add(familyOf(assignedKeys[i - 2]));

    String cKey;
    if (custom != null && kPalette.containsKey(custom)) {
      cKey = custom;
    } else {
      final preferred = known?.colorKey;
      final isBrand = known?.brandKind != null;
      if (preferred != null &&
          (isBrand || (!forbiddenFamilies.contains(familyOf(preferred)) && !usedColors.contains(preferred)))) {
        cKey = preferred;
      } else {
        final start = (i * 3 + d.name.toLowerCase().hashCode.abs()) % kDistinctFolderColorKeys.length;
        String? picked;
        // 1-й приоритет: не использовался и не совпадает по семейству с соседями (слева и сверху)
        for (int off = 0; off < kDistinctFolderColorKeys.length; off++) {
          final cand = kDistinctFolderColorKeys[(start + off) % kDistinctFolderColorKeys.length];
          if (!usedColors.contains(cand) && !forbiddenFamilies.contains(familyOf(cand))) {
            picked = cand;
            break;
          }
        }
        // 2-й приоритет: хотя бы контрастное семейство к соседям
        picked ??= kDistinctFolderColorKeys.firstWhere(
          (cand) => !forbiddenFamilies.contains(familyOf(cand)),
          orElse: () => kDistinctFolderColorKeys[i % kDistinctFolderColorKeys.length],
        );
        cKey = picked;
      }
    }

    IconData ico;
    if (known != null && (!usedIcons.contains(known.icon.codePoint) || known.brandKind != null)) {
      ico = known.icon;
    } else {
      final h = d.name.toLowerCase().hashCode.abs();
      ico = kDistinctFolderFallbackIcons[(h + i) % kDistinctFolderFallbackIcons.length];
      if (usedIcons.contains(ico.codePoint)) {
        for (int off = 0; off < kDistinctFolderFallbackIcons.length; off++) {
          final cand = kDistinctFolderFallbackIcons[(h + off) % kDistinctFolderFallbackIcons.length];
          if (!usedIcons.contains(cand.codePoint)) {
            ico = cand;
            break;
          }
        }
      }
    }

    assignedKeys.add(cKey);
    usedColors.add(cKey);
    usedIcons.add(ico.codePoint);
    result[d.path] = FolderVisual(
      icon: ico,
      colorKey: cKey,
      brandKind: known?.brandKind,
    );
  }

  return result;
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
    return folderVisualForName(name).colorKey;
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
      return 'android';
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
  final FolderVisual? folderVisual;

  const FileThumbnailWidget({
    super.key,
    required this.item,
    required this.palette,
    this.size = 56,
    this.borderRadius = 14,
    this.fill = false,
    this.folderVisual,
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
    } else if (item.category == FileCategory.audio) {
      final bytes = await ThumbnailCache.loadBytes(item.path, 'audio', maxSize: targetPx);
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

  Widget _buildEmblemIcon(double iconSize, FolderVisual? fv) {
    if (fv?.brandKind == 'telegram') {
      return Transform.rotate(
        angle: -0.35,
        child: Icon(
          Icons.send_rounded,
          color: Colors.white,
          size: iconSize * 0.94,
        ),
      );
    }
    if (fv?.brandKind == 'whatsapp') {
      return Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.chat_bubble_rounded,
            color: Colors.white,
            size: iconSize * 0.98,
          ),
          Transform.translate(
            offset: Offset(0, -iconSize * 0.05),
            child: Icon(
              Icons.call_rounded,
              color: const Color(0xFF128C7E),
              size: iconSize * 0.44,
            ),
          ),
        ],
      );
    }
    final IconData iconData = fv?.icon ?? iconForCategory(widget.item.category);
    return Icon(iconData, color: Colors.white, size: iconSize);
  }

  Widget _buildFallbackBox() {
    final isFolder = widget.item.isDirectory;
    final FolderVisual? fv =
        isFolder ? (widget.folderVisual ?? folderVisualForName(widget.item.name)) : null;
    final ext = !isFolder ? widget.item.extension.toUpperCase() : '';

    return _wrapSize(
      LayoutBuilder(
        builder: (_, constraints) {
          final dim = math.min(
            constraints.maxWidth.isFinite ? constraints.maxWidth : widget.size,
            constraints.maxHeight.isFinite ? constraints.maxHeight : widget.size,
          );
          final iconSize = (dim * (widget.fill ? 0.60 : 0.62)).clamp(24.0, 88.0);
          final glowSize = dim * 0.86;
          return Container(
            decoration: BoxDecoration(gradient: widget.palette.gradient),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Мягкий объёмный блик, чтобы значок выразительно заполнял всю площадь плитки
                Positioned(
                  right: -dim * 0.16,
                  bottom: -dim * 0.18,
                  child: Container(
                    width: glowSize,
                    height: glowSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withAlpha(24),
                    ),
                  ),
                ),
                Center(child: _buildEmblemIcon(iconSize, fv)),
                if (widget.fill && !isFolder && ext.isNotEmpty && ext.length <= 5)
                  Positioned(
                    right: 7,
                    bottom: 7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black.withAlpha(115),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        ext,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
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

    // 2.5. Встроенная обложка аудио из ID3-метаданных (на весь фрейм)
    if (item.category == FileCategory.audio && _thumbBytes != null) {
      return _wrapSize(
        Stack(
          fit: StackFit.expand,
          children: [
            Image.memory(_thumbBytes!, fit: BoxFit.cover, gaplessPlayback: true),
            if (widget.fill || widget.size >= 44)
              Positioned(
                right: 5,
                bottom: 5,
                child: Container(
                  width: widget.fill ? 24 : 18,
                  height: widget.fill ? 24 : 18,
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(155),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(
                    Icons.music_note_rounded,
                    color: Colors.white,
                    size: widget.fill ? 14 : 11,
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
    final pctStr = r.percent >= 1.0
        ? '${r.percent.round()}%'
        : (r.percent >= 0.1 ? '${r.percent.toStringAsFixed(1)}%' : '<1%');
    final sizeStr = formatBytes(node.sizeBytes);

    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth.isFinite ? constraints.maxWidth : r.w;
            final h = constraints.maxHeight.isFinite ? constraints.maxHeight : r.h;
            final minDim = math.min(w, h);
            final isLarge = w >= 112 && h >= 84;
            final isMedium = !isLarge && w >= 64 && h >= 48;
            final isSmall = !isLarge && !isMedium && w >= 30 && h >= 22;
            final isTiny = !isLarge && !isMedium && !isSmall && w >= 16 && h >= 14;

            const textShadows = [
              Shadow(
                color: Color(0xBB000000),
                blurRadius: 6,
              ),
            ];

            Widget labelLayer = const SizedBox.shrink();

            if (hasVisualPreview) {
              if (w >= 46 && h >= 32) {
                final titleSize = (minDim * 0.135).clamp(9.5, 15.5);
                final metaSize = (minDim * 0.115).clamp(8.5, 13.0);
                final pad = (minDim * 0.06).clamp(4.0, 9.0);
                labelLayer = Padding(
                  padding: EdgeInsets.all(pad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        node.name,
                        maxLines: h >= 84 ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: titleSize,
                          height: 1.12,
                          shadows: textShadows,
                        ),
                      ),
                      if (w >= 58 && h >= 48)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '$sizeStr • $pctStr',
                            maxLines: 1,
                            style: TextStyle(
                              color: Colors.white.withAlpha(245),
                              fontWeight: FontWeight.w800,
                              fontSize: metaSize,
                              shadows: textShadows,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }
            } else if (isLarge) {
              final pad = (minDim * 0.075).clamp(8.0, 14.0);
              final nameFont = (minDim * 0.145).clamp(14.5, 22.0);
              final sizeFont = (minDim * 0.122).clamp(12.5, 17.5);
              final pctFont = (minDim * 0.102).clamp(10.5, 14.5);
              labelLayer = Padding(
                padding: EdgeInsets.all(pad),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: math.max(40.0, w - pad * 2)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            node.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: nameFont,
                              height: 1.12,
                              letterSpacing: -0.2,
                              shadows: textShadows,
                            ),
                          ),
                          SizedBox(height: (minDim * 0.035).clamp(3.0, 7.0)),
                          Text(
                            sizeStr,
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withAlpha(248),
                              fontWeight: FontWeight.w800,
                              fontSize: sizeFont,
                              height: 1.1,
                              shadows: textShadows,
                            ),
                          ),
                          SizedBox(height: (minDim * 0.03).clamp(3.0, 6.0)),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: Colors.black.withAlpha(65),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white.withAlpha(75),
                                width: 0.9,
                              ),
                            ),
                            child: Text(
                              pctStr,
                              maxLines: 1,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: pctFont,
                                height: 1.05,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            } else if (isMedium) {
              final pad = (minDim * 0.07).clamp(4.5, 8.0);
              final nameFont = (minDim * 0.18).clamp(10.5, 14.0);
              final metaFont = (minDim * 0.145).clamp(9.0, 11.8);
              labelLayer = Padding(
                padding: EdgeInsets.all(pad),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: math.max(30.0, w - pad * 2)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            node.name,
                            maxLines: h >= 68 ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: nameFont,
                              height: 1.1,
                              shadows: textShadows,
                            ),
                          ),
                          const SizedBox(height: 2.5),
                          Text(
                            '$sizeStr • $pctStr',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withAlpha(240),
                              fontWeight: FontWeight.w700,
                              fontSize: metaFont,
                              height: 1.08,
                              shadows: textShadows,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            } else if (isSmall) {
              final padX = w >= 44 ? 4.0 : 2.5;
              final padY = h >= 32 ? 3.0 : 2.0;
              final nameFont = (minDim * 0.24).clamp(7.8, 10.5);
              final metaFont = (minDim * 0.20).clamp(7.0, 9.2);
              labelLayer = Padding(
                padding: EdgeInsets.symmetric(horizontal: padX, vertical: padY),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: math.max(20.0, w - padX * 2)),
                          child: Text(
                            node.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: nameFont,
                              height: 1.05,
                              shadows: textShadows,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (h >= 30)
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            w >= 54 ? '$sizeStr · $pctStr' : pctStr,
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withAlpha(235),
                              fontWeight: FontWeight.w700,
                              fontSize: metaFont,
                              height: 1.05,
                              shadows: textShadows,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            } else if (isTiny) {
              labelLayer = Padding(
                padding: const EdgeInsets.all(1.5),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      pctStr,
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 7.5,
                        shadows: textShadows,
                      ),
                    ),
                  ),
                ),
              );
            }

            return Stack(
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
                          Colors.black.withAlpha(80),
                          Colors.black.withAlpha(25),
                          Colors.black.withAlpha(195),
                        ],
                      ),
                    ),
                  ),
                if (isVideo && w >= 42 && h >= 42)
                  Center(
                    child: Container(
                      width: math.min(34.0, minDim * 0.42),
                      height: math.min(34.0, minDim * 0.42),
                      decoration: BoxDecoration(
                        color: Colors.black.withAlpha(155),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withAlpha(190), width: 1.2),
                      ),
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: math.min(22.0, minDim * 0.28),
                      ),
                    ),
                  ),
                labelLayer,
              ],
            );
          },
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
  bool _hasCompletedInitialScan = false;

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
  Map<String, FolderVisual> _dirFolderVisuals = {};

  // Личный «Сейф» (.ProvodnikVault + .nomedia + PIN / отпечаток)
  String? _vaultPinHash;
  List<VaultItem> _vaultItems = [];
  bool _canUseBiometrics = false;

  // Встроенный аудио-миниплеер
  ExplorerItem? _audioItem;
  List<ExplorerItem> _audioPlaylist = [];
  List<AudioPlaylist> _audioPlaylists = [];
  final Map<String, AudioTrackMeta> _audioMetaCache = {};
  bool _audioPlaying = false;
  int _audioPositionMs = 0;
  int _audioDurationMs = 0;
  Timer? _audioTimer;
  bool _audioPolling = false;

  // Умный разбор Загрузок (история для 1-клик отмены)
  List<({String from, String to})> _lastDownloadSortMoves = [];
  List<String> _lastDownloadSortCreatedDirs = [];
  bool _isSortingDownloads = false;

  // Автообновление списка файлов в фоне и системные Intent («Открыть с помощью» / «Поделиться»)
  Timer? _autoRefreshTimer;
  bool _silentRefreshing = false;
  int _autoRefreshTicks = 0;
  bool _handlingExternalIntent = false;

  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NativeBridge.setExternalIntentHandler(_handleExternalIntent);
    _initExplorer();
    _startAutoRefresh();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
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
      _startAutoRefresh();
      _silentRefresh(includeScan: false);
      _checkPendingExternalIntent();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
    }
  }

  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _autoRefreshTicks++;
      _silentRefresh(includeScan: _autoRefreshTicks % 4 == 0);
    });
  }

  Future<void> _silentRefresh({bool includeScan = false}) async {
    if (!mounted || !_hasPermission || _isLoading || _silentRefreshing) return;
    if (_isSelectionMode || _isMoving || _isWorkingZip || _isSortingDownloads) return;
    _silentRefreshing = true;
    try {
      final freshVolumes = await NativeBridge.getStorageVolumes();
      if (!mounted) return;
      if (freshVolumes.isNotEmpty) {
        setState(() => _volumes = freshVolumes);
      }

      if (Directory(_currentPath).existsSync()) {
        final items = <ExplorerItem>[];
        await for (final entity in Directory(_currentPath).list(followLinks: false)) {
          final name = entity.path.split('/').last;
          if (name.startsWith('.')) continue;
          try {
            final stat = await entity.stat();
            final isDir = stat.type == FileSystemEntityType.directory;
            final cat = detectCategory(name, isDir);
            items.add(ExplorerItem(
              path: entity.path,
              name: name,
              parentPath: _currentPath,
              isDirectory: isDir,
              sizeBytes: isDir ? 0 : stat.size,
              modified: stat.modified,
              category: cat,
            ));
          } catch (_) {}
        }
        if (!mounted) return;
        final changed = items.length != _currentEntries.length ||
            items.any((it) => !_currentEntries.any(
                  (old) =>
                      old.path == it.path &&
                      old.sizeBytes == it.sizeBytes &&
                      old.modified == it.modified,
                ));
        if (changed) {
          final ordered = _sortedItems(items);
          final visuals = buildSiblingFolderVisuals(ordered, _customFolderColors);
          setState(() {
            _currentEntries = items;
            _dirFolderVisuals = visuals;
          });
        }
      }

      if (includeScan && !_isScanning) {
        await _scanAllVolumes(showFeedback: false, silent: true);
      }
    } catch (_) {
    } finally {
      _silentRefreshing = false;
    }
  }

  Future<void> _checkPendingExternalIntent() async {
    if (!_hasPermission || _handlingExternalIntent) return;
    final payload = await NativeBridge.getPendingExternalIntent();
    if (payload != null && mounted) {
      await _handleExternalIntent(payload);
    }
  }

  Future<void> _handleExternalIntent(Map<String, dynamic> payload) async {
    if (!mounted || _handlingExternalIntent) return;
    final rawPaths = payload['paths'];
    if (rawPaths is! List || rawPaths.isEmpty) return;
    final paths = rawPaths.map((e) => e.toString()).where((p) => p.isNotEmpty).toList();
    if (paths.isEmpty) return;

    final action = ((payload['action'] as String?) ?? 'view').toLowerCase();
    final incoming = <ExplorerItem>[];
    for (final p in paths) {
      try {
        final f = File(p);
        if (!await f.exists()) continue;
        final stat = await f.stat();
        final name = p.split('/').last;
        incoming.add(ExplorerItem(
          path: p,
          name: name,
          parentPath: f.parent.path,
          isDirectory: false,
          sizeBytes: stat.size,
          modified: stat.modified,
          category: detectCategory(name, false),
        ));
      } catch (_) {}
    }
    if (incoming.isEmpty || !mounted) return;

    _handlingExternalIntent = true;
    try {
      if (action == 'view' && incoming.length == 1) {
        final item = incoming.first;
        if (item.extension == 'pdf') {
          await _openPdfViewer(item);
        } else if (isDocumentReadable(item.extension) || isTextPreviewable(item.extension)) {
          await _openDocumentViewer(item);
        } else if (item.extension == 'zip') {
          await _showZipInspectorSheet(item);
        } else if (item.category == FileCategory.image) {
          await _openPhotoGallery(item, [item]);
        } else if (item.category == FileCategory.audio) {
          await _playAudioItem(item, playlist: [item]);
        } else {
          await _showPreviewSheet(item);
        }
        return;
      }

      // action == 'send' / 'send_multiple' — предлагаем сохранить, отправить по Wi-Fi, убрать в Сейф или открыть
      final single = incoming.length == 1 ? incoming.first : null;
      final totalBytes = incoming.fold<int>(0, (s, e) => s + e.sizeBytes);
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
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
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: kPalette['indigo']!.gradient,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.drive_file_move_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            single != null
                                ? single.name
                                : 'Получено ${pluralize(incoming.length, 'файл', 'файла', 'файлов')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                          Text(
                            'Передано в Проводник • ${formatBytes(totalBytes)}',
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 18),
                if (single != null)
                  ListTile(
                    leading: const Icon(Icons.open_in_new_rounded, color: Color(0xFF6366F1)),
                    title: const Text('Открыть в Проводнике', style: TextStyle(fontWeight: FontWeight.w700)),
                    onTap: () {
                      Navigator.pop(ctx);
                      _handlePrimaryTap(single, [single]);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.download_done_rounded, color: Color(0xFF10B981)),
                  title: const Text('Сохранить в папку Загрузки', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final root = _volumes.isNotEmpty ? _volumes.first.path : '/storage/emulated/0';
                    final dlDir = Directory('$root/Download');
                    if (!await dlDir.exists()) await dlDir.create(recursive: true);
                    int saved = 0;
                    final savedPaths = <String>[];
                    for (final item in incoming) {
                      try {
                        final dst = _resolveUniquePath(dlDir.path, item.name, false);
                        await File(item.path).copy(dst);
                        savedPaths.add(dst);
                        saved++;
                      } catch (_) {}
                    }
                    if (savedPaths.isNotEmpty) {
                      await NativeBridge.notifyMediaScanner(savedPaths);
                    }
                    await _loadAllData();
                    _jumpToFolder(dlDir.path);
                    _showSnack(
                      'Сохранено в Загрузки: ${pluralize(saved, 'файл', 'файла', 'файлов')}',
                      isSuccess: true,
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.folder_copy_rounded, color: Color(0xFF3B82F6)),
                  title: const Text('Выбрать папку для сохранения...', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _startMoveItems(incoming);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.wifi_tethering_rounded, color: Color(0xFF0EA5E9)),
                  title: const Text('Отправить по Wi-Fi (QR)', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openWifiTransfer(incoming);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.lock_rounded, color: Color(0xFF7C3AED)),
                  title: const Text('Убрать в Личный Сейф', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    int hidden = 0;
                    for (final it in incoming) {
                      if (await _moveItemToVault(it)) hidden++;
                    }
                    if (hidden > 0) {
                      await _loadAllData();
                      _showSnack(
                        'Скрыто в Сейф: ${pluralize(hidden, 'файл', 'файла', 'файлов')}',
                        isSuccess: true,
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      _handlingExternalIntent = false;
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
    await _loadAudioPlaylists();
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
    await _checkPendingExternalIntent();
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

  Future<void> _loadAudioPlaylists() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      final file = File('$dir/provodnik_playlists.json');
      if (await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is List) {
          final loaded = <AudioPlaylist>[];
          for (final entry in raw) {
            if (entry is Map) {
              final pl = AudioPlaylist.fromJson(Map<String, dynamic>.from(entry));
              if (pl != null) loaded.add(pl);
            }
          }
          _audioPlaylists = loaded;
        }
      }
    } catch (_) {}
  }

  Future<void> _saveAudioPlaylists() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      await File('$dir/provodnik_playlists.json')
          .writeAsString(jsonEncode(_audioPlaylists.map((p) => p.toJson()).toList()));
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

  /// Быстрое обновление свободного места в шапке без полного сканирования файлов.
  Future<void> _refreshStorageVolumesFast() async {
    try {
      final volumes = await NativeBridge.getStorageVolumes();
      if (!mounted || volumes.isEmpty) return;
      final activeVol = _activeVolume != null &&
              volumes.any((v) => v.path == _activeVolume!.path)
          ? volumes.firstWhere((v) => v.path == _activeVolume!.path)
          : volumes.first;
      setState(() {
        _volumes = volumes;
        _activeVolume = activeVol;
      });
    } catch (_) {}
  }

  /// Мгновенное удаление объектов из всех списков UI без 10-секундного пересканирования памяти.
  /// Статистика томов, MediaStore и (при удалении папки) фоновый индекс обновляются асинхронно.
  void _applyFastRemoveFromState(
    Iterable<String> removedPaths, {
    bool hadDirectory = false,
    bool notifyMedia = true,
  }) {
    final pathList = removedPaths.where((p) => p.isNotEmpty).toList();
    if (pathList.isEmpty) return;
    final pathSet = pathList.toSet();

    bool isRemoved(String p) {
      if (pathSet.contains(p)) return true;
      if (hadDirectory) {
        for (final r in pathList) {
          if (p.startsWith('$r/')) return true;
        }
      }
      return false;
    }

    if (mounted) {
      setState(() {
        _currentEntries.removeWhere((e) => isRemoved(e.path));
        _dirFolderVisuals = buildSiblingFolderVisuals(
          _sortedItems(_currentEntries),
          _customFolderColors,
        );
        _indexedFiles.removeWhere((e) => isRemoved(e.path));
        _recentDownloads.removeWhere((e) => isRemoved(e.path));
        _cleanupCandidates.removeWhere((e) => isRemoved(e.path));
        _selectedPaths.removeWhere(isRemoved);
        _selectedCleanupPaths.removeWhere(isRemoved);
        _selectedDuplicatePaths.removeWhere(isRemoved);

        if (_duplicateGroups.isNotEmpty) {
          final updatedGroups = <DuplicateGroup>[];
          for (final g in _duplicateGroups) {
            final remaining = g.items.where((it) => !isRemoved(it.path)).toList();
            if (remaining.length >= 2) {
              updatedGroups.add(
                DuplicateGroup(
                  sha256: g.sha256,
                  sizeBytes: g.sizeBytes,
                  items: remaining,
                ),
              );
            }
          }
          _duplicateGroups = updatedGroups;
        }
      });
    }

    if (notifyMedia) {
      unawaited(NativeBridge.notifyMediaScanner(pathList));
    }
    unawaited(_refreshStorageVolumesFast());
    if (_tabIndex == 3 && _cleanupSubTab == 'treemap') {
      unawaited(_loadTreemapDirectory(_treemapPath));
    }
    if (hadDirectory) {
      unawaited(_scanAllVolumes(showFeedback: false, silent: true));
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
    final visuals = buildSiblingFolderVisuals(_sortedItems(items), _customFolderColors);
    setState(() {
      _currentPath = dirPath;
      _currentEntries = items;
      _dirFolderVisuals = visuals;
    });
  }

  Future<void> _scanAllVolumes({bool showFeedback = false, bool silent = false}) async {
    if (_isScanning) return;
    if (!silent) {
      setState(() {
        _isScanning = true;
        _scannedEntriesCount = 0;
      });
      // Даём интерфейсу отрисовать индикатор сканирования до обхода файлов
      await Future<void>.delayed(const Duration(milliseconds: 24));
    }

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
      _hasCompletedInitialScan = true;
    });

    // Подгружаем ID3-метаданные аудио в фоне для мгновенного поиска по исполнителю и названию
    final indexedAudio = indexed
        .where((e) => !e.isDirectory && e.category == FileCategory.audio)
        .toList();
    if (indexedAudio.isNotEmpty) {
      unawaited(_prefetchAudioMetaFor(indexedAudio));
    }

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

  FolderVisual? _folderVisualForItem(ExplorerItem item) {
    if (!item.isDirectory) return null;
    final cached = _dirFolderVisuals[item.path];
    if (cached != null) return cached;
    final base = folderVisualForName(item.name);
    final customKey = _customFolderColors[item.path];
    if (customKey != null) {
      return FolderVisual(
        icon: base.icon,
        colorKey: customKey,
        brandKind: base.brandKind,
      );
    }
    return base;
  }

  FolderColorPalette _colorForItem(
    ExplorerItem item, {
    FolderVisual? folderVisualOverride,
    FolderColorPalette? paletteOverride,
  }) {
    if (paletteOverride != null) return paletteOverride;
    if (item.isDirectory) {
      if (_customFolderColors.containsKey(item.path)) {
        return kPalette[_customFolderColors[item.path]!] ?? kPalette['indigo']!;
      }
      final fv = folderVisualOverride ?? _dirFolderVisuals[item.path] ?? folderVisualForName(item.name);
      return kPalette[fv.colorKey] ?? kPalette['indigo']!;
    }
    if (item.category == FileCategory.audio) {
      return audioGreenPaletteForPath(item.path);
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
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить ${pluralize(selected.length, 'объект', 'объекта', 'объектов')}?'),
        content: Text(
          'Выбрано: ${pluralize(selected.length, 'элемент', 'элемента', 'элементов')} (${formatBytes(totalBytes)}).\n\n'
          'Можно перенести в безопасную корзину (автоочистка через $_trashRetentionDays дн.) или удалить навсегда без возможности восстановления.',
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
      int moved = 0;
      bool hadDir = false;
      final movedPaths = <String>[];
      for (final item in selected) {
        if (await _moveItemToTrash(item, saveIndex: false)) {
          movedPaths.add(item.path);
          if (item.isDirectory) hadDir = true;
          moved++;
        }
      }
      if (moved > 0) {
        await _saveTrashIndex();
        _applyFastRemoveFromState(movedPaths, hadDirectory: hadDir, notifyMedia: true);
      } else {
        setState(() => _selectedPaths.clear());
      }
      _showSnack(
        'В корзине: ${pluralize(moved, 'объект', 'объекта', 'объектов')}',
        isSuccess: true,
      );
      return;
    }

    int deleted = 0;
    bool hadDir = false;
    final deletedPaths = <String>[];
    for (final item in selected) {
      try {
        if (item.isDirectory) {
          await Directory(item.path).delete(recursive: true);
          hadDir = true;
        } else {
          await File(item.path).delete();
        }
        deletedPaths.add(item.path);
        deleted++;
      } catch (_) {}
    }
    if (deletedPaths.isNotEmpty) {
      _applyFastRemoveFromState(deletedPaths, hadDirectory: hadDir, notifyMedia: true);
    } else {
      setState(() => _selectedPaths.clear());
    }
    _showSnack(
      deleted > 0
          ? 'Удалено навсегда: ${pluralize(deleted, 'объект', 'объекта', 'объектов')}'
          : 'Не удалось удалить выбранные объекты',
      isSuccess: deleted > 0,
      isError: deleted == 0,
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
                                : () {
                                    Navigator.pop(ctx);
                                    _extractZipWithProgressDialog(zipItem);
                                  },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFF59E0B),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.unarchive_rounded, size: 19),
                            label: const Text(
                              'Распаковать в 1 клик',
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
      },
    );
  }

  Future<void> _extractZipWithProgressDialog(ExplorerItem zipItem) async {
    if (_isWorkingZip || !mounted) return;
    _isWorkingZip = true;

    final folderBase = zipItem.name.toLowerCase().endsWith('.zip')
        ? zipItem.name.substring(0, zipItem.name.length - 4)
        : '${zipItem.name}_распаковано';
    final destDir = _resolveUniquePath(zipItem.parentPath, folderBase, true);
    final destFolderName = destDir.split('/').last;

    int pct = 0;
    int doneCount = 0;
    int totalCount = 0;
    String currentFile = 'Подготовка архива...';
    StateSetter? dialogSetState;
    bool dialogOpen = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => PopScope(
        canPop: false,
        child: StatefulBuilder(
          builder: (dialogCtx, setDlgState) {
            dialogSetState = setDlgState;
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              title: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: kPalette['amber']!.gradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.unarchive_rounded, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Распаковка архива',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                    ),
                  ),
                  Text(
                    '$pct%',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: Color(0xFFD97706),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    zipItem.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Папка: $destFolderName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: LinearProgressIndicator(
                      value: totalCount > 0 ? (pct / 100.0).clamp(0.0, 1.0) : null,
                      minHeight: 8,
                      color: const Color(0xFFD97706),
                      backgroundColor: const Color(0xFFD97706).withAlpha(35),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          currentFile,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                        ),
                      ),
                      if (totalCount > 0) ...[
                        const SizedBox(width: 8),
                        Text(
                          '$doneCount из $totalCount',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ).whenComplete(() => dialogOpen = false);

    final pollTimer = Timer.periodic(const Duration(milliseconds: 110), (_) async {
      final p = await NativeBridge.getExtractProgress();
      if (!dialogOpen || dialogSetState == null) return;
      final newPct = (p['percent'] as num?)?.toInt() ?? pct;
      final newDone = ((p['done'] ?? p['extractedCount']) as num?)?.toInt() ?? doneCount;
      final newTotal = ((p['total'] ?? p['totalCount']) as num?)?.toInt() ?? totalCount;
      final newFile = (p['currentFile'] as String?) ?? '';
      dialogSetState!(() {
        pct = newPct;
        doneCount = newDone;
        totalCount = newTotal;
        if (newFile.isNotEmpty) currentFile = newFile;
      });
    });

    Map<String, dynamic> res;
    try {
      res = await NativeBridge.extractZip(zipItem.path, destDir);
    } finally {
      pollTimer.cancel();
      _isWorkingZip = false;
      if (dialogOpen && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    if (!mounted) return;
    if (res['ok'] == true) {
      final count = (res['count'] as num?)?.toInt() ?? 0;
      await _loadAllData();
      _jumpToFolder(destDir);
      _showSnack(
        'Распаковано ${pluralize(count, 'файл', 'файла', 'файлов')} в «$destFolderName»',
        isSuccess: true,
      );
    } else {
      _showSnack(
        (res['error'] as String?) ?? 'Ошибка распаковки',
        isError: true,
      );
    }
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

  Future<void> _clearVaultPin() async {
    _vaultPinHash = null;
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir != null) {
        final f = File('$dir/provodnik_vault_pin.txt');
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
  }

  Future<bool> _ensureVaultAuthConfigured() async {
    if (_vaultPinHash != null) return true;
    _canUseBiometrics = await NativeBridge.canUseBiometrics();
    // Если PIN не установлен, но есть отпечаток пальца — Сейф защищён отпечатком без PIN!
    if (_canUseBiometrics) return true;
    if (!mounted) return false;
    final createdPin = await _showPinDialog(isSetup: true);
    if (createdPin == null) return false;
    await _saveVaultPin(createdPin);
    return true;
  }

  Future<bool> _moveItemToVault(ExplorerItem item) async {
    if (item.isDirectory) {
      _showSnack('В Сейф можно помещать файлы (фото, PDF, видео, документы)', isError: true);
      return false;
    }
    if (!await _ensureVaultAuthConfigured()) return false;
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
      unawaited(NativeBridge.notifyMediaScanner([item.path]));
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
    if (!await _ensureVaultAuthConfigured()) return;
    int moved = 0;
    final movedPaths = <String>[];
    for (final f in files) {
      if (await _moveItemToVault(f)) {
        moved++;
        movedPaths.add(f.path);
      }
    }
    if (movedPaths.isNotEmpty) {
      _applyFastRemoveFromState(movedPaths, hadDirectory: false, notifyMedia: false);
    } else {
      setState(() => _selectedPaths.clear());
    }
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
      if (mounted) {
        setState(() {
          _vaultItems.removeWhere((v) => v.id == item.id);
        });
      } else {
        _vaultItems.removeWhere((v) => v.id == item.id);
      }
      await _saveVaultIndex();
      if (_currentPath == item.originalParent) {
        await _loadDirectory(_currentPath);
      }
      unawaited(NativeBridge.notifyMediaScanner([targetPath]));
      unawaited(_refreshStorageVolumesFast());
      unawaited(_scanAllVolumes(showFeedback: false, silent: true));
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
      unawaited(_refreshStorageVolumesFast());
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
                      const SizedBox(
                        width: 60,
                        height: 48,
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

  Future<bool> _showVaultAuthSettings() async {
    _canUseBiometrics = await NativeBridge.canUseBiometrics();
    if (!mounted) return false;

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final hasPin = _vaultPinHash != null;
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF151B28) : Colors.white,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.grey.withAlpha(90),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                const Text(
                  'Способ входа в Сейф',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  hasPin
                      ? 'Сейчас активен вход только по PIN-коду (отпечаток отключён).'
                      : 'Сейчас активен вход только по отпечатку пальца (PIN не установлен).',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                ),
                const SizedBox(height: 14),
                // Вариант 1: только отпечаток пальца
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: !hasPin
                          ? const Color(0xFF7C3AED)
                          : Colors.grey.withAlpha(45),
                      width: !hasPin ? 1.8 : 1,
                    ),
                  ),
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF7C3AED).withAlpha(28),
                    child: const Icon(
                      Icons.fingerprint_rounded,
                      color: Color(0xFF7C3AED),
                    ),
                  ),
                  title: const Text(
                    'Только по отпечатку пальца',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                  ),
                  subtitle: Text(
                    _canUseBiometrics
                        ? (!hasPin
                            ? 'Активно • система сразу запрашивает палец'
                            : 'Удалить PIN-код и входить сразу по отпечатку')
                        : 'Отпечаток не настроен в системе Android',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: !hasPin
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF7C3AED))
                      : null,
                  enabled: _canUseBiometrics && hasPin,
                  onTap: () => Navigator.pop(ctx, 'fingerprint'),
                ),
                const SizedBox(height: 10),
                // Вариант 2: только PIN-код
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: hasPin
                          ? const Color(0xFF4F46E5)
                          : Colors.grey.withAlpha(45),
                      width: hasPin ? 1.8 : 1,
                    ),
                  ),
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF4F46E5).withAlpha(28),
                    child: const Icon(
                      Icons.pin_rounded,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                  title: Text(
                    hasPin ? 'Изменить PIN-код' : 'Только по PIN-коду',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                  ),
                  subtitle: Text(
                    hasPin
                        ? 'Активно • вход только по 4-значному PIN'
                        : 'Задать PIN-код и отключить вход по отпечатку',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: hasPin
                      ? const Icon(Icons.check_circle_rounded, color: Color(0xFF4F46E5))
                      : null,
                  onTap: () => Navigator.pop(ctx, 'pin'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || action == null) return false;
    if (action == 'fingerprint') {
      final ok = await NativeBridge.authenticateBiometric(
        title: 'Вход по отпечатку',
        subtitle: 'Приложите палец, чтобы отключить PIN-код',
        negativeText: 'Отмена',
      );
      if (!ok || !mounted) return false;
      await _clearVaultPin();
      _showSnack('Вход в Сейф: только по отпечатку пальца', isSuccess: true);
      return true;
    }
    if (action == 'pin') {
      final pin = await _showPinDialog(isSetup: true);
      if (pin == null || !mounted) return false;
      await _saveVaultPin(pin);
      _showSnack('Вход в Сейф: только по PIN-коду', isSuccess: true);
      return true;
    }
    return false;
  }

  Future<void> _openVaultFlow() async {
    _canUseBiometrics = await NativeBridge.canUseBiometrics();
    if (!mounted) return;

    // Строго взаимоисключающая логика входа:
    // • Если PIN-код установлен → вход ТОЛЬКО по PIN-коду (без отпечатка).
    // • Если PIN-код НЕ установлен → вход ТОЛЬКО по отпечатку пальца (сразу запрос пальца).
    if (_vaultPinHash != null) {
      final res = await _showPinDialog(isSetup: false);
      if (res == null) return;
    } else {
      if (_canUseBiometrics) {
        final unlocked = await NativeBridge.authenticateBiometric(
          title: 'Личный Сейф',
          subtitle: 'Приложите палец для входа в Сейф',
          negativeText: 'Отмена',
        );
        if (!unlocked) return;
      } else {
        // На устройстве нет биометрии — предлагаем задать PIN-код
        final wantPin = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Отпечаток не настроен'),
            content: const Text(
              'На этом устройстве не добавлен отпечаток пальца. Вы можете добавить его в настройках Android или задать PIN-код для Сейфа.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Задать PIN'),
              ),
            ],
          ),
        );
        if (wantPin != true || !mounted) return;
        final newPin = await _showPinDialog(isSetup: true);
        if (newPin == null) return;
        await _saveVaultPin(newPin);
        if (!mounted) return;
        _showSnack('PIN-код для Сейфа установлен', isSuccess: true);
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
          getHasPin: () => _vaultPinHash != null,
          onManageAuth: _showVaultAuthSettings,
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
    _audioTimer?.cancel();
    _audioPolling = false;
    final res = await NativeBridge.audioPlay(item.path);
    if (!mounted) return;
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
    _audioTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (_audioPolling || !mounted) return;
      _audioPolling = true;
      try {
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
          _audioDurationMs =
              (st['durationMs'] as num?)?.toInt() ?? _audioDurationMs;
        });
      } finally {
        _audioPolling = false;
      }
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
      if (mounted) setState(() => _audioPlaying = false);
    } else {
      await NativeBridge.audioResume();
      if (mounted) setState(() => _audioPlaying = true);
    }
  }

  Future<void> _seekAudio(int ms) async {
    final clamped = ms.clamp(0, _audioDurationMs > 0 ? _audioDurationMs : 0);
    await NativeBridge.audioSeek(clamped);
    if (mounted) setState(() => _audioPositionMs = clamped);
  }

  Future<void> _stopAudio() async {
    _audioTimer?.cancel();
    _audioPolling = false;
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
                    _applyFastRemoveFromState(
                      [item.path],
                      hadDirectory: item.isDirectory,
                      notifyMedia: true,
                    );
                    _showSnack('Скрыто в Сейф: ${item.name}', isSuccess: true);
                  }
                  return ok;
                },
          onDelete: (item) async {
            if (isVault) return false;
            final ok = await _moveItemToTrash(item);
            if (ok) {
              _applyFastRemoveFromState(
                [item.path],
                hadDirectory: item.isDirectory,
                notifyMedia: true,
              );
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
    if (item.extension == 'pdf') {
      await _openPdfViewer(item);
      return;
    }
    if (isDocumentReadable(item.extension)) {
      await _openDocumentViewer(item);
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

  Future<bool> _moveItemToTrash(ExplorerItem item, {bool saveIndex = true}) async {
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

      // Сначала мгновенно переносим (rename — O(1)), без ожидания рекурсивного подсчёта размера папки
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

      final initialBytes = item.isDirectory ? item.sizeBytes : item.sizeBytes;
      final trashEntry = TrashItem(
        id: id,
        trashPath: destPath,
        originalPath: item.path,
        originalParent: item.parentPath,
        name: item.name,
        isDirectory: item.isDirectory,
        sizeBytes: initialBytes,
        deletedAt: DateTime.now(),
        category: item.category,
      );
      _trashItems.insert(0, trashEntry);
      if (saveIndex) {
        await _saveTrashIndex();
      }

      // Для папок точный вес досчитываем в фоне, не задерживая UI
      if (item.isDirectory && initialBytes <= 0) {
        unawaited(() async {
          try {
            final computed = await _computeEntitySize(destPath, true);
            final idx = _trashItems.indexWhere((t) => t.id == id);
            if (idx != -1 && computed > 0) {
              final cur = _trashItems[idx];
              _trashItems[idx] = TrashItem(
                id: cur.id,
                trashPath: cur.trashPath,
                originalPath: cur.originalPath,
                originalParent: cur.originalParent,
                name: cur.name,
                isDirectory: cur.isDirectory,
                sizeBytes: computed,
                deletedAt: cur.deletedAt,
                category: cur.category,
              );
              await _saveTrashIndex();
              if (mounted) setState(() {});
            }
          } catch (_) {}
        }());
      }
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
      if (mounted) {
        setState(() {
          _trashItems.removeWhere((t) => t.id == item.id);
        });
      } else {
        _trashItems.removeWhere((t) => t.id == item.id);
      }
      await _saveTrashIndex();
      if (_currentPath == item.originalParent) {
        await _loadDirectory(_currentPath);
      }
      unawaited(NativeBridge.notifyMediaScanner([targetPath]));
      unawaited(_refreshStorageVolumesFast());
      unawaited(_scanAllVolumes(showFeedback: false, silent: true));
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
      if (mounted) {
        setState(() {
          _trashItems.removeWhere((t) => t.id == item.id);
          _totalFreedBytesSession += item.sizeBytes;
        });
      } else {
        _trashItems.removeWhere((t) => t.id == item.id);
        _totalFreedBytesSession += item.sizeBytes;
      }
      await _saveTrashIndex();
      unawaited(_refreshStorageVolumesFast());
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
    if (mounted) {
      setState(() {
        _trashItems.clear();
        _totalFreedBytesSession += totalBytes;
      });
    } else {
      _trashItems.clear();
      _totalFreedBytesSession += totalBytes;
    }
    await _saveTrashIndex();
    unawaited(_refreshStorageVolumesFast());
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
          '${pluralize(targets.length, 'дубликат', 'дубликата', 'дубликатов')} (${formatBytes(totalBytes)}) будут перенесены в безопасную корзину. Оригиналы останутся нетронутыми.',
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
    final movedPaths = <String>[];
    for (final item in targets) {
      final ok = await _moveItemToTrash(item, saveIndex: false);
      if (ok) {
        moved++;
        movedPaths.add(item.path);
      }
    }
    if (moved > 0) {
      await _saveTrashIndex();
      _applyFastRemoveFromState(movedPaths, hadDirectory: false, notifyMedia: true);
    } else {
      setState(() => _selectedDuplicatePaths.clear());
    }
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
    final rawDirs = <Map<String, dynamic>>[];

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
                rawDirs.add({
                  'path': entity.path,
                  'name': name,
                  'bytes': folderBytes,
                  'count': count,
                  'modified': stat.modified,
                });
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

    if (rawDirs.isNotEmpty) {
      final dirExplorerItems = rawDirs
          .map(
            (d) => ExplorerItem(
              path: d['path'] as String,
              name: d['name'] as String,
              parentPath: dirPath,
              isDirectory: true,
              sizeBytes: d['bytes'] as int,
              modified: d['modified'] as DateTime,
              category: FileCategory.folder,
            ),
          )
          .toList();
      final siblingVisuals = buildSiblingFolderVisuals(dirExplorerItems, _customFolderColors);
      for (final d in rawDirs) {
        final path = d['path'] as String;
        final name = d['name'] as String;
        final visual = siblingVisuals[path] ?? folderVisualForName(name);
        nodes.add(TreemapNode(
          path: path,
          name: name,
          sizeBytes: d['bytes'] as int,
          isDirectory: true,
          category: FileCategory.folder,
          palette: kPalette[visual.colorKey] ?? kPalette['indigo']!,
          folderVisual: visual,
          fileCount: d['count'] as int,
        ));
      }
    }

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
          '«${item.name}» будет перенесён в безопасную корзину с автоочисткой через $_trashRetentionDays дн. Вы сможете вернуть его в исходную папку одним нажатием.',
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
        _applyFastRemoveFromState(
          [item.path],
          hadDirectory: item.isDirectory,
          notifyMedia: true,
        );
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
      _applyFastRemoveFromState(
        [item.path],
        hadDirectory: item.isDirectory,
        notifyMedia: true,
      );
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
            visualDensity: const VisualDensity(vertical: -2.4),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            leading: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withAlpha(28),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            title: Text(
              title,
              style: TextStyle(
                fontSize: 16.8,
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
                      FileThumbnailWidget(item: item, palette: pal, size: 44, borderRadius: 12),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}',
                              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 14),
                  if (item.isDirectory)
                    actionTile(
                      icon: Icons.folder_open_rounded,
                      color: const Color(0xFF8B5CF6),
                      title: 'Открыть папку',
                      onTap: () {
                        Navigator.pop(ctx);
                        _openItem(item);
                      },
                    ),
                  if (!item.isDirectory && item.extension == 'pdf')
                    actionTile(
                      icon: Icons.picture_as_pdf_rounded,
                      color: const Color(0xFFE11D48),
                      title: 'Читать PDF здесь',
                      onTap: () {
                        Navigator.pop(ctx);
                        _openPdfViewer(item);
                      },
                    ),
                  if (!item.isDirectory && isDocumentReadable(item.extension))
                    actionTile(
                      icon: Icons.menu_book_rounded,
                      color: const Color(0xFF3B82F6),
                      title: 'Читать документ',
                      onTap: () {
                        Navigator.pop(ctx);
                        _openDocumentViewer(item);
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
                  if (!item.isDirectory && item.extension == 'zip') ...[
                    actionTile(
                      icon: Icons.unarchive_rounded,
                      color: const Color(0xFFD97706),
                      title: 'Распаковать в 1 клик',
                      onTap: () {
                        Navigator.pop(ctx);
                        _extractZipWithProgressDialog(item);
                      },
                    ),
                    actionTile(
                      icon: Icons.folder_zip_rounded,
                      color: const Color(0xFFF59E0B),
                      title: 'Содержимое ZIP-архива',
                      onTap: () {
                        Navigator.pop(ctx);
                        _showZipInspectorSheet(item);
                      },
                    ),
                  ],
                  if (!item.isDirectory && isTextPreviewable(item.extension))
                    actionTile(
                      icon: Icons.menu_book_rounded,
                      color: const Color(0xFF3B82F6),
                      title: 'Читать документ',
                      onTap: () {
                        Navigator.pop(ctx);
                        _openDocumentViewer(item);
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
                          _applyFastRemoveFromState(
                            [item.path],
                            hadDirectory: false,
                            notifyMedia: false,
                          );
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
                  if (!item.isDirectory)
                    actionTile(
                      icon: Icons.wifi_tethering_rounded,
                      color: const Color(0xFF0EA5E9),
                      title: 'Отправить по Wi-Fi (QR)',
                      onTap: () {
                        Navigator.pop(ctx);
                        _openWifiTransfer([item]);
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
    bool playingVideoInline = false;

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

            Future<void> startInlineVideo() async {
              if (_audioItem != null) {
                await _stopAudio();
              }
              setModalState(() {
                playingVideoInline = true;
              });
            }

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
            } else if (item.category == FileCategory.video) {
              if (playingVideoInline) {
                previewBox = ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: InlineVideoPlayerWidget(
                    path: item.path,
                    title: item.name,
                    height: 230,
                  ),
                );
              } else {
                previewBox = GestureDetector(
                  onTap: startInlineVideo,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: SizedBox(
                      width: double.infinity,
                      height: 230,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (largeThumb != null)
                            Image.memory(
                              largeThumb,
                              width: double.infinity,
                              height: 230,
                              fit: BoxFit.cover,
                            )
                          else
                            Container(
                              decoration: BoxDecoration(
                                gradient: kPalette['violet']!.gradient,
                              ),
                              child: const Center(
                                child: Icon(
                                  Icons.movie_rounded,
                                  color: Colors.white54,
                                  size: 64,
                                ),
                              ),
                            ),
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withAlpha(35),
                                  Colors.black.withAlpha(110),
                                ],
                              ),
                            ),
                          ),
                          Center(
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                color: Colors.black.withAlpha(155),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withAlpha(210),
                                  width: 2,
                                ),
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 42,
                              ),
                            ),
                          ),
                          Positioned(
                            left: 12,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withAlpha(145),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.play_circle_outline_rounded,
                                    color: Colors.white,
                                    size: 14,
                                  ),
                                  SizedBox(width: 5),
                                  Text(
                                    'Нажмите Play для просмотра здесь',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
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
            } else if (item.extension == 'pdf' && largeThumb != null) {
              previewBox = GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  _openPdfViewer(item);
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      Container(
                        width: double.infinity,
                        color: Colors.white,
                        constraints: const BoxConstraints(maxHeight: 280),
                        child: Image.memory(largeThumb, fit: BoxFit.contain),
                      ),
                      Positioned(
                        bottom: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A).withAlpha(190),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.menu_book_rounded, color: Colors.white, size: 15),
                              SizedBox(width: 6),
                              Text(
                                'Нажмите, чтобы читать PDF здесь',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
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
                child: SingleChildScrollView(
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
                                  isMarked
                                      ? Icons.remove_done_rounded
                                      : Icons.check_circle_outline_rounded,
                                  size: 18,
                                ),
                                label: Text(isMarked ? 'Снять отметку' : 'На удаление'),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          if (item.category == FileCategory.video) ...[
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () {
                                  if (playingVideoInline) {
                                    setModalState(() => playingVideoInline = false);
                                  } else {
                                    startInlineVideo();
                                  }
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: playingVideoInline
                                      ? const Color(0xFF475569)
                                      : const Color(0xFF8B5CF6),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: Icon(
                                  playingVideoInline
                                      ? Icons.stop_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 19,
                                ),
                                label: Text(playingVideoInline ? 'Остановить' : 'Смотреть'),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ] else if (item.category == FileCategory.image) ...[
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
                          ] else if (item.extension == 'pdf') ...[
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _openPdfViewer(item);
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFE11D48),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.menu_book_rounded, size: 18),
                                label: const Text('Читать PDF'),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ] else if (isDocumentReadable(item.extension)) ...[
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _openDocumentViewer(item);
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF3B82F6),
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.menu_book_rounded, size: 18),
                                label: const Text('Читать'),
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
                              icon: const Icon(Icons.share_rounded, size: 16, color: Color(0xFF10B981)),
                              label: const Text('Поделиться', style: TextStyle(fontSize: 12)),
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
                              icon: const Icon(Icons.drive_file_move_rounded, size: 16, color: Color(0xFF3B82F6)),
                              label: const Text('Переместить', style: TextStyle(fontSize: 12)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _openWifiTransfer([item]);
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.wifi_tethering_rounded, size: 16, color: Color(0xFF0EA5E9)),
                            label: const Text('Wi-Fi', style: TextStyle(fontSize: 12)),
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
                                  _applyFastRemoveFromState(
                                    [item.path],
                                    hadDirectory: false,
                                    notifyMedia: false,
                                  );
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
                              label: const Text(
                                'Удалить',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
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
    bool hadDir = false;
    final movedPaths = <String>[];
    for (final item in selectedItems) {
      final ok = await _moveItemToTrash(item, saveIndex: false);
      if (ok) {
        movedCount++;
        freedBytes += item.sizeBytes;
        movedPaths.add(item.path);
        if (item.isDirectory) hadDir = true;
      }
    }

    _totalFreedBytesSession += freedBytes;
    if (movedCount > 0) {
      await _saveTrashIndex();
      _applyFastRemoveFromState(movedPaths, hadDirectory: hadDir, notifyMedia: true);
    } else {
      setState(() => _selectedCleanupPaths.clear());
    }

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
              onChanged: (v) {
                final trimmed = v.trim();
                setState(() => _searchQuery = trimmed);
                if (trimmed.isNotEmpty) {
                  final audioList = _indexedFiles
                      .where((e) => !e.isDirectory && e.category == FileCategory.audio)
                      .toList();
                  if (audioList.isNotEmpty) {
                    unawaited(_prefetchAudioMetaFor(audioList));
                  }
                }
              },
              decoration: InputDecoration(
                hintText: 'Поиск файлов, папок, аудио и видео...',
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

    return RefreshIndicator(
      onRefresh: _loadAllData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          // Карточки накопителей (Внутренняя память + SD-карта — открываются тапом по всей карточке)
          ..._volumes.map((vol) {
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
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
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(24),
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () {
                    setState(() {
                      _activeVolume = vol;
                      _tabIndex = 1;
                      _activeCategoryFilter = null;
                      _activeTagFilterId = null;
                    });
                    _loadDirectory(vol.path);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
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
                            Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.grey.shade400,
                              size: 24,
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
                  ),
                ),
              ),
            );
          }),

          // Баннер Умной очистки (с индикатором сканирования до завершения анализа и спокойным благородным цветом)
          Builder(
            builder: (_) {
              final scanningNow = _isScanning || !_hasCompletedInitialScan;
              final hasJunk = !scanningNow && _cleanupCandidates.isNotEmpty;
              final bannerColors = scanningNow
                  ? const [Color(0xFF3E506B), Color(0xFF53698A)]
                  : hasJunk
                      ? const [Color(0xFF58538E), Color(0xFF7B6298)]
                      : const [Color(0xFF347673), Color(0xFF4B8E85)];
              final shadowColor = scanningNow
                  ? const Color(0xFF3E506B)
                  : hasJunk
                      ? const Color(0xFF58538E)
                      : const Color(0xFF347673);

              return GestureDetector(
                onTap: () => setState(() => _tabIndex = 3),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.only(bottom: 18),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: bannerColors,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: shadowColor.withAlpha(48),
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
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white.withAlpha(44),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: scanningNow
                                ? const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.6,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    hasJunk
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
                                  scanningNow
                                      ? 'Сканирование данных...'
                                      : hasJunk
                                          ? 'Можно освободить ${formatBytes(cleanupBytes)}'
                                          : 'Память в порядке!',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  scanningNow
                                      ? (_scannedEntriesCount > 0
                                          ? 'Проверено $_scannedEntriesCount файлов • Подождите результата'
                                          : 'Идёт анализ памяти и кеша • Подождите...')
                                      : hasJunk
                                          ? '${pluralize(_cleanupCandidates.length, 'кандидат', 'кандидата', 'кандидатов')} на очистку • С превью и подтверждением'
                                          : 'Давно неиспользуемых и временных файлов не найдено',
                                  style: TextStyle(
                                    color: Colors.white.withAlpha(228),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, color: Colors.white),
                        ],
                      ),
                      if (scanningNow) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            minHeight: 4,
                            backgroundColor: Colors.white.withAlpha(45),
                            valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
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
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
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
                            size: 20,
                          ),
                        ),
                        const SizedBox(height: 5),
                        const FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Карта',
                            maxLines: 1,
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5),
                          ),
                        ),
                        Text(
                          'Treemap',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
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
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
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
                            size: 20,
                          ),
                        ),
                        const SizedBox(height: 5),
                        const FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Дубликаты',
                            maxLines: 1,
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5),
                          ),
                        ),
                        Text(
                          'SHA-256',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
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
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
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
                            size: 19,
                          ),
                        ),
                        const SizedBox(height: 5),
                        const FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Сейф',
                            maxLines: 1,
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5),
                          ),
                        ),
                        Text(
                          _vaultItems.isEmpty ? 'PIN / Палец' : '${_vaultItems.length} скрыто',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),

          // Быстрый доступ: Wi-Fi Передатчик (QR) и Временная шкала (по дням)
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => _openWifiTransfer([]),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF0EA5E9).withAlpha(75)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            gradient: kPalette['cyan']!.gradient,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.wifi_tethering_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Wi-Fi обмен',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                              Text(
                                'С ПК по QR-коду',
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
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: _openTimelineScreen,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFF59E0B).withAlpha(80)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            gradient: kPalette['amber']!.gradient,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.calendar_month_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'По датам',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                              Text(
                                'Временная шкала',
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
                  padding: const EdgeInsets.all(10),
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
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: pal.primary.withAlpha(34),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(
                              iconForCategory(c.$1),
                              color: pal.primary,
                              size: 25,
                            ),
                          ),
                          Text(
                            '${items.length}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: pal.primary,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              c.$2,
                              maxLines: 1,
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Text(
                            formatBytes(bytes),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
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

  String _artistNameForAudio(ExplorerItem item) {
    final meta = _audioMetaCache[item.path];
    if (meta != null && meta.artist.isNotEmpty) return meta.artist;
    final dot = item.name.lastIndexOf('.');
    final base = dot > 0 ? item.name.substring(0, dot) : item.name;
    final sep = base.indexOf(' - ');
    if (sep > 1 && sep < 42) return base.substring(0, sep).trim();
    return 'Неизвестный исполнитель';
  }

  Future<void> _prefetchAudioMetaFor(List<ExplorerItem> audioItems) async {
    final missing = audioItems
        .where((e) => !e.isDirectory && e.category == FileCategory.audio && !_audioMetaCache.containsKey(e.path))
        .map((e) => e.path)
        .toList();
    if (missing.isEmpty) return;
    const batch = 40;
    for (int i = 0; i < missing.length; i += batch) {
      if (!mounted) return;
      final chunk = missing.sublist(i, math.min(i + batch, missing.length));
      final res = await NativeBridge.getAudioMetadataBatch(chunk);
      if (!mounted) return;
      setState(() {
        res.forEach((p, m) {
          _audioMetaCache[p] = AudioTrackMeta(
            artist: ((m['artist'] as String?) ?? '').trim(),
            title: ((m['title'] as String?) ?? '').trim(),
            album: ((m['album'] as String?) ?? '').trim(),
            durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
            artPath: ((m['artPath'] as String?) ?? '').trim(),
          );
        });
      });
    }
  }

  List<ExplorerItem> _sortedItems(List<ExplorerItem> source) {
    final list = List<ExplorerItem>.from(source);
    list.sort((a, b) {
      if (a.isDirectory && !b.isDirectory) return -1;
      if (!a.isDirectory && b.isDirectory) return 1;
      if (_sortBy == 'artist' &&
          a.category == FileCategory.audio &&
          b.category == FileCategory.audio) {
        final aa = _artistNameForAudio(a).toLowerCase();
        final ba = _artistNameForAudio(b).toLowerCase();
        const unk = 'неизвестный исполнитель';
        if (aa == unk && ba != unk) return 1;
        if (aa != unk && ba == unk) return -1;
        final cmp = aa.compareTo(ba);
        if (cmp != 0) return cmp;
      }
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

    // Чередующиеся контрастные цвета для папок и разные оттенки зелёного для аудио без обложки
    final displayFolderVisuals = buildSiblingFolderVisuals(items, _customFolderColors);
    final displayAudioPalettes = buildAudioPalettesForList(items);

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
                  if (_activeCategoryFilter == FileCategory.audio)
                    TextButton.icon(
                      onPressed: _openAudioLibrary,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withAlpha(36),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.queue_music_rounded, size: 17),
                      label: const Text(
                        'Плейлисты',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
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
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (_activeCategoryFilter == FileCategory.audio ||
                          items.any((e) => !e.isDirectory && e.category == FileCategory.audio))
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            selected: _sortBy == 'artist',
                            label: const Text('Исполнитель', style: TextStyle(fontSize: 12)),
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) {
                              setState(() => _sortBy = 'artist');
                              _prefetchAudioMetaFor(items);
                            },
                          ),
                        ),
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
                    ],
                  ),
                ),
              ),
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
                            folderVisualOverride: displayFolderVisuals[items[i].path],
                            paletteOverride: displayAudioPalettes[items[i].path],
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
                            folderVisualOverride: displayFolderVisuals[items[i].path],
                            paletteOverride: displayAudioPalettes[items[i].path],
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
    FolderVisual? folderVisualOverride,
    FolderColorPalette? paletteOverride,
  }) {
    final fv = folderVisualOverride ?? _folderVisualForItem(item);
    final pal = _colorForItem(
      item,
      folderVisualOverride: fv,
      paletteOverride: paletteOverride,
    );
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
                      folderVisual: fv,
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
              padding: const EdgeInsets.fromLTRB(9, 6, 9, 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                  ),
                  const SizedBox(height: 1.5),
                  Text(
                    item.isDirectory
                        ? formatDateRu(item.modified)
                        : '${formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.2, color: Colors.grey.shade500),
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
    FolderVisual? folderVisualOverride,
    FolderColorPalette? paletteOverride,
    String? subtitleOverride,
  }) {
    final fv = folderVisualOverride ?? _folderVisualForItem(item);
    final pal = _colorForItem(
      item,
      folderVisualOverride: fv,
      paletteOverride: paletteOverride,
    );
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
                    folderVisual: fv,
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
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                    ),
                    const SizedBox(height: 2.5),
                    Text(
                      subtitleOverride ??
                          (showPath
                              ? '${_formatReadablePath(item.parentPath)} • ${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)}'
                              : '${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.0, color: Colors.grey.shade500),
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
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(50),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Icon(
                        Icons.download_done_rounded,
                        color: Colors.white,
                        size: 25,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isSortingDownloads ? null : _showSortDownloadsSheet,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0284C7),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    icon: _isSortingDownloads
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_fix_high_rounded, size: 19),
                    label: const Text(
                      'Разобрать Загрузки',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_lastDownloadSortMoves.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1B2333) : const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withAlpha(120),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.history_rounded,
                    color: Color(0xFFD97706),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Разложено ${pluralize(_lastDownloadSortMoves.length, 'файл', 'файла', 'файлов')} по папкам',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _isSortingDownloads ? null : _undoLastDownloadSort,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFB45309),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: const Text(
                      'Отменить разбор',
                      style: TextStyle(fontWeight: FontWeight.w900),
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

  /* =========================================================================
     УМНЫЙ РАЗБОР ЗАГРУЗОК В 1 КЛИК (С ПРЕДПРОСМОТРОМ И ОТМЕНОЙ)
     ========================================================================= */

  String _resolveDownloadsDirPath() {
    final activeRoot = _activeVolume?.path ?? '/storage/emulated/0';
    final candidate = '$activeRoot/Download';
    if (Directory(candidate).existsSync()) return candidate;
    return '/storage/emulated/0/Download';
  }

  ({String folderName, String colorKey, IconData icon}) _downloadGroupMeta(
    FileCategory category,
  ) {
    switch (category) {
      case FileCategory.image:
        return (
          folderName: 'Фото и скриншоты',
          colorKey: 'rose',
          icon: Icons.photo_library_rounded,
        );
      case FileCategory.video:
        return (
          folderName: 'Видео',
          colorKey: 'violet',
          icon: Icons.movie_rounded,
        );
      case FileCategory.doc:
        return (
          folderName: 'Документы и чеки',
          colorKey: 'blue',
          icon: Icons.description_rounded,
        );
      case FileCategory.audio:
        return (
          folderName: 'Музыка и аудио',
          colorKey: 'emerald',
          icon: Icons.music_note_rounded,
        );
      case FileCategory.archive:
        return (
          folderName: 'Архивы',
          colorKey: 'amber',
          icon: Icons.folder_zip_rounded,
        );
      case FileCategory.apk:
        return (
          folderName: 'Приложения APK',
          colorKey: 'orange',
          icon: Icons.android_rounded,
        );
      case FileCategory.other:
      case FileCategory.folder:
      case FileCategory.junk:
        return (
          folderName: 'Прочее',
          colorKey: 'slate',
          icon: Icons.insert_drive_file_rounded,
        );
    }
  }

  String _uniqueTargetPathInDir(String dirPath, String fileName) {
    var candidate = '$dirPath/$fileName';
    if (!File(candidate).existsSync() && !Directory(candidate).existsSync()) {
      return candidate;
    }
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    int idx = 1;
    while (File('$dirPath/$base ($idx)$ext').existsSync() ||
        Directory('$dirPath/$base ($idx)$ext').existsSync()) {
      idx++;
    }
    return '$dirPath/$base ($idx)$ext';
  }

  Future<bool> _moveSingleFileSafe(String fromPath, String toPath) async {
    try {
      final src = File(fromPath);
      if (!await src.exists()) return false;
      try {
        await src.rename(toPath);
        return true;
      } catch (_) {
        await src.copy(toPath);
        await src.delete();
        return true;
      }
    } catch (_) {
      return false;
    }
  }

  Future<void> _showSortDownloadsSheet() async {
    final downloadPath = _resolveDownloadsDirPath();
    final dir = Directory(downloadPath);
    if (!await dir.exists()) {
      _showSnack('Папка Загрузки не найдена', isError: true);
      return;
    }

    final looseFiles = <ExplorerItem>[];
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.path.split('/').last;
        if (name.startsWith('.')) continue;
        try {
          final stat = await entity.stat();
          final cat = detectCategory(name, false);
          looseFiles.add(
            ExplorerItem(
              path: entity.path,
              name: name,
              parentPath: downloadPath,
              isDirectory: false,
              sizeBytes: stat.size,
              modified: stat.modified,
              category: cat,
              isDownload: true,
            ),
          );
        } catch (_) {}
      }
    } catch (_) {}

    if (!mounted) return;
    if (looseFiles.isEmpty) {
      _showSnack('В корне папки Загрузки всё уже разложено!', isSuccess: true);
      return;
    }

    final groups = <String, List<ExplorerItem>>{};
    final groupMeta =
        <String, ({String folderName, String colorKey, IconData icon})>{};
    for (final item in looseFiles) {
      final meta = _downloadGroupMeta(item.category);
      groups.putIfAbsent(meta.folderName, () => []).add(item);
      groupMeta[meta.folderName] = meta;
    }
    final orderedKeys = groups.keys.toList()
      ..sort((a, b) => groups[b]!.length.compareTo(groups[a]!.length));
    final enabledGroups = Set<String>.from(orderedKeys);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final selectedCount = orderedKeys
                .where(enabledGroups.contains)
                .fold<int>(0, (sum, k) => sum + groups[k]!.length);
            final selectedBytes = orderedKeys
                .where(enabledGroups.contains)
                .fold<int>(
                  0,
                  (sum, k) =>
                      sum + groups[k]!.fold<int>(0, (s, f) => s + f.sizeBytes),
                );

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
                    const Text(
                      'Умный разбор Загрузок',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Будет разложено ${pluralize(selectedCount, 'файл', 'файла', 'файлов')} (${formatBytes(selectedBytes)}) по ${enabledGroups.length} цветным папкам. Всегда можно отменить в 1 клик.',
                      style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                    ),
                    const SizedBox(height: 14),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(ctx).size.height * 0.48,
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: orderedKeys.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final key = orderedKeys[i];
                          final meta = groupMeta[key]!;
                          final list = groups[key]!;
                          final pal = kPalette[meta.colorKey] ?? kPalette['indigo']!;
                          final enabled = enabledGroups.contains(key);
                          final bytes =
                              list.fold<int>(0, (s, e) => s + e.sizeBytes);

                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1A202E)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: enabled
                                    ? pal.primary.withAlpha(110)
                                    : Colors.grey.withAlpha(50),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        gradient: pal.gradient,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        meta.icon,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            meta.folderName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14,
                                            ),
                                          ),
                                          Text(
                                            '${pluralize(list.length, 'файл', 'файла', 'файлов')} • ${formatBytes(bytes)}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: Colors.grey.shade500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Checkbox(
                                      value: enabled,
                                      activeColor: pal.primary,
                                      onChanged: (v) {
                                        setModalState(() {
                                          if (v == true) {
                                            enabledGroups.add(key);
                                          } else {
                                            enabledGroups.remove(key);
                                          }
                                        });
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 44,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: list.length.clamp(0, 6),
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(width: 6),
                                    itemBuilder: (_, idx) {
                                      final f = list[idx];
                                      return FileThumbnailWidget(
                                        item: f,
                                        palette: pal,
                                        size: 44,
                                        borderRadius: 10,
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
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
                              padding: const EdgeInsets.symmetric(vertical: 13),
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
                            onPressed: selectedCount == 0
                                ? null
                                : () => Navigator.pop(ctx, true),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                            label: Text(
                              'Разложить ($selectedCount)',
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

    if (confirmed != true || enabledGroups.isEmpty) return;

    setState(() => _isSortingDownloads = true);
    final moves = <({String from, String to})>[];
    final createdDirs = <String>[];
    final scanPaths = <String>[];

    try {
      for (final key in orderedKeys) {
        if (!enabledGroups.contains(key)) continue;
        final meta = groupMeta[key]!;
        final targetDirPath = '$downloadPath/${meta.folderName}';
        final targetDir = Directory(targetDirPath);
        if (!await targetDir.exists()) {
          await targetDir.create(recursive: true);
          createdDirs.add(targetDirPath);
        }
        _customFolderColors[targetDirPath] = meta.colorKey;

        for (final item in groups[key]!) {
          final destPath = _uniqueTargetPathInDir(targetDirPath, item.name);
          final moved = await _moveSingleFileSafe(item.path, destPath);
          if (moved) {
            _remapMetadataOnMove(item.path, destPath, false);
            moves.add((from: item.path, to: destPath));
            scanPaths.add(item.path);
            scanPaths.add(destPath);
          }
        }
      }
      await _saveCustomColors();
      if (scanPaths.isNotEmpty) {
        await NativeBridge.notifyMediaScanner(scanPaths);
      }
      ThumbnailCache.clear();
      if (!mounted) return;
      setState(() {
        _lastDownloadSortMoves = moves;
        _lastDownloadSortCreatedDirs = createdDirs;
        _isSortingDownloads = false;
      });
      await _loadAllData();
      _showSnack(
        'Загрузки разобраны: ${pluralize(moves.length, 'файл', 'файла', 'файлов')}',
        isSuccess: true,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _isSortingDownloads = false);
        _showSnack('Ошибка при разборе Загрузок', isError: true);
      }
    }
  }

  Future<void> _undoLastDownloadSort() async {
    if (_lastDownloadSortMoves.isEmpty) return;
    setState(() => _isSortingDownloads = true);
    final moves = List<({String from, String to})>.from(_lastDownloadSortMoves);
    final createdDirs = List<String>.from(_lastDownloadSortCreatedDirs);
    final scanPaths = <String>[];
    int restored = 0;

    try {
      for (final m in moves.reversed) {
        final targetFile = File(m.to);
        if (!await targetFile.exists()) continue;
        final origParent =
            m.from.substring(0, m.from.lastIndexOf('/'));
        final origName = m.from.split('/').last;
        final restorePath = File(m.from).existsSync()
            ? _uniqueTargetPathInDir(origParent, origName)
            : m.from;
        final ok = await _moveSingleFileSafe(m.to, restorePath);
        if (ok) {
          _remapMetadataOnMove(m.to, restorePath, false);
          restored++;
          scanPaths.add(m.to);
          scanPaths.add(restorePath);
        }
      }
      for (final dirPath in createdDirs) {
        try {
          final d = Directory(dirPath);
          if (await d.exists()) {
            final remaining = await d.list(followLinks: false).toList();
            if (remaining.isEmpty) {
              await d.delete();
              _customFolderColors.remove(dirPath);
            }
          }
        } catch (_) {}
      }
      await _saveCustomColors();
      if (scanPaths.isNotEmpty) {
        await NativeBridge.notifyMediaScanner(scanPaths);
      }
      ThumbnailCache.clear();
      if (!mounted) return;
      setState(() {
        _lastDownloadSortMoves = [];
        _lastDownloadSortCreatedDirs = [];
        _isSortingDownloads = false;
      });
      await _loadAllData();
      _showSnack(
        'Разбор отменён • Возвращено ${pluralize(restored, 'файл', 'файла', 'файлов')}',
        isSuccess: true,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _isSortingDownloads = false);
        _showSnack('Не удалось полностью отменить разбор', isError: true);
      }
    }
  }

  Future<void> _openWifiTransfer(List<ExplorerItem> items) async {
    final filesOnly = items.where((e) => !e.isDirectory).toList();
    final downloadDir = _resolveDownloadsDirPath();
    final storageRoot = _activeVolume?.path ?? '/storage/emulated/0';
    final uploadedAny = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WifiTransferScreen(
          initialFiles: filesOnly,
          downloadDirPath: downloadDir,
          storageRootPath: storageRoot,
        ),
      ),
    );
    if (uploadedAny == true && mounted) {
      ThumbnailCache.clear();
      await _loadAllData();
    }
  }

  Future<void> _openTimelineScreen() async {
    final allFiles = _indexedFiles.where((e) => !e.isDirectory).toList();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TimelineScreen(
          files: allFiles,
          colorForItem: _colorForItem,
          formatReadablePath: _formatReadablePath,
          onTapItem: (item, ctxItems) => _handlePrimaryTap(item, ctxItems),
          onMenuItem: _showItemMenu,
          onSendWifi: (selectedFiles) => _openWifiTransfer(selectedFiles),
          onShareMultiple: (selectedFiles) => _shareSelectedItems(selectedFiles),
          onDeleteMultiple: (selectedFiles) async {
            await _deleteSelectedItems(selectedFiles);
            return true;
          },
        ),
      ),
    );
  }

  Future<void> _openPdfViewer(ExplorerItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PdfViewerScreen(
          item: item,
          onShare: () => _shareItem(item),
          onSendWifi: () => _openWifiTransfer([item]),
          onOpenExternal: () => _openItem(item),
        ),
      ),
    );
  }

  Future<void> _openDocumentViewer(ExplorerItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DocumentViewerScreen(
          item: item,
          onShare: () => _shareItem(item),
          onSendWifi: () => _openWifiTransfer([item]),
          onOpenExternal: () => _openItem(item),
          onEdit: isTextPreviewable(item.extension)
              ? () => _openTextEditor(item)
              : null,
        ),
      ),
    );
  }

  Future<void> _openAudioLibrary() async {
    final audioFiles = _indexedFiles
        .where((e) => !e.isDirectory && e.category == FileCategory.audio)
        .toList();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AudioLibraryScreen(
          audioFiles: audioFiles,
          playlists: _audioPlaylists,
          metaCache: _audioMetaCache,
          currentPlayingPath: _audioItem?.path,
          isPlaying: _audioPlaying,
          onPlayTrack: (track, queue) => _playAudioItem(track, playlist: queue),
          onPlaylistsChanged: (updated) async {
            setState(() => _audioPlaylists = updated);
            await _saveAudioPlaylists();
          },
        ),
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
                                ? 'Файлы безопасно переносятся в корзину с возможностью возврата.'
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
                      borderRadius: 14,
                      folderVisual: node.folderVisual,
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
                          'Корзина',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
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
      bool matches = f.name.toLowerCase().contains(q);
      if (!matches && !f.isDirectory && f.category == FileCategory.audio) {
        final meta = _audioMetaCache[f.path];
        final artist = _artistNameForAudio(f).toLowerCase();
        if (artist.contains(q) ||
            (meta != null && meta.title.toLowerCase().contains(q)) ||
            (meta != null && meta.album.toLowerCase().contains(q))) {
          matches = true;
        }
      }
      if (!matches) return false;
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

    final searchAudioPalettes = buildAudioPalettesForList(results);
    final searchFolderVisuals = buildSiblingFolderVisuals(results, _customFolderColors);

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
                  itemBuilder: (_, i) {
                    final item = results[i];
                    String? sub;
                    if (!item.isDirectory && item.category == FileCategory.audio) {
                      final artist = _artistNameForAudio(item);
                      final meta = _audioMetaCache[item.path];
                      final titleHint = (meta != null && meta.title.isNotEmpty) ? '${meta.title} • ' : '';
                      sub = '$artist • $titleHint${formatBytes(item.sizeBytes)}';
                    }
                    return _buildFileListTile(
                      item,
                      isDark,
                      showPath: true,
                      contextItems: results,
                      folderVisualOverride: searchFolderVisuals[item.path],
                      paletteOverride: searchAudioPalettes[item.path],
                      subtitleOverride: sub,
                    );
                  },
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
              GestureDetector(
                onTap: _openAudioLibrary,
                child: FileThumbnailWidget(
                  item: item,
                  palette: kPalette['emerald'] ?? kPalette['cyan']!,
                  size: 40,
                  borderRadius: 12,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: _openAudioLibrary,
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (_audioMetaCache[item.path]?.title.isNotEmpty ?? false)
                            ? _audioMetaCache[item.path]!.title
                            : item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                      Text(
                        '${(_audioMetaCache[item.path]?.artist.isNotEmpty ?? false) ? '${_audioMetaCache[item.path]!.artist} • ' : ''}${formatDurationMs(_audioPositionMs)} / ${formatDurationMs(_audioDurationMs)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: _openAudioLibrary,
                visualDensity: VisualDensity.compact,
                tooltip: 'Плейлисты и исполнители',
                icon: const Icon(Icons.queue_music_rounded, size: 21, color: Color(0xFF14B8A6)),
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
            label: 'Перенести',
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
            icon: Icons.wifi_tethering_rounded,
            label: 'Wi-Fi',
            color: const Color(0xFF0EA5E9),
            onTap: selected.every((e) => e.isDirectory)
                ? null
                : () {
                    final files = selected.where((e) => !e.isDirectory).toList();
                    _clearSelection();
                    _openWifiTransfer(files);
                  },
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
  final bool Function() getHasPin;
  final Future<bool> Function() onManageAuth;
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
    required this.getHasPin,
    required this.onManageAuth,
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
    final hasPin = widget.getHasPin();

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
            onPressed: () async {
              final changed = await widget.onManageAuth();
              if (changed && mounted) setState(() {});
            },
            icon: Icon(hasPin ? Icons.pin_rounded : Icons.fingerprint_rounded),
            tooltip: 'Способ входа (Отпечаток / PIN)',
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
                Icon(
                  hasPin ? Icons.pin_rounded : Icons.fingerprint_rounded,
                  color: Colors.white,
                  size: 28,
                ),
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
                        hasPin
                            ? 'Вход: только PIN-код • Скрыто от Галереи (.nomedia)'
                            : 'Вход: только отпечаток пальца • Скрыто от Галереи (.nomedia)',
                        style: TextStyle(color: Colors.white.withAlpha(230), fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final changed = await widget.onManageAuth();
                    if (changed && mounted) setState(() {});
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.white.withAlpha(32),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Защита',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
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
                                  content: Text('«${current.name}» будет перемещено в корзину.'),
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

/* =========================================================================
   11. ВСТРОЕННЫЙ ВИДЕО-МИНИПЛЕЕР И ПОЛНОЭКРАННЫЙ ВИДЕОПЛЕЕР
   ========================================================================= */

class InlineVideoPlayerWidget extends StatefulWidget {
  final String path;
  final String? title;
  final double height;
  final int initialPositionMs;
  final bool isFullscreen;
  final ValueChanged<int>? onCloseFullscreen;

  const InlineVideoPlayerWidget({
    super.key,
    required this.path,
    this.title,
    this.height = 230,
    this.initialPositionMs = 0,
    this.isFullscreen = false,
    this.onCloseFullscreen,
  });

  @override
  State<InlineVideoPlayerWidget> createState() =>
      _InlineVideoPlayerWidgetState();
}

class _InlineVideoPlayerWidgetState extends State<InlineVideoPlayerWidget> {
  MethodChannel? _channel;
  Timer? _pollTimer;
  bool _polling = false;
  bool _prepared = false;
  bool _isPlaying = false;
  bool _muted = false;
  bool _hasError = false;
  bool _showControls = true;
  bool _landscape = false;
  int _positionMs = 0;
  int _durationMs = 0;

  @override
  void initState() {
    super.initState();
    _positionMs = widget.initialPositionMs;
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    _channel = MethodChannel('com.provodnik.app/video_player_$viewId');
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 350), (_) async {
      if (_polling || !mounted || _channel == null) return;
      _polling = true;
      try {
        final raw = await _channel!.invokeMethod<Map<dynamic, dynamic>>('status');
        if (!mounted || raw == null) return;
        setState(() {
          _prepared = raw['prepared'] == true;
          _isPlaying = raw['isPlaying'] == true;
          _muted = raw['muted'] == true;
          _hasError = raw['error'] == true;
          _positionMs = (raw['positionMs'] as num?)?.toInt() ?? _positionMs;
          _durationMs = (raw['durationMs'] as num?)?.toInt() ?? _durationMs;
        });
      } catch (_) {
      } finally {
        _polling = false;
      }
    });
  }

  Future<void> _togglePlayPause() async {
    final ch = _channel;
    if (ch == null || !_prepared) return;
    if (_isPlaying) {
      await ch.invokeMethod('pause');
      if (mounted) setState(() => _isPlaying = false);
    } else {
      await ch.invokeMethod('play');
      if (mounted) setState(() => _isPlaying = true);
    }
  }

  Future<void> _toggleMute() async {
    final ch = _channel;
    if (ch == null) return;
    final next = !_muted;
    await ch.invokeMethod('setMuted', {'muted': next});
    if (mounted) setState(() => _muted = next);
  }

  Future<void> _seekTo(int ms) async {
    final ch = _channel;
    if (ch == null || !_prepared) return;
    final clamped = ms.clamp(0, _durationMs > 0 ? _durationMs : 0);
    await ch.invokeMethod('seekTo', {'positionMs': clamped});
    if (mounted) setState(() => _positionMs = clamped);
  }

  Future<void> _openFullscreen() async {
    final ch = _channel;
    final currentPos = _positionMs;
    if (ch != null && _isPlaying) {
      try {
        await ch.invokeMethod('pause');
      } catch (_) {}
      if (mounted) setState(() => _isPlaying = false);
    }
    if (!mounted) return;
    final returnedPos = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => FullScreenVideoScreen(
          path: widget.path,
          title: widget.title ?? widget.path.split('/').last,
          initialPositionMs: currentPos,
        ),
      ),
    );
    if (!mounted) return;
    if (returnedPos != null && returnedPos >= 0) {
      await _seekTo(returnedPos);
    }
  }

  Future<void> _toggleOrientation() async {
    final next = !_landscape;
    setState(() => _landscape = next);
    if (next) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  String _fmtMs(int ms) {
    final totalSec = (ms / 1000).floor().clamp(0, 359999);
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = _durationMs > 0 ? _durationMs.toDouble() : 1.0;
    final curMs = _positionMs.toDouble().clamp(0.0, maxMs);

    return Container(
      width: double.infinity,
      height: widget.isFullscreen ? double.infinity : widget.height,
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AndroidView(
            viewType: 'com.provodnik.app/video_player',
            creationParams: <String, dynamic>{
              'path': widget.path,
              'autoPlay': true,
              'initialPositionMs': widget.initialPositionMs,
            },
            creationParamsCodec: const StandardMessageCodec(),
            onPlatformViewCreated: _onPlatformViewCreated,
          ),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => setState(() => _showControls = !_showControls),
              child: const SizedBox.expand(),
            ),
          ),
          if (widget.isFullscreen && (_showControls || !_isPlaying))
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  8,
                  MediaQuery.of(context).padding.top + 8,
                  8,
                  16,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withAlpha(205),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () =>
                          widget.onCloseFullscreen?.call(_positionMs),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        widget.title ?? widget.path.split('/').last,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _toggleOrientation,
                      tooltip: 'Повернуть экран',
                      icon: Icon(
                        _landscape
                            ? Icons.stay_current_portrait_rounded
                            : Icons.screen_rotation_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_hasError)
            Container(
              color: Colors.black.withAlpha(210),
              padding: const EdgeInsets.all(16),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline_rounded, color: Colors.white70, size: 36),
                  SizedBox(height: 8),
                  Text(
                    'Формат видео не поддерживается встроенным плеером.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
              ),
            )
          else if (!_prepared)
            Container(
              color: Colors.black.withAlpha(110),
              child: const Center(
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2.6,
                ),
              ),
            ),
          if (_prepared && !_hasError && (_showControls || !_isPlaying))
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.isFullscreen) ...[
                    IconButton(
                      onPressed: () => _seekTo(_positionMs - 10000),
                      iconSize: 36,
                      color: Colors.white,
                      icon: const Icon(Icons.replay_10_rounded),
                    ),
                    const SizedBox(width: 24),
                  ],
                  GestureDetector(
                    onTap: _togglePlayPause,
                    child: Container(
                      width: widget.isFullscreen ? 68 : 58,
                      height: widget.isFullscreen ? 68 : 58,
                      decoration: BoxDecoration(
                        color: Colors.black.withAlpha(145),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withAlpha(190),
                          width: 1.6,
                        ),
                      ),
                      child: Icon(
                        _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: widget.isFullscreen ? 42 : 36,
                      ),
                    ),
                  ),
                  if (widget.isFullscreen) ...[
                    const SizedBox(width: 24),
                    IconButton(
                      onPressed: () => _seekTo(_positionMs + 10000),
                      iconSize: 36,
                      color: Colors.white,
                      icon: const Icon(Icons.forward_10_rounded),
                    ),
                  ],
                ],
              ),
            ),
          if (_prepared && !_hasError && (_showControls || !_isPlaying))
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  8,
                  12,
                  8,
                  widget.isFullscreen
                      ? MediaQuery.of(context).padding.bottom + 10
                      : 4,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withAlpha(210),
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _togglePlayPause,
                      icon: Icon(
                        _isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    Text(
                      _fmtMs(_positionMs),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 12,
                          ),
                          activeTrackColor: const Color(0xFF8B5CF6),
                          inactiveTrackColor: Colors.white38,
                          thumbColor: Colors.white,
                        ),
                        child: Slider(
                          value: curMs,
                          min: 0,
                          max: maxMs,
                          onChanged: (v) => _seekTo(v.round()),
                        ),
                      ),
                    ),
                    Text(
                      _fmtMs(_durationMs),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: _toggleMute,
                      icon: Icon(
                        _muted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: widget.isFullscreen
                          ? 'Выйти из полноэкранного режима'
                          : 'На весь экран',
                      onPressed: widget.isFullscreen
                          ? () => widget.onCloseFullscreen?.call(_positionMs)
                          : _openFullscreen,
                      icon: Icon(
                        widget.isFullscreen
                            ? Icons.fullscreen_exit_rounded
                            : Icons.fullscreen_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class FullScreenVideoScreen extends StatefulWidget {
  final String path;
  final String title;
  final int initialPositionMs;

  const FullScreenVideoScreen({
    super.key,
    required this.path,
    required this.title,
    this.initialPositionMs = 0,
  });

  @override
  State<FullScreenVideoScreen> createState() => _FullScreenVideoScreenState();
}

class _FullScreenVideoScreenState extends State<FullScreenVideoScreen> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: InlineVideoPlayerWidget(
        path: widget.path,
        title: widget.title,
        initialPositionMs: widget.initialPositionMs,
        isFullscreen: true,
        onCloseFullscreen: (posMs) {
          Navigator.of(context).pop(posMs);
        },
      ),
    );
  }
}

/* =========================================================================
   11.5. ВСТРОЕННЫЙ ЧИТАТЕЛЬ PDF-ДОКУМЕНТОВ (НАТИВНЫЙ ANDROID PDFRENDERER)
   ========================================================================= */

class PdfViewerScreen extends StatefulWidget {
  final ExplorerItem item;
  final VoidCallback onShare;
  final VoidCallback onSendWifi;
  final VoidCallback? onOpenExternal;

  const PdfViewerScreen({
    super.key,
    required this.item,
    required this.onShare,
    required this.onSendWifi,
    this.onOpenExternal,
  });

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  int _pageCount = 0;
  int _currentPage = 0;
  bool _loading = true;
  bool _continuousMode = true;
  bool _sepiaTint = false;
  String? _error;

  double _zoomScale = 1.0;
  double _pinchBaseScale = 1.0;
  List<double> _pageRatios = const [];

  // Дисковый кеш путей к отрендеренным страницам + резервный кеш байтов в памяти
  final Map<int, String> _pageFiles = {};
  final Map<int, Uint8List> _pageBytes = {};
  final Set<int> _failedPages = {};
  final Set<int> _queuedPages = {};
  bool _pumping = false;
  int _sessionGen = 0;

  final PageController _pageController = PageController();
  final ScrollController _scrollController = ScrollController();
  final TransformationController _txController = TransformationController();
  double _lastViewportWidth = 380.0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onContinuousScroll);
    _txController.addListener(_onTransformChanged);
    _initPdf();
  }

  @override
  void dispose() {
    _sessionGen++;
    _scrollController.removeListener(_onContinuousScroll);
    _txController.removeListener(_onTransformChanged);
    _pageController.dispose();
    _scrollController.dispose();
    _txController.dispose();
    NativeBridge.closePdfDocument();
    super.dispose();
  }

  void _onTransformChanged() {
    final s = _txController.value.getMaxScaleOnAxis().clamp(1.0, 4.0);
    if ((s - _zoomScale).abs() > 0.04 && mounted) {
      setState(() => _zoomScale = s);
    }
  }

  double _estimatedPageBlockHeight(int index) {
    final ratio = (index >= 0 && index < _pageRatios.length)
        ? _pageRatios[index]
        : 1.414;
    final cardW = (_lastViewportWidth - 20).clamp(240.0, 960.0) *
        (_continuousMode ? _zoomScale : 1.0);
    // Высота самой страницы + вертикальные отступы и подпись номера
    return (cardW * ratio) + 36.0;
  }

  void _onContinuousScroll() {
    if (!_continuousMode || !_scrollController.hasClients || _pageCount <= 0) return;
    final offset = _scrollController.offset + 120.0;
    double acc = 8.0;
    int found = 0;
    for (int i = 0; i < _pageCount; i++) {
      final h = _estimatedPageBlockHeight(i);
      if (offset < acc + h) {
        found = i;
        break;
      }
      acc += h;
      found = i;
    }
    if (found != _currentPage && mounted) {
      setState(() => _currentPage = found);
    }
    // Подгружаем текущую и ближайшие страницы вперёд/назад
    _schedulePageRender(found);
    if (found + 1 < _pageCount) _schedulePageRender(found + 1);
    if (found + 2 < _pageCount) _schedulePageRender(found + 2);
    if (found - 1 >= 0) _schedulePageRender(found - 1);
  }

  Future<void> _initPdf() async {
    _sessionGen++;
    final gen = _sessionGen;
    setState(() {
      _loading = true;
      _error = null;
      _pageFiles.clear();
      _pageBytes.clear();
      _failedPages.clear();
      _queuedPages.clear();
      _currentPage = 0;
    });

    final info = await NativeBridge.getPdfInfo(widget.item.path);
    if (!mounted || gen != _sessionGen) return;

    int count = 0;
    List<double> ratios = const [];
    if (info != null) {
      count = (info['pageCount'] as num?)?.toInt() ?? 0;
      final rawRatios = info['ratios'];
      if (rawRatios is List) {
        ratios = rawRatios
            .map((e) => (e is num ? e.toDouble() : 1.414).clamp(0.45, 2.6))
            .toList();
      }
    }
    if (count <= 0) {
      count = await NativeBridge.getPdfPageCount(widget.item.path);
      if (!mounted || gen != _sessionGen) return;
    }
    if (count <= 0) {
      setState(() {
        _loading = false;
        _error =
            'Не удалось открыть PDF-документ во встроенной читалке (возможно, файл защищён паролем или повреждён).';
      });
      return;
    }
    if (ratios.length < count) {
      final filled = List<double>.from(ratios);
      while (filled.length < count) {
        filled.add(1.414);
      }
      ratios = filled;
    }

    setState(() {
      _pageCount = count;
      _pageRatios = ratios;
      _loading = false;
    });

    _schedulePageRender(0);
    if (count > 1) _schedulePageRender(1);
    if (count > 2) _schedulePageRender(2);
  }

  void _schedulePageRender(int index, {bool forceRetry = false}) {
    if (index < 0 || index >= _pageCount) return;
    if (forceRetry) {
      _failedPages.remove(index);
      _pageFiles.remove(index);
      _pageBytes.remove(index);
    }
    if (_pageFiles.containsKey(index) || _pageBytes.containsKey(index) || _failedPages.contains(index)) {
      return;
    }
    if (!_queuedPages.add(index)) return;
    if (!_pumping) {
      _pumpRenderQueue(_sessionGen);
    }
  }

  Future<void> _pumpRenderQueue(int gen) async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (_queuedPages.isNotEmpty && mounted && gen == _sessionGen) {
        // Всегда сначала рендерим страницу, ближайшую к текущей позиции чтения
        int nextIdx = _queuedPages.first;
        int bestDist = (nextIdx - _currentPage).abs();
        for (final idx in _queuedPages) {
          final d = (idx - _currentPage).abs();
          if (d < bestDist) {
            bestDist = d;
            nextIdx = idx;
          }
        }
        _queuedPages.remove(nextIdx);
        if (_pageFiles.containsKey(nextIdx) || _pageBytes.containsKey(nextIdx)) continue;

        final renderedPath = await NativeBridge.renderPdfPageToFile(
          widget.item.path,
          nextIdx,
          widthPx: 1440,
        );
        if (!mounted || gen != _sessionGen) return;

        if (renderedPath != null && renderedPath.isNotEmpty && File(renderedPath).existsSync()) {
          setState(() {
            _pageFiles[nextIdx] = renderedPath;
            _failedPages.remove(nextIdx);
          });
        } else {
          // Резервный рендер напрямую в память, если файловый кеш недоступен
          final bytes = await NativeBridge.renderPdfPage(
            widget.item.path,
            nextIdx,
            maxWidth: 1280,
          );
          if (!mounted || gen != _sessionGen) return;
          if (bytes != null && bytes.isNotEmpty) {
            setState(() {
              _pageBytes[nextIdx] = bytes;
              _failedPages.remove(nextIdx);
            });
          } else {
            setState(() => _failedPages.add(nextIdx));
          }
        }
      }
    } finally {
      _pumping = false;
      if (_queuedPages.isNotEmpty && mounted && gen == _sessionGen) {
        _pumpRenderQueue(gen);
      }
    }
  }

  void _setZoom(double targetScale) {
    final clamped = targetScale.clamp(1.0, 4.0);
    _txController.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    setState(() => _zoomScale = clamped);
  }

  void _toggleDoubleTapZoom() {
    if (_zoomScale > 1.15) {
      _setZoom(1.0);
    } else {
      _setZoom(2.1);
    }
  }

  void _goToPage(int page) {
    if (_pageCount <= 0) return;
    final target = page.clamp(0, _pageCount - 1);
    setState(() => _currentPage = target);
    _schedulePageRender(target);
    if (target + 1 < _pageCount) _schedulePageRender(target + 1);
    if (target - 1 >= 0) _schedulePageRender(target - 1);

    if (_continuousMode) {
      if (_scrollController.hasClients) {
        double offset = 8.0;
        for (int i = 0; i < target; i++) {
          offset += _estimatedPageBlockHeight(i);
        }
        final maxOff = _scrollController.position.maxScrollExtent;
        _scrollController.animateTo(
          offset.clamp(0.0, maxOff),
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    } else if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _showJumpPageDialog() async {
    if (_pageCount <= 1) return;
    int draft = _currentPage;
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Перейти на страницу ${draft + 1} из $_pageCount',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Slider(
                  value: draft.toDouble(),
                  min: 0,
                  max: (_pageCount - 1).toDouble(),
                  divisions: _pageCount - 1,
                  activeColor: const Color(0xFF6366F1),
                  onChanged: (v) => setModalState(() => draft = v.round()),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Отмена'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _goToPage(draft);
                      },
                      child: const Text('Перейти'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageCard(int index, double viewportWidth, {double scale = 1.0}) {
    final ratio = (index >= 0 && index < _pageRatios.length)
        ? _pageRatios[index]
        : 1.414;
    final baseW = (viewportWidth - 20).clamp(240.0, 960.0);
    final cardW = baseW * scale;
    final cardH = cardW * ratio;

    final filePath = _pageFiles[index];
    final memBytes = _pageBytes[index];
    final failed = _failedPages.contains(index);

    if (filePath == null && memBytes == null && !failed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _schedulePageRender(index);
          if (index + 1 < _pageCount) _schedulePageRender(index + 1);
        }
      });
    }

    Widget inner;
    if (filePath != null || memBytes != null) {
      final Widget img = filePath != null
          ? Image.file(
              File(filePath),
              fit: BoxFit.contain,
              width: cardW,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) {
                return Center(
                  child: TextButton.icon(
                    onPressed: () => _schedulePageRender(index, forceRetry: true),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Повторить страницу'),
                  ),
                );
              },
            )
          : Image.memory(
              memBytes!,
              fit: BoxFit.contain,
              width: cardW,
              gaplessPlayback: true,
            );
      inner = _sepiaTint
          ? ColorFiltered(
              colorFilter: const ColorFilter.mode(
                Color(0x28D4A359),
                BlendMode.multiply,
              ),
              child: img,
            )
          : img;
    } else if (failed) {
      inner = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, color: Color(0xFFE11D48), size: 32),
            const SizedBox(height: 8),
            Text(
              'Не удалось загрузить стр. ${index + 1}',
              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _schedulePageRender(index, forceRetry: true),
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Повторить'),
            ),
          ],
        ),
      );
    } else {
      inner = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 10),
            Text(
              'Страница ${index + 1}...',
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: cardW,
      height: cardH,
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: _sepiaTint ? const Color(0xFFF7F0E2) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(32),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: inner,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = _sepiaTint
        ? const Color(0xFFE9DFCA)
        : (isDark ? const Color(0xFF0E131D) : const Color(0xFFE6EBF3));

    return Scaffold(
      backgroundColor: bgColor,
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
            if (_pageCount > 0)
              Text(
                'Стр. ${_currentPage + 1} из $_pageCount • ${(_zoomScale * 100).round()}%',
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
              ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => setState(() => _sepiaTint = !_sepiaTint),
            tooltip: _sepiaTint ? 'Обычный белый лист' : 'Тёплый режим чтения (Сепия)',
            icon: Icon(
              _sepiaTint ? Icons.wb_sunny_rounded : Icons.menu_book_rounded,
              color: _sepiaTint ? const Color(0xFFD97706) : null,
            ),
          ),
          if (_pageCount > 1)
            IconButton(
              onPressed: () {
                _setZoom(1.0);
                setState(() => _continuousMode = !_continuousMode);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _goToPage(_currentPage);
                });
              },
              tooltip: _continuousMode ? 'Постраничный режим' : 'Непрерывная лента',
              icon: Icon(
                _continuousMode
                    ? Icons.auto_stories_rounded
                    : Icons.view_day_rounded,
              ),
            ),
          if (widget.onOpenExternal != null)
            IconButton(
              onPressed: widget.onOpenExternal,
              tooltip: 'Открыть в другом приложении',
              icon: const Icon(Icons.open_in_new_rounded),
            ),
          IconButton(
            onPressed: widget.onSendWifi,
            tooltip: 'Отправить по Wi-Fi',
            icon: const Icon(Icons.wifi_tethering_rounded),
          ),
          IconButton(
            onPressed: widget.onShare,
            tooltip: 'Поделиться',
            icon: const Icon(Icons.share_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Открываем PDF-документ...'),
                ],
              ),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.picture_as_pdf_rounded,
                          size: 56,
                          color: Color(0xFFE11D48),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: _initPdf,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Повторить'),
                            ),
                            if (widget.onOpenExternal != null)
                              OutlinedButton.icon(
                                onPressed: widget.onOpenExternal,
                                icon: const Icon(Icons.open_in_new_rounded),
                                label: const Text('В другом приложении'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (ctx, constraints) {
                          _lastViewportWidth = constraints.maxWidth;
                          if (_continuousMode) {
                            return GestureDetector(
                              onDoubleTap: _toggleDoubleTapZoom,
                              onScaleStart: (_) => _pinchBaseScale = _zoomScale,
                              onScaleUpdate: (d) {
                                if ((d.scale - 1.0).abs() > 0.04) {
                                  final next = (_pinchBaseScale * d.scale).clamp(1.0, 3.2);
                                  if ((next - _zoomScale).abs() > 0.03) {
                                    setState(() => _zoomScale = next);
                                  }
                                }
                              },
                              child: ListView.builder(
                                controller: _scrollController,
                                cacheExtent: 1200,
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                itemCount: _pageCount,
                                itemBuilder: (_, i) {
                                  final card = _buildPageCard(
                                    i,
                                    constraints.maxWidth,
                                    scale: _zoomScale,
                                  );
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _zoomScale > 1.02
                                          ? SingleChildScrollView(
                                              scrollDirection: Axis.horizontal,
                                              child: card,
                                            )
                                          : Center(child: card),
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 6),
                                        child: Text(
                                          '${i + 1} / $_pageCount',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey.shade500,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            );
                          }
                          return PageView.builder(
                            controller: _pageController,
                            itemCount: _pageCount,
                            onPageChanged: (p) {
                              _setZoom(1.0);
                              setState(() => _currentPage = p);
                              _schedulePageRender(p);
                              if (p + 1 < _pageCount) _schedulePageRender(p + 1);
                              if (p - 1 >= 0) _schedulePageRender(p - 1);
                            },
                            itemBuilder: (_, i) => GestureDetector(
                              onDoubleTap: _toggleDoubleTapZoom,
                              child: InteractiveViewer(
                                transformationController: _txController,
                                minScale: 1.0,
                                maxScale: 4.5,
                                child: Center(
                                  child: SingleChildScrollView(
                                    child: _buildPageCard(i, constraints.maxWidth),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    // Классическая нижняя панель читалки: страницы + зум
                    SafeArea(
                      top: false,
                      child: Container(
                        margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF161B26) : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(24),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: _currentPage > 0
                                  ? () => _goToPage(_currentPage - 1)
                                  : null,
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Предыдущая страница',
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: _pageCount > 1 ? _showJumpPageDialog : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                child: Text(
                                  '${_currentPage + 1} / $_pageCount',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: _currentPage < _pageCount - 1
                                  ? () => _goToPage(_currentPage + 1)
                                  : null,
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Следующая страница',
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: _zoomScale > 1.05
                                  ? () => _setZoom(_zoomScale - 0.35)
                                  : null,
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Уменьшить масштаб',
                              icon: const Icon(Icons.zoom_out_rounded, size: 21),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _setZoom(1.0),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                child: Text(
                                  '${(_zoomScale * 100).round()}%',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: Color(0xFF6366F1),
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: _zoomScale < 3.9
                                  ? () => _setZoom(_zoomScale + 0.35)
                                  : null,
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Увеличить масштаб',
                              icon: const Icon(Icons.zoom_in_rounded, size: 21),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

/* =========================================================================
   11.55. ВСТРОЕННАЯ ЧИТАЛКА ДОКУМЕНТОВ (DOCX, DOC, RTF, TXT, MD) С МАСШТАБОМ
   ========================================================================= */

class _DocParagraph {
  final String text;
  final bool isHeading;
  final int level;

  const _DocParagraph({
    required this.text,
    this.isHeading = false,
    this.level = 0,
  });
}

class DocumentViewerScreen extends StatefulWidget {
  final ExplorerItem item;
  final VoidCallback onShare;
  final VoidCallback onSendWifi;
  final VoidCallback? onOpenExternal;
  final VoidCallback? onEdit;

  const DocumentViewerScreen({
    super.key,
    required this.item,
    required this.onShare,
    required this.onSendWifi,
    this.onOpenExternal,
    this.onEdit,
  });

  @override
  State<DocumentViewerScreen> createState() => _DocumentViewerScreenState();
}

class _DocumentViewerScreenState extends State<DocumentViewerScreen> {
  bool _loading = true;
  String? _error;
  List<_DocParagraph> _paragraphs = const [];
  double _fontSize = 16.5;
  double _basePinchFont = 16.5;
  String _readerTheme = 'auto'; // auto | light | sepia | dark
  bool _searchVisible = false;
  String _query = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadDoc();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDoc() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await NativeBridge.extractDocumentText(widget.item.path);
    if (!mounted) return;
    final parsed = <_DocParagraph>[];
    if (res != null && res['paragraphs'] is List) {
      final rawList = res['paragraphs'] as List;
      for (final entry in rawList) {
        if (entry is Map) {
          final txt = (entry['text'] as String?) ?? '';
          if (txt.trim().isEmpty) continue;
          parsed.add(_DocParagraph(
            text: txt,
            isHeading: entry['isHeading'] == true,
            level: (entry['level'] as num?)?.toInt() ?? 0,
          ));
        }
      }
    }

    // Резервное чтение на чистом Dart для текстовых/RTF/HTML-файлов, если нативный парсер вернул пусто
    if (parsed.isEmpty) {
      try {
        final f = File(widget.item.path);
        if (await f.exists() && await f.length() <= 4 * 1024 * 1024) {
          final rawBytes = await f.readAsBytes();
          final decoded = utf8.decode(rawBytes, allowMalformed: true);
          final lines = decoded.replaceAll('\r\n', '\n').split('\n');
          for (final line in lines) {
            final t = line.trim();
            if (t.length >= 2 && !t.contains('\uFFFD\uFFFD\uFFFD')) {
              parsed.add(_DocParagraph(text: t));
            }
            if (parsed.length >= 1500) break;
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _paragraphs = parsed;
      _loading = false;
      if (parsed.isEmpty) {
        _error =
            'Не удалось прочитать документ во встроенной читалке (возможно, файл защищён паролем или использует редкий формат).';
      }
    });
  }

  void _cycleTheme() {
    const order = ['auto', 'light', 'sepia', 'dark'];
    final next = order[(order.indexOf(_readerTheme) + 1) % order.length];
    setState(() => _readerTheme = next);
  }

  @override
  Widget build(BuildContext context) {
    final sysDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveTheme = _readerTheme == 'auto' ? (sysDark ? 'dark' : 'light') : _readerTheme;
    final bgColor = effectiveTheme == 'sepia'
        ? const Color(0xFFF5ECD8)
        : effectiveTheme == 'dark'
            ? const Color(0xFF101622)
            : const Color(0xFFFAFBFD);
    final paperColor = effectiveTheme == 'sepia'
        ? const Color(0xFFFCF6E8)
        : effectiveTheme == 'dark'
            ? const Color(0xFF161E2E)
            : Colors.white;
    final textColor = effectiveTheme == 'sepia'
        ? const Color(0xFF3A2E1E)
        : effectiveTheme == 'dark'
            ? const Color(0xFFE2E8F0)
            : const Color(0xFF1E293B);

    final q = _query.trim().toLowerCase();
    final visible = q.isEmpty
        ? _paragraphs
        : _paragraphs.where((p) => p.text.toLowerCase().contains(q)).toList();

    return Scaffold(
      backgroundColor: bgColor,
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
              '${widget.item.extension.toUpperCase()} • ${formatBytes(widget.item.sizeBytes)} • ${((_fontSize / 16.5) * 100).round()}%',
              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () {
              setState(() {
                _searchVisible = !_searchVisible;
                if (!_searchVisible) {
                  _query = '';
                  _searchCtrl.clear();
                }
              });
            },
            tooltip: 'Поиск по тексту',
            icon: Icon(_searchVisible ? Icons.search_off_rounded : Icons.search_rounded),
          ),
          IconButton(
            onPressed: _cycleTheme,
            tooltip: 'Тема чтения (Светлая / Сепия / Ночная)',
            icon: Icon(
              effectiveTheme == 'sepia'
                  ? Icons.auto_stories_rounded
                  : effectiveTheme == 'dark'
                      ? Icons.dark_mode_rounded
                      : Icons.light_mode_rounded,
            ),
          ),
          if (widget.onOpenExternal != null)
            IconButton(
              onPressed: widget.onOpenExternal,
              tooltip: 'Открыть в другом приложении',
              icon: const Icon(Icons.open_in_new_rounded),
            ),
          if (widget.onEdit != null)
            IconButton(
              onPressed: widget.onEdit,
              tooltip: 'Редактировать',
              icon: const Icon(Icons.edit_note_rounded),
            ),
          IconButton(
            onPressed: widget.onSendWifi,
            tooltip: 'Отправить по Wi-Fi',
            icon: const Icon(Icons.wifi_tethering_rounded),
          ),
          IconButton(
            onPressed: widget.onShare,
            tooltip: 'Поделиться',
            icon: const Icon(Icons.share_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Открываем документ...'),
                ],
              ),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.description_rounded,
                          size: 56,
                          color: Color(0xFF3B82F6),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: _loadDoc,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Повторить'),
                            ),
                            if (widget.onOpenExternal != null)
                              OutlinedButton.icon(
                                onPressed: widget.onOpenExternal,
                                icon: const Icon(Icons.open_in_new_rounded),
                                label: const Text('В другом приложении'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    if (_searchVisible)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                        child: TextField(
                          controller: _searchCtrl,
                          autofocus: true,
                          decoration: InputDecoration(
                            hintText: 'Найти в документе...',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            suffixText: q.isEmpty ? null : '${visible.length} совп.',
                            filled: true,
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onChanged: (v) => setState(() => _query = v),
                        ),
                      ),
                    Expanded(
                      child: GestureDetector(
                        onScaleStart: (_) => _basePinchFont = _fontSize,
                        onScaleUpdate: (d) {
                          if ((d.scale - 1.0).abs() > 0.04) {
                            setState(() {
                              _fontSize = (_basePinchFont * d.scale).clamp(12.0, 32.0);
                            });
                          }
                        },
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                          itemCount: visible.length,
                          itemBuilder: (_, i) {
                            final p = visible[i];
                            final headingBoost = p.isHeading
                                ? (p.level == 1 ? 5.5 : (p.level == 2 ? 3.5 : 2.0))
                                : 0.0;
                            return Container(
                              margin: EdgeInsets.only(bottom: p.isHeading ? 8 : 10),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                color: paperColor,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: SelectableText(
                                p.text,
                                style: TextStyle(
                                  fontSize: _fontSize + headingBoost,
                                  height: 1.55,
                                  fontWeight: p.isHeading ? FontWeight.w800 : FontWeight.w400,
                                  color: textColor,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    // Панель управления масштабом текста
                    SafeArea(
                      top: false,
                      child: Container(
                        margin: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: paperColor,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withAlpha(24),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Text(
                              'Абзацев: ${visible.length}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.grey.shade500,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: _fontSize > 12.5
                                  ? () => setState(() => _fontSize = (_fontSize - 1.5).clamp(12.0, 32.0))
                                  : null,
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Уменьшить шрифт',
                              icon: const Icon(Icons.text_decrease_rounded, size: 20),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => setState(() => _fontSize = 16.5),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                child: Text(
                                  '${((_fontSize / 16.5) * 100).round()}%',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: Color(0xFF6366F1),
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: _fontSize < 31.5
                                  ? () => setState(() => _fontSize = (_fontSize + 1.5).clamp(12.0, 32.0))
                                  : null,
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Увеличить шрифт',
                              icon: const Icon(Icons.text_increase_rounded, size: 20),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

/* =========================================================================
   11.6. АУДИОТЕКА: ПЛЕЙЛИСТЫ И СОРТИРОВКА ПО ИСПОЛНИТЕЛЯМ (ID3 ТЕГИ)
   ========================================================================= */

class AudioLibraryScreen extends StatefulWidget {
  final List<ExplorerItem> audioFiles;
  final List<AudioPlaylist> playlists;
  final Map<String, AudioTrackMeta> metaCache;
  final String? currentPlayingPath;
  final bool isPlaying;
  final Future<void> Function(ExplorerItem track, List<ExplorerItem> queue)
      onPlayTrack;
  final Future<void> Function(List<AudioPlaylist> updated) onPlaylistsChanged;

  const AudioLibraryScreen({
    super.key,
    required this.audioFiles,
    required this.playlists,
    required this.metaCache,
    required this.currentPlayingPath,
    required this.isPlaying,
    required this.onPlayTrack,
    required this.onPlaylistsChanged,
  });

  @override
  State<AudioLibraryScreen> createState() => _AudioLibraryScreenState();
}

class _AudioLibraryScreenState extends State<AudioLibraryScreen> {
  late List<AudioPlaylist> _playlists;
  String _sortMode = 'artist'; // artist | name | date
  bool _loadingMeta = false;
  String? _playingPath;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _playlists = List<AudioPlaylist>.from(widget.playlists);
    _playingPath = widget.currentPlayingPath;
    _loadMissingMetadata();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMissingMetadata() async {
    final missing = widget.audioFiles
        .where((f) => !widget.metaCache.containsKey(f.path))
        .map((f) => f.path)
        .toList();
    if (missing.isEmpty) return;

    setState(() => _loadingMeta = true);
    const batchSize = 40;
    for (int i = 0; i < missing.length; i += batchSize) {
      if (!mounted) return;
      final end = math.min(i + batchSize, missing.length);
      final chunk = missing.sublist(i, end);
      final res = await NativeBridge.getAudioMetadataBatch(chunk);
      if (!mounted) return;
      setState(() {
        res.forEach((path, m) {
          final artist = ((m['artist'] as String?) ?? '').trim();
          final title = ((m['title'] as String?) ?? '').trim();
          final album = ((m['album'] as String?) ?? '').trim();
          final dur = (m['durationMs'] as num?)?.toInt() ?? 0;
          final artPath = ((m['artPath'] as String?) ?? '').trim();
          widget.metaCache[path] = AudioTrackMeta(
            artist: artist,
            title: title,
            album: album,
            durationMs: dur,
            artPath: artPath,
          );
        });
      });
    }
    if (mounted) setState(() => _loadingMeta = false);
  }

  String _artPathFor(ExplorerItem item) {
    final p = widget.metaCache[item.path]?.artPath ?? '';
    return p;
  }

  Widget _buildTrackCover(
    ExplorerItem item, {
    double size = 44,
    bool active = false,
    double radius = 13,
    int? colorIndex,
  }) {
    final art = _artPathFor(item);
    final pal = colorIndex != null
        ? audioGreenPaletteForIndex(colorIndex)
        : audioGreenPaletteForPath(item.path);
    if (art.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.file(
                File(art),
                fit: BoxFit.cover,
                cacheWidth: (size * 2.5).round().clamp(88, 240),
                errorBuilder: (_, __, ___) => _buildFallbackCover(size, active, radius, pal),
              ),
              if (active)
                Container(
                  color: Colors.black.withAlpha(115),
                  child: const Icon(
                    Icons.graphic_eq_rounded,
                    color: Color(0xFF2DD4BF),
                    size: 22,
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return _buildFallbackCover(size, active, radius, pal);
  }

  Widget _buildFallbackCover(
    double size,
    bool active,
    double radius,
    FolderColorPalette palette,
  ) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: active ? kPalette['emerald']!.gradient : palette.gradient,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        active ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
        color: Colors.white,
        size: size * 0.5,
      ),
    );
  }

  ExplorerItem? _firstTrackWithArt(List<ExplorerItem> tracks) {
    for (final t in tracks) {
      if (_artPathFor(t).isNotEmpty) return t;
    }
    return tracks.isNotEmpty ? tracks.first : null;
  }

  Future<void> _saveArtistAsPlaylist(
    String artist,
    List<ExplorerItem> tracks,
  ) async {
    final existsIdx = _playlists.indexWhere(
      (p) => p.name.trim().toLowerCase() == artist.trim().toLowerCase(),
    );
    final paths = tracks.map((t) => t.path).toList();
    if (existsIdx >= 0) {
      final updated = List<AudioPlaylist>.from(_playlists);
      updated[existsIdx] = updated[existsIdx].copyWith(trackPaths: paths);
      await _savePlaylists(updated);
    } else {
      final pl = AudioPlaylist(
        id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
        name: artist,
        trackPaths: paths,
        createdAt: DateTime.now(),
      );
      await _savePlaylists([pl, ..._playlists]);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Плейлист «$artist» сохранён (${tracks.length} трек.)')),
      );
    }
  }

  String _artistFor(ExplorerItem item) {
    final meta = widget.metaCache[item.path];
    if (meta != null && meta.artist.isNotEmpty) return meta.artist;
    // Попытка вытащить исполнителя из имени вида "Artist - Track.mp3"
    final base = _stripExt(item.name);
    final sep = base.indexOf(' - ');
    if (sep > 1 && sep < 42) {
      return base.substring(0, sep).trim();
    }
    return 'Неизвестный исполнитель';
  }

  String _titleFor(ExplorerItem item) {
    final meta = widget.metaCache[item.path];
    if (meta != null && meta.title.isNotEmpty) return meta.title;
    final base = _stripExt(item.name);
    final sep = base.indexOf(' - ');
    if (sep > 1 && sep < 42 && sep + 3 < base.length) {
      return base.substring(sep + 3).trim();
    }
    return base;
  }

  String _stripExt(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  List<ExplorerItem> _sortedTracks() {
    final list = List<ExplorerItem>.from(widget.audioFiles);
    list.sort((a, b) {
      if (_sortMode == 'artist') {
        final aa = _artistFor(a).toLowerCase();
        final ba = _artistFor(b).toLowerCase();
        const unknown = 'неизвестный исполнитель';
        if (aa == unknown && ba != unknown) return 1;
        if (aa != unknown && ba == unknown) return -1;
        final cmp = aa.compareTo(ba);
        if (cmp != 0) return cmp;
        return _titleFor(a).toLowerCase().compareTo(_titleFor(b).toLowerCase());
      }
      if (_sortMode == 'date') {
        return b.modified.compareTo(a.modified);
      }
      return _titleFor(a).toLowerCase().compareTo(_titleFor(b).toLowerCase());
    });
    return list;
  }

  Future<void> _play(ExplorerItem track, List<ExplorerItem> queue) async {
    setState(() => _playingPath = track.path);
    await widget.onPlayTrack(track, queue);
  }

  Future<void> _savePlaylists(List<AudioPlaylist> updated) async {
    setState(() => _playlists = updated);
    await widget.onPlaylistsChanged(updated);
  }

  Future<void> _createPlaylistDialog({ExplorerItem? initialTrack}) async {
    final ctrl = TextEditingController();
    final createdName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Новый плейлист',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Например: В дорогу, Спорт, Любимые',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              final text = ctrl.text.trim();
              if (text.isNotEmpty) Navigator.pop(ctx, text);
            },
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (createdName == null || createdName.isEmpty) return;

    final pl = AudioPlaylist(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}',
      name: createdName,
      trackPaths: initialTrack != null ? [initialTrack.path] : [],
      createdAt: DateTime.now(),
    );
    await _savePlaylists([pl, ..._playlists]);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Плейлист «$createdName» создан')),
      );
    }
  }

  Future<void> _showAddToPlaylistSheet(ExplorerItem track) async {
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Добавить «${_titleFor(track)}» в плейлист',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFF14B8A6),
                  child: Icon(Icons.add_rounded, color: Colors.white),
                ),
                title: const Text(
                  'Создать новый плейлист',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _createPlaylistDialog(initialTrack: track);
                },
              ),
              if (_playlists.isNotEmpty) const Divider(),
              ..._playlists.map((pl) {
                final exists = pl.trackPaths.contains(track.path);
                return ListTile(
                  leading: Icon(
                    exists ? Icons.check_circle_rounded : Icons.queue_music_rounded,
                    color: exists ? const Color(0xFF10B981) : const Color(0xFF6366F1),
                  ),
                  title: Text(pl.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${pl.trackPaths.length} трек.'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    if (exists) return;
                    final updated = _playlists.map((p) {
                      if (p.id != pl.id) return p;
                      return p.copyWith(trackPaths: [...p.trackPaths, track.path]);
                    }).toList();
                    await _savePlaylists(updated);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Добавлено в «${pl.name}»')),
                      );
                    }
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openPlaylistDetails(AudioPlaylist playlist) async {
    final byPath = {for (final f in widget.audioFiles) f.path: f};
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final current = _playlists.firstWhere(
              (p) => p.id == playlist.id,
              orElse: () => playlist,
            );
            final tracks = current.trackPaths
                .map((p) => byPath[p])
                .whereType<ExplorerItem>()
                .toList();

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.72,
              maxChildSize: 0.92,
              minChildSize: 0.45,
              builder: (_, scrollCtrl) => SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: (kPalette['emerald'] ?? kPalette['cyan']!).gradient,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.queue_music_rounded, color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  current.name,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  pluralize(tracks.length, 'трек', 'трека', 'треков'),
                                  style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                                ),
                              ],
                            ),
                          ),
                          if (tracks.isNotEmpty)
                            FilledButton.icon(
                              onPressed: () {
                                _play(tracks.first, tracks);
                                Navigator.pop(ctx);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF14B8A6),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded, size: 19),
                              label: const Text('Играть'),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await _pickTracksForPlaylist(current);
                            setModalState(() {});
                          },
                          icon: const Icon(Icons.playlist_add_rounded),
                          label: const Text('Добавить или убрать треки'),
                        ),
                      ),
                    ),
                    const Divider(),
                    Expanded(
                      child: tracks.isEmpty
                          ? Center(
                              child: Text(
                                'В плейлисте пока нет треков',
                                style: TextStyle(color: Colors.grey.shade500),
                              ),
                            )
                          : ListView.builder(
                              controller: scrollCtrl,
                              itemCount: tracks.length,
                              itemBuilder: (_, i) {
                                final t = tracks[i];
                                final active = _playingPath == t.path;
                                return ListTile(
                                  leading: _buildTrackCover(t, size: 42, active: active, radius: 11),
                                  title: Text(
                                    _titleFor(t),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: active ? const Color(0xFF14B8A6) : null,
                                    ),
                                  ),
                                  subtitle: Text(
                                    _artistFor(t),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                                    onPressed: () async {
                                      final nextPaths = List<String>.from(current.trackPaths)
                                        ..remove(t.path);
                                      final updated = _playlists
                                          .map((p) => p.id == current.id
                                              ? p.copyWith(trackPaths: nextPaths)
                                              : p)
                                          .toList();
                                      await _savePlaylists(updated);
                                      setModalState(() {});
                                    },
                                  ),
                                  onTap: () => _play(t, tracks),
                                );
                              },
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

  Future<void> _pickTracksForPlaylist(AudioPlaylist playlist) async {
    final selected = Set<String>.from(playlist.trackPaths);
    final tracks = _sortedTracks();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.92,
          builder: (_, ctrl) => SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Треки для «${playlist.name}» (${selected.length})',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Сохранить'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    controller: ctrl,
                    itemCount: tracks.length,
                    itemBuilder: (_, i) {
                      final t = tracks[i];
                      final checked = selected.contains(t.path);
                      return CheckboxListTile(
                        value: checked,
                        activeColor: const Color(0xFF14B8A6),
                        title: Text(
                          _titleFor(t),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                        subtitle: Text(
                          _artistFor(t),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onChanged: (v) {
                          setModalState(() {
                            if (v == true) {
                              selected.add(t.path);
                            } else {
                              selected.remove(t.path);
                            }
                          });
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved == true) {
      final updated = _playlists
          .map((p) => p.id == playlist.id
              ? p.copyWith(trackPaths: selected.toList())
              : p)
          .toList();
      await _savePlaylists(updated);
    }
  }

  bool _matchesAudioQuery(ExplorerItem item, String q) {
    if (q.isEmpty) return true;
    final meta = widget.metaCache[item.path];
    if (_titleFor(item).toLowerCase().contains(q)) return true;
    if (_artistFor(item).toLowerCase().contains(q)) return true;
    if (item.name.toLowerCase().contains(q)) return true;
    if (meta != null && meta.album.toLowerCase().contains(q)) return true;
    return false;
  }

  Widget _buildTrackTile(
    ExplorerItem item,
    List<ExplorerItem> queue,
    bool isDark, {
    int colorIndex = 0,
  }) {
    final active = _playingPath == item.path;
    final meta = widget.metaCache[item.path];
    final durStr = (meta != null && meta.durationMs > 0)
        ? ' • ${formatDurationMs(meta.durationMs)}'
        : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161B26) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: active
            ? Border.all(color: const Color(0xFF14B8A6), width: 1.5)
            : null,
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        leading: _buildTrackCover(
          item,
          size: 46,
          active: active,
          radius: 13,
          colorIndex: colorIndex,
        ),
        title: Text(
          _titleFor(item),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 15,
            color: active ? const Color(0xFF14B8A6) : null,
          ),
        ),
        subtitle: Text(
          '${_artistFor(item)}$durStr',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
        ),
        trailing: IconButton(
          tooltip: 'Добавить в плейлист',
          icon: const Icon(Icons.playlist_add_rounded),
          onPressed: () => _showAddToPlaylistSheet(item),
        ),
        onTap: () => _play(item, queue),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final q = _searchQuery.trim().toLowerCase();
    final sorted = _sortedTracks().where((f) => _matchesAudioQuery(f, q)).toList();

    // Группировка по исполнителям без учёта регистра (с учётом живого поиска)
    final artistDisplayNames = <String, String>{};
    final byArtistKey = <String, List<ExplorerItem>>{};
    for (final f in widget.audioFiles) {
      if (!_matchesAudioQuery(f, q)) continue;
      final rawArtist = _artistFor(f).trim();
      final key = rawArtist.toLowerCase();
      artistDisplayNames.putIfAbsent(key, () => rawArtist);
      byArtistKey.putIfAbsent(key, () => []).add(f);
    }
    final artistKeys = byArtistKey.keys.toList()
      ..sort((a, b) {
        const unk = 'неизвестный исполнитель';
        if (a == unk && b != unk) return 1;
        if (a != unk && b == unk) return -1;
        return a.compareTo(b);
      });

    // Авто-плейлисты по исполнителям (с учётом поиска)
    final autoArtistKeys = artistKeys
        .where((k) => k != 'неизвестный исполнитель' && (byArtistKey[k]?.isNotEmpty ?? false))
        .toList();

    final byPathAll = {for (final f in widget.audioFiles) f.path: f};
    final filteredPlaylists = q.isEmpty
        ? _playlists
        : _playlists.where((pl) {
            if (pl.name.toLowerCase().contains(q)) return true;
            return pl.trackPaths.any((p) {
              final f = byPathAll[p];
              return f != null && _matchesAudioQuery(f, q);
            });
          }).toList();

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Аудиотека',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          actions: [
            IconButton(
              onPressed: () => _createPlaylistDialog(),
              tooltip: 'Создать плейлист',
              icon: const Icon(Icons.playlist_add_rounded),
            ),
          ],
          bottom: const TabBar(
            indicatorColor: Color(0xFF14B8A6),
            labelColor: Color(0xFF14B8A6),
            labelStyle: TextStyle(fontWeight: FontWeight.w800),
            tabs: [
              Tab(text: 'Все треки'),
              Tab(text: 'Исполнители'),
              Tab(text: 'Плейлисты'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (_loadingMeta)
              const LinearProgressIndicator(
                minHeight: 2.5,
                color: Color(0xFF14B8A6),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  hintText: 'Поиск по названию трека или исполнителю...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 21),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  isDense: true,
                  fillColor: isDark ? const Color(0xFF161B26) : Colors.white,
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  // 1. Все треки с сортировкой (по умолчанию — по исполнителю)
                  Column(
                    children: [
                      SizedBox(
                        height: 46,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          children: [
                            for (final opt in const [
                              ('artist', 'По исполнителю'),
                              ('name', 'По названию'),
                              ('date', 'По дате'),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: _sortMode == opt.$1 ? Colors.white : null,
                                    ),
                                  ),
                                  selected: _sortMode == opt.$1,
                                  selectedColor: const Color(0xFF14B8A6),
                                  onSelected: (_) =>
                                      setState(() => _sortMode = opt.$1),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: sorted.isEmpty
                            ? Center(
                                child: Text(
                                  q.isEmpty
                                      ? 'Аудиофайлы на устройстве не найдены'
                                      : 'По запросу «$_searchQuery» треки не найдены',
                                  style: TextStyle(color: Colors.grey.shade500),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                                itemCount: sorted.length,
                                itemBuilder: (_, i) => _buildTrackTile(
                                  sorted[i],
                                  sorted,
                                  isDark,
                                  colorIndex: i,
                                ),
                              ),
                      ),
                    ],
                  ),

                  // 2. Исполнители (единый плейлист на каждого исполнителя + обложки)
                  artistKeys.isEmpty
                      ? Center(
                          child: Text(
                            'Нет исполнителей',
                            style: TextStyle(color: Colors.grey.shade500),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                          itemCount: artistKeys.length,
                          itemBuilder: (_, i) {
                            final key = artistKeys[i];
                            final artist = artistDisplayNames[key]!;
                            final tracks = List<ExplorerItem>.from(byArtistKey[key]!)
                              ..sort((a, b) => _titleFor(a)
                                  .toLowerCase()
                                  .compareTo(_titleFor(b).toLowerCase()));
                            final coverItem = _firstTrackWithArt(tracks);
                            final totalMs = tracks.fold<int>(
                              0,
                              (s, t) => s + (widget.metaCache[t.path]?.durationMs ?? 0),
                            );
                            final totalDur = totalMs > 0 ? ' • ${formatDurationMs(totalMs)}' : '';

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF161B26) : Colors.white,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: ExpansionTile(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                leading: coverItem != null && _artPathFor(coverItem).isNotEmpty
                                    ? _buildTrackCover(coverItem, size: 44, radius: 13)
                                    : CircleAvatar(
                                        radius: 22,
                                        backgroundColor:
                                            const Color(0xFF14B8A6).withAlpha(32),
                                        child: const Icon(
                                          Icons.person_rounded,
                                          color: Color(0xFF14B8A6),
                                        ),
                                      ),
                                title: Text(
                                  artist,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14.5,
                                  ),
                                ),
                                subtitle: Text(
                                  '${pluralize(tracks.length, 'трек', 'трека', 'треков')}$totalDur',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Сохранить как плейлист',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.playlist_add_check_rounded,
                                        size: 22,
                                      ),
                                      onPressed: () =>
                                          _saveArtistAsPlaylist(artist, tracks),
                                    ),
                                    IconButton(
                                      tooltip: 'Слушать плейлист исполнителя',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.play_circle_filled_rounded,
                                        color: Color(0xFF14B8A6),
                                        size: 28,
                                      ),
                                      onPressed: () => _play(tracks.first, tracks),
                                    ),
                                  ],
                                ),
                                children: tracks.asMap().entries.map((entry) {
                                  final idx = entry.key;
                                  final t = entry.value;
                                  return ListTile(
                                    dense: true,
                                    leading: _buildTrackCover(
                                      t,
                                      size: 36,
                                      active: _playingPath == t.path,
                                      radius: 9,
                                      colorIndex: idx,
                                    ),
                                    title: Text(
                                      _titleFor(t),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: _playingPath == t.path
                                            ? const Color(0xFF14B8A6)
                                            : null,
                                      ),
                                    ),
                                    trailing: IconButton(
                                      icon: const Icon(Icons.playlist_add_rounded, size: 20),
                                      onPressed: () => _showAddToPlaylistSheet(t),
                                    ),
                                    onTap: () => _play(t, tracks),
                                  );
                                }).toList(),
                              ),
                            );
                          },
                        ),

                  // 3. Плейлисты (Пользовательские + Авто-плейлисты по исполнителям)
                  ListView(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () => _createPlaylistDialog(),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF14B8A6),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text(
                            'Создать плейлист',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (filteredPlaylists.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            'Мои плейлисты',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ),
                        ...filteredPlaylists.map((pl) {
                          final byPath = {for (final f in widget.audioFiles) f.path: f};
                          final plTracks = pl.trackPaths
                              .map((p) => byPath[p])
                              .whereType<ExplorerItem>()
                              .toList();
                          final coverItem = _firstTrackWithArt(plTracks);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF161B26) : Colors.white,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                              leading: coverItem != null && _artPathFor(coverItem).isNotEmpty
                                  ? _buildTrackCover(coverItem, size: 46, radius: 13)
                                  : Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        gradient: (kPalette['emerald'] ?? kPalette['indigo']!)
                                            .gradient,
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                      child: const Icon(
                                        Icons.queue_music_rounded,
                                        color: Colors.white,
                                      ),
                                    ),
                              title: Text(
                                pl.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              subtitle: Text(
                                pluralize(pl.trackPaths.length, 'трек', 'трека', 'треков'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                              trailing: IconButton(
                                tooltip: 'Удалить плейлист',
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: Color(0xFFE11D48),
                                ),
                                onPressed: () async {
                                  final updated = _playlists
                                      .where((p) => p.id != pl.id)
                                      .toList();
                                  await _savePlaylists(updated);
                                },
                              ),
                              onTap: () => _openPlaylistDetails(pl),
                            ),
                          );
                        }),
                        const SizedBox(height: 10),
                      ],

                      if (autoArtistKeys.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            'Плейлисты по исполнителям (${autoArtistKeys.length})',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ),
                        ...autoArtistKeys.map((key) {
                          final artist = artistDisplayNames[key]!;
                          final tracks = List<ExplorerItem>.from(byArtistKey[key]!)
                            ..sort((a, b) => _titleFor(a)
                                .toLowerCase()
                                .compareTo(_titleFor(b).toLowerCase()));
                          final coverItem = _firstTrackWithArt(tracks);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF161B26) : Colors.white,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                              leading: coverItem != null && _artPathFor(coverItem).isNotEmpty
                                  ? _buildTrackCover(coverItem, size: 46, radius: 13)
                                  : Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        gradient: (kPalette['indigo'] ?? kPalette['cyan']!)
                                            .gradient,
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                      child: const Icon(
                                        Icons.album_rounded,
                                        color: Colors.white,
                                      ),
                                    ),
                              title: Text(
                                artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              subtitle: Text(
                                pluralize(tracks.length, 'трек', 'трека', 'треков'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                              trailing: IconButton(
                                tooltip: 'Слушать плейлист',
                                icon: const Icon(
                                  Icons.play_circle_filled_rounded,
                                  color: Color(0xFF14B8A6),
                                  size: 30,
                                ),
                                onPressed: () => _play(tracks.first, tracks),
                              ),
                              onTap: () => _play(tracks.first, tracks),
                            ),
                          );
                        }),
                      ] else if (_playlists.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF161B26) : Colors.white,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                Icons.queue_music_rounded,
                                size: 46,
                                color: Colors.grey.shade400,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'У вас пока нет плейлистов.\nСоздайте первый или добавьте треки с тегами исполнителей!',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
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
   12. PURE-DART ГЕНЕРАТОР QR-КОДА (ISO/IEC 18004, VERSIONS 1–6, EC LEVEL L)
   ========================================================================= */

class QrCodeMatrix {
  final int version;
  final int size;
  final List<List<bool>> modules;

  const QrCodeMatrix({
    required this.version,
    required this.size,
    required this.modules,
  });

  // (version, dataCodewords, ecPerBlock, blocks, alignmentCenters)
  static const List<({int v, int dataCw, int ecCw, int blocks, List<int> align})>
      _specs = [
    (v: 1, dataCw: 19, ecCw: 7, blocks: 1, align: []),
    (v: 2, dataCw: 34, ecCw: 10, blocks: 1, align: [6, 18]),
    (v: 3, dataCw: 55, ecCw: 15, blocks: 1, align: [6, 22]),
    (v: 4, dataCw: 80, ecCw: 20, blocks: 1, align: [6, 26]),
    (v: 5, dataCw: 108, ecCw: 26, blocks: 1, align: [6, 30]),
    (v: 6, dataCw: 136, ecCw: 18, blocks: 2, align: [6, 34]),
  ];

  static QrCodeMatrix encode(String text) {
    final payload = utf8.encode(text);
    final spec = _specs.firstWhere(
      (s) => payload.length <= s.dataCw - 2,
      orElse: () => _specs.last,
    );
    final maxBytes = spec.dataCw - 2;
    final trimmed =
        payload.length <= maxBytes ? payload : payload.sublist(0, maxBytes);

    // 1. Битовый поток (Byte mode 0100 + 8-bit len + bytes + terminator + pad)
    final bits = <int>[];
    void appendBits(int value, int count) {
      for (int i = count - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    appendBits(0x4, 4);
    appendBits(trimmed.length, 8);
    for (final b in trimmed) {
      appendBits(b, 8);
    }

    final totalDataBits = spec.dataCw * 8;
    final termLen = math.min(4, totalDataBits - bits.length);
    for (int i = 0; i < termLen; i++) {
      bits.add(0);
    }
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    const padBytes = [0xEC, 0x11];
    int padIdx = 0;
    while (bits.length < totalDataBits) {
      appendBits(padBytes[padIdx % 2], 8);
      padIdx++;
    }

    final dataCodewords = <int>[];
    for (int i = 0; i < bits.length; i += 8) {
      int byte = 0;
      for (int b = 0; b < 8; b++) {
        byte = (byte << 1) | bits[i + b];
      }
      dataCodewords.add(byte);
    }

    // 2. Reed-Solomon EC & interleaving
    final blockSize = spec.dataCw ~/ spec.blocks;
    final dataBlocks = <List<int>>[];
    final ecBlocks = <List<int>>[];
    for (int b = 0; b < spec.blocks; b++) {
      final chunk = dataCodewords.sublist(b * blockSize, (b + 1) * blockSize);
      dataBlocks.add(chunk);
      ecBlocks.add(_rsCompute(chunk, spec.ecCw));
    }

    final finalCodewords = <int>[];
    for (int i = 0; i < blockSize; i++) {
      for (final blk in dataBlocks) {
        finalCodewords.add(blk[i]);
      }
    }
    for (int i = 0; i < spec.ecCw; i++) {
      for (final blk in ecBlocks) {
        finalCodewords.add(blk[i]);
      }
    }

    // 3. Построение матрицы
    final n = 17 + 4 * spec.v;
    final mat = List.generate(n, (_) => List<bool>.filled(n, false));
    final isFunc = List.generate(n, (_) => List<bool>.filled(n, false));

    void setFunc(int r, int c, bool dark) {
      if (r < 0 || c < 0 || r >= n || c >= n) return;
      mat[r][c] = dark;
      isFunc[r][c] = true;
    }

    void drawFinder(int top, int left) {
      for (int dr = -1; dr <= 7; dr++) {
        for (int dc = -1; dc <= 7; dc++) {
          final r = top + dr;
          final c = left + dc;
          if (r < 0 || c < 0 || r >= n || c >= n) continue;
          final inBorder =
              dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6 &&
              (dr == 0 || dr == 6 || dc == 0 || dc == 6);
          final inCenter = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4;
          setFunc(r, c, inBorder || inCenter);
        }
      }
    }

    drawFinder(0, 0);
    drawFinder(0, n - 7);
    drawFinder(n - 7, 0);

    // Timing patterns
    for (int i = 8; i < n - 8; i++) {
      setFunc(6, i, i % 2 == 0);
      setFunc(i, 6, i % 2 == 0);
    }

    // Alignment patterns (Versions 2..6)
    for (final ar in spec.align) {
      for (final ac in spec.align) {
        if ((ar == 6 && ac == 6) ||
            (ar == 6 && ac == n - 7) ||
            (ar == n - 7 && ac == 6)) {
          continue;
        }
        for (int dr = -2; dr <= 2; dr++) {
          for (int dc = -2; dc <= 2; dc++) {
            final dist = math.max(dr.abs(), dc.abs());
            setFunc(ar + dr, ac + dc, dist != 1);
          }
        }
      }
    }

    // Reserve format info & dark module
    for (int i = 0; i <= 8; i++) {
      if (i != 6) {
        isFunc[8][i] = true;
        isFunc[i][8] = true;
      }
    }
    for (int i = 0; i < 8; i++) {
      isFunc[8][n - 1 - i] = true;
      isFunc[n - 1 - i][8] = true;
    }
    setFunc(4 * spec.v + 9, 8, true);

    // 4. Зигзаг-размещение битов данных
    final allBits = <bool>[];
    for (final cw in finalCodewords) {
      for (int b = 7; b >= 0; b--) {
        allBits.add(((cw >> b) & 1) == 1);
      }
    }
    int bitPos = 0;
    bool upward = true;
    for (int right = n - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (int step = 0; step < n; step++) {
        final r = upward ? (n - 1 - step) : step;
        for (int j = 0; j < 2; j++) {
          final c = right - j;
          if (!isFunc[r][c]) {
            mat[r][c] = bitPos < allBits.length ? allBits[bitPos] : false;
            bitPos++;
          }
        }
      }
      upward = !upward;
    }

    // 5. Подбор лучшей маски (0..7) и запись BCH(15,5) format info
    int bestMask = 0;
    int bestPenalty = 1 << 30;
    List<List<bool>> bestMat = mat;

    for (int mask = 0; mask < 8; mask++) {
      final candidate = List.generate(n, (r) => List<bool>.from(mat[r]));
      for (int r = 0; r < n; r++) {
        for (int c = 0; c < n; c++) {
          if (!isFunc[r][c] && _maskBit(mask, r, c)) {
            candidate[r][c] = !candidate[r][c];
          }
        }
      }
      _writeFormatBits(candidate, mask);
      final pen = _penaltyScore(candidate);
      if (pen < bestPenalty) {
        bestPenalty = pen;
        bestMask = mask;
        bestMat = candidate;
      }
    }
    // ignore: unused_local_variable
    final _ = bestMask;

    return QrCodeMatrix(version: spec.v, size: n, modules: bestMat);
  }

  static bool _maskBit(int mask, int r, int c) {
    switch (mask) {
      case 0:
        return (r + c) % 2 == 0;
      case 1:
        return r % 2 == 0;
      case 2:
        return c % 3 == 0;
      case 3:
        return (r + c) % 3 == 0;
      case 4:
        return ((r ~/ 2) + (c ~/ 3)) % 2 == 0;
      case 5:
        return ((r * c) % 2) + ((r * c) % 3) == 0;
      case 6:
        return ((((r * c) % 2) + ((r * c) % 3)) % 2) == 0;
      default:
        return ((((r + c) % 2) + ((r * c) % 3)) % 2) == 0;
    }
  }

  static void _writeFormatBits(List<List<bool>> m, int mask) {
    // EC Level L = 01
    final data = (0x01 << 3) | (mask & 0x07);
    int rem = data << 10;
    for (int i = 14; i >= 10; i--) {
      if (((rem >> i) & 1) != 0) {
        rem ^= (0x537 << (i - 10));
      }
    }
    final fmt = ((data << 10) | rem) ^ 0x5412;
    final n = m.length;

    for (int k = 0; k < 15; k++) {
      final bit = ((fmt >> (14 - k)) & 1) == 1;
      // Copy 1 (top-left)
      if (k < 6) {
        m[8][k] = bit;
      } else if (k == 6) {
        m[8][7] = bit;
      } else if (k == 7) {
        m[8][8] = bit;
      } else if (k == 8) {
        m[7][8] = bit;
      } else {
        m[14 - k][8] = bit;
      }

      // Copy 2 (bottom-left & top-right)
      if (k < 7) {
        m[n - 1 - k][8] = bit;
      } else {
        m[8][n - 15 + k] = bit;
      }
    }
  }

  static int _penaltyScore(List<List<bool>> m) {
    final n = m.length;
    int score = 0;
    for (int r = 0; r < n; r++) {
      int run = 1;
      for (int c = 1; c < n; c++) {
        if (m[r][c] == m[r][c - 1]) {
          run++;
        } else {
          if (run >= 5) score += 3 + (run - 5);
          run = 1;
        }
      }
      if (run >= 5) score += 3 + (run - 5);
    }
    for (int c = 0; c < n; c++) {
      int run = 1;
      for (int r = 1; r < n; r++) {
        if (m[r][c] == m[r - 1][c]) {
          run++;
        } else {
          if (run >= 5) score += 3 + (run - 5);
          run = 1;
        }
      }
      if (run >= 5) score += 3 + (run - 5);
    }
    for (int r = 0; r < n - 1; r++) {
      for (int c = 0; c < n - 1; c++) {
        final v = m[r][c];
        if (v == m[r][c + 1] && v == m[r + 1][c] && v == m[r + 1][c + 1]) {
          score += 3;
        }
      }
    }
    return score;
  }

  static int _gfMul(int x, int y) {
    int r = 0;
    int a = x;
    int b = y;
    while (b > 0) {
      if ((b & 1) != 0) r ^= a;
      a <<= 1;
      if ((a & 0x100) != 0) a ^= 0x11D;
      b >>= 1;
    }
    return r;
  }

  static List<int> _rsGenerator(int degree) {
    List<int> poly = [1];
    int root = 1;
    for (int i = 0; i < degree; i++) {
      final next = List<int>.filled(poly.length + 1, 0);
      for (int j = 0; j < poly.length; j++) {
        next[j] ^= poly[j];
        next[j + 1] ^= _gfMul(poly[j], root);
      }
      poly = next;
      root = _gfMul(root, 2);
    }
    return poly;
  }

  static List<int> _rsCompute(List<int> data, int ecCount) {
    final gen = _rsGenerator(ecCount);
    final rem = List<int>.filled(ecCount, 0);
    for (final byte in data) {
      final factor = byte ^ rem[0];
      for (int i = 0; i < ecCount - 1; i++) {
        rem[i] = rem[i + 1] ^ _gfMul(gen[i + 1], factor);
      }
      rem[ecCount - 1] = _gfMul(gen[ecCount], factor);
    }
    return rem;
  }
}

class QrCodeWidget extends StatelessWidget {
  final String data;
  final double size;

  const QrCodeWidget({
    super.key,
    required this.data,
    this.size = 210,
  });

  @override
  Widget build(BuildContext context) {
    final matrix = QrCodeMatrix.encode(data);
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(24),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _QrPainter(matrix),
        size: Size.square(size - 28),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrCodeMatrix matrix;

  _QrPainter(this.matrix);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF0F172A)
      ..style = PaintingStyle.fill;
    final cell = size.width / matrix.size;
    for (int r = 0; r < matrix.size; r++) {
      for (int c = 0; c < matrix.size; c++) {
        if (matrix.modules[r][c]) {
          canvas.drawRect(
            Rect.fromLTWH(
              c * cell,
              r * cell,
              cell + 0.35,
              cell + 0.35,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.matrix != matrix;
}

/* =========================================================================
   13. ВСТРОЕННЫЙ «WI-FI ПЕРЕДАТЧИК» (ОБМЕН С ПК / ТЕЛЕФОНОМ ПО QR-КОДУ)
   ========================================================================= */

class _WifiTargetFolder {
  final String relPath;
  final String label;
  final String fullPath;
  final bool isQuick;

  const _WifiTargetFolder({
    required this.relPath,
    required this.label,
    required this.fullPath,
    this.isQuick = false,
  });

  Map<String, dynamic> toJson() => {
        'relPath': relPath,
        'label': label,
        'isQuick': isQuick,
      };
}

class _WifiPendingUpload {
  final String id;
  final String tempPath;
  final String originalName;
  final String targetDirPath;
  final String targetRelPath;
  final String folderLabel;
  final int bytes;
  final String timeStr;

  const _WifiPendingUpload({
    required this.id,
    required this.tempPath,
    required this.originalName,
    required this.targetDirPath,
    required this.targetRelPath,
    required this.folderLabel,
    required this.bytes,
    required this.timeStr,
  });
}

class _WifiReceivedItem {
  final String name;
  final String folderLabel;
  final int bytes;
  final String timeStr;

  const _WifiReceivedItem({
    required this.name,
    required this.folderLabel,
    required this.bytes,
    required this.timeStr,
  });
}

class WifiTransferScreen extends StatefulWidget {
  final List<ExplorerItem> initialFiles;
  final String downloadDirPath;
  final String storageRootPath;

  const WifiTransferScreen({
    super.key,
    required this.initialFiles,
    required this.downloadDirPath,
    this.storageRootPath = '/storage/emulated/0',
  });

  @override
  State<WifiTransferScreen> createState() => _WifiTransferScreenState();
}

class _WifiTransferScreenState extends State<WifiTransferScreen>
    with WidgetsBindingObserver {
  HttpServer? _server;
  String? _serverUrl;
  String? _error;
  bool _starting = true;
  bool _uploadedAny = false;
  bool _appIsDark = true;
  bool _processingPending = false;
  int _pendingSeq = 0;

  // Режим передачи: false = «Одна сеть Wi-Fi», true = «Точка доступа (офлайн без интернета)»
  bool _hotspotMode = false;
  bool _hotspotActive = false;
  bool _hotspotStarting = false;
  bool _manualHotspotDetected = false;
  bool _showWifiJoinQr = false;
  String? _hotspotSsid;
  String? _hotspotPassword;
  String? _hotspotError;

  late List<ExplorerItem> _sharedFiles;
  final List<_WifiPendingUpload> _pendingUploads = [];
  final Map<String, Map<String, dynamic>> _uploadStatuses = {};
  final Map<int, String> _sharedClientStatus = {};
  final List<_WifiReceivedItem> _receivedFiles = [];
  final List<String> _logs = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NativeBridge.setHotspotStoppedHandler(_onSystemHotspotStopped);
    _sharedFiles = List<ExplorerItem>.from(widget.initialFiles);
    for (int i = 0; i < _sharedFiles.length; i++) {
      _sharedClientStatus[i] = 'pending';
    }
    _startServer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Если пользователь включал системную точку доступа в настройках и вернулся — автоматически подхватываем адрес
    if (state == AppLifecycleState.resumed && _hotspotMode && !_hotspotActive) {
      _detectManualHotspotAndStart(showNotFoundError: false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NativeBridge.setHotspotStoppedHandler(null);
    if (_hotspotActive) {
      NativeBridge.stopLocalHotspot();
    }
    _server?.close(force: true);
    _cleanupPendingTempFilesSync();
    super.dispose();
  }

  void _onSystemHotspotStopped() {
    if (!mounted) return;
    setState(() {
      _hotspotActive = false;
      _hotspotSsid = null;
      _hotspotPassword = null;
      _showWifiJoinQr = false;
    });
    _addLog('Локальная точка доступа остановлена системой');
  }

  void _cleanupPendingTempFilesSync() {
    for (final p in _pendingUploads) {
      try {
        final f = File(p.tempPath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  void _addLog(String msg) {
    if (!mounted) return;
    final now = DateTime.now();
    final t =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    setState(() {
      _logs.insert(0, '$t • $msg');
      if (_logs.length > 35) _logs.removeLast();
    });
  }

  String _cleanRoot() {
    final r = widget.storageRootPath.trim();
    if (r.isEmpty) return '/storage/emulated/0';
    return r.endsWith('/') && r.length > 1 ? r.substring(0, r.length - 1) : r;
  }

  Future<Directory> _ensureStagingDir() async {
    final primary = Directory('${_cleanRoot()}/.ProvodnikWifiPending');
    try {
      if (!await primary.exists()) {
        await primary.create(recursive: true);
      }
      final nomedia = File('${primary.path}/.nomedia');
      if (!await nomedia.exists()) {
        await nomedia.writeAsString('');
      }
      return primary;
    } catch (_) {
      final fallback = Directory('${Directory.systemTemp.path}/provodnik_wifi_pending');
      if (!await fallback.exists()) {
        await fallback.create(recursive: true);
      }
      return fallback;
    }
  }

  List<_WifiTargetFolder> _collectTargetFolders() {
    final root = _cleanRoot();
    final dlPath = widget.downloadDirPath.isNotEmpty
        ? widget.downloadDirPath
        : '$root/Download';

    return <_WifiTargetFolder>[
      _WifiTargetFolder(
        relPath: 'Download',
        label: 'Загрузки',
        fullPath: dlPath,
        isQuick: true,
      ),
      _WifiTargetFolder(
        relPath: 'Documents',
        label: 'Документы',
        fullPath: '$root/Documents',
        isQuick: true,
      ),
      _WifiTargetFolder(
        relPath: 'Pictures',
        label: 'Изображения',
        fullPath: '$root/Pictures',
        isQuick: true,
      ),
      _WifiTargetFolder(
        relPath: 'Movies',
        label: 'Видео',
        fullPath: '$root/Movies',
        isQuick: true,
      ),
      _WifiTargetFolder(
        relPath: 'Music',
        label: 'Музыка',
        fullPath: '$root/Music',
        isQuick: true,
      ),
    ];
  }

  _WifiTargetFolder _resolveTargetFolder(String? rawRel) {
    final folders = _collectTargetFolders();
    final trimmed = (rawRel ?? '').trim().replaceAll('\\', '/');
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'download') {
      return folders.first;
    }
    for (final f in folders) {
      if (f.relPath.toLowerCase() == trimmed.toLowerCase()) {
        return f;
      }
    }
    final segments = trimmed
        .split('/')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && s != '.' && s != '..')
        .toList();
    if (segments.isEmpty) return folders.first;
    final cleanRel = segments.join('/');
    final root = _cleanRoot();
    return _WifiTargetFolder(
      relPath: cleanRel,
      label: cleanRel,
      fullPath: '$root/$cleanRel',
    );
  }

  Future<bool> _acceptPendingUpload(_WifiPendingUpload item, {bool silent = false}) async {
    try {
      final src = File(item.tempPath);
      if (!await src.exists()) {
        _uploadStatuses[item.id] = {
          'status': 'rejected',
          'savedName': item.originalName,
        };
        if (mounted) {
          setState(() {
            _pendingUploads.removeWhere((p) => p.id == item.id);
          });
        }
        return false;
      }
      final targetDir = Directory(item.targetDirPath);
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      final destPath = _uniquePath(item.targetDirPath, item.originalName);
      try {
        await src.rename(destPath);
      } catch (_) {
        await src.copy(destPath);
        try {
          await src.delete();
        } catch (_) {}
      }
      await NativeBridge.notifyMediaScanner([destPath]);
      _uploadedAny = true;
      final savedName = destPath.split('/').last;
      final now = DateTime.now();
      final timeStr =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
      _uploadStatuses[item.id] = {
        'status': 'accepted',
        'savedName': savedName,
      };
      if (mounted) {
        setState(() {
          _pendingUploads.removeWhere((p) => p.id == item.id);
          _receivedFiles.insert(
            0,
            _WifiReceivedItem(
              name: savedName,
              folderLabel: item.folderLabel,
              bytes: item.bytes,
              timeStr: timeStr,
            ),
          );
        });
      }
      _addLog('Подтверждён → ${item.folderLabel}: $savedName (${formatBytes(item.bytes)})');
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Сохранено в «${item.folderLabel}»: $savedName')),
        );
      }
      return true;
    } catch (e) {
      _addLog('Ошибка сохранения ${item.originalName}: $e');
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить ${item.originalName}: $e')),
        );
      }
      return false;
    }
  }

  Future<void> _rejectPendingUpload(_WifiPendingUpload item, {bool silent = false}) async {
    try {
      final src = File(item.tempPath);
      if (await src.exists()) {
        await src.delete();
      }
    } catch (_) {}
    _uploadStatuses[item.id] = {
      'status': 'rejected',
      'savedName': item.originalName,
    };
    if (mounted) {
      setState(() {
        _pendingUploads.removeWhere((p) => p.id == item.id);
      });
    }
    _addLog('Отклонён файл: ${item.originalName}');
    if (!silent && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Отклонён: ${item.originalName}')),
      );
    }
  }

  Future<void> _acceptAllPendingUploads() async {
    if (_processingPending || _pendingUploads.isEmpty) return;
    setState(() => _processingPending = true);
    final batch = List<_WifiPendingUpload>.from(_pendingUploads);
    int accepted = 0;
    for (final item in batch) {
      final ok = await _acceptPendingUpload(item, silent: true);
      if (ok) accepted++;
    }
    if (mounted) {
      setState(() => _processingPending = false);
      if (accepted > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Подтверждено и сохранено: ${pluralize(accepted, 'файл', 'файла', 'файлов')}',
            ),
          ),
        );
      }
    }
  }

  Future<void> _rejectAllPendingUploads() async {
    if (_processingPending || _pendingUploads.isEmpty) return;
    setState(() => _processingPending = true);
    final batch = List<_WifiPendingUpload>.from(_pendingUploads);
    for (final item in batch) {
      await _rejectPendingUpload(item, silent: true);
    }
    if (mounted) {
      setState(() => _processingPending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Отклонено: ${pluralize(batch.length, 'файл', 'файла', 'файлов')}',
          ),
        ),
      );
    }
  }

  ContentType _contentTypeForFile(String name) {
    final dot = name.lastIndexOf('.');
    final ext = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return ContentType('image', 'jpeg');
      case 'png':
        return ContentType('image', 'png');
      case 'webp':
        return ContentType('image', 'webp');
      case 'gif':
        return ContentType('image', 'gif');
      case 'bmp':
        return ContentType('image', 'bmp');
      case 'tif':
      case 'tiff':
        return ContentType('image', 'tiff');
      case 'heic':
        return ContentType('image', 'heic');
      case 'heif':
        return ContentType('image', 'heif');
      case 'avif':
        return ContentType('image', 'avif');
      case 'svg':
        return ContentType('image', 'svg+xml');
      case 'mp4':
      case 'm4v':
        return ContentType('video', 'mp4');
      case 'mkv':
        return ContentType('video', 'x-matroska');
      case 'webm':
        return ContentType('video', 'webm');
      case 'mov':
        return ContentType('video', 'quicktime');
      case 'avi':
        return ContentType('video', 'x-msvideo');
      case 'mp3':
        return ContentType('audio', 'mpeg');
      case 'wav':
        return ContentType('audio', 'wav');
      case 'ogg':
        return ContentType('audio', 'ogg');
      case 'flac':
        return ContentType('audio', 'flac');
      case 'm4a':
        return ContentType('audio', 'mp4');
      case 'aac':
        return ContentType('audio', 'aac');
      case 'pdf':
        return ContentType('application', 'pdf');
      case 'zip':
        return ContentType('application', 'zip');
      case 'rar':
        return ContentType('application', 'vnd.rar');
      case '7z':
        return ContentType('application', 'x-7z-compressed');
      case 'apk':
        return ContentType('application', 'vnd.android.package-archive');
      case 'txt':
      case 'md':
      case 'log':
      case 'csv':
        return ContentType('text', 'plain', charset: 'utf-8');
      case 'json':
        return ContentType('application', 'json', charset: 'utf-8');
      case 'rtf':
        return ContentType('application', 'rtf');
      case 'odt':
        return ContentType('application', 'vnd.oasis.opendocument.text');
      case 'doc':
        return ContentType('application', 'msword');
      case 'docx':
        return ContentType(
          'application',
          'vnd.openxmlformats-officedocument.wordprocessingml.document',
        );
      case 'xls':
        return ContentType('application', 'vnd.ms-excel');
      case 'xlsx':
        return ContentType(
          'application',
          'vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        );
      case 'ppt':
        return ContentType('application', 'vnd.ms-powerpoint');
      case 'pptx':
        return ContentType(
          'application',
          'vnd.openxmlformats-officedocument.presentationml.presentation',
        );
      default:
        return ContentType.binary;
    }
  }

  String _detectExtFromBytesOrMime(Uint8List head, String mime) {
    if (head.length >= 4) {
      if (head[0] == 0x89 && head[1] == 0x50 && head[2] == 0x4E && head[3] == 0x47) return 'png';
      if (head[0] == 0xFF && head[1] == 0xD8 && head[2] == 0xFF) return 'jpg';
      if (head[0] == 0x25 && head[1] == 0x50 && head[2] == 0x44 && head[3] == 0x46) return 'pdf';
      if (head[0] == 0x47 && head[1] == 0x49 && head[2] == 0x46 && head[3] == 0x38) return 'gif';
      if (head[0] == 0x42 && head[1] == 0x4D) return 'bmp';
      if (head.length >= 12 &&
          head[0] == 0x52 && head[1] == 0x49 && head[2] == 0x46 && head[3] == 0x46 &&
          head[8] == 0x57 && head[9] == 0x45 && head[10] == 0x42 && head[11] == 0x50) {
        return 'webp';
      }
      if ((head[0] == 0x49 && head[1] == 0x49 && head[2] == 0x2A && head[3] == 0x00) ||
          (head[0] == 0x4D && head[1] == 0x4D && head[2] == 0x00 && head[3] == 0x2A)) {
        return 'tiff';
      }
      if (head[0] == 0x50 && head[1] == 0x4B && head[2] == 0x03 && head[3] == 0x04) {
        if (mime.contains('wordprocessingml')) return 'docx';
        if (mime.contains('spreadsheetml')) return 'xlsx';
        if (mime.contains('presentationml')) return 'pptx';
        if (mime.contains('opendocument.text')) return 'odt';
        return 'zip';
      }
      if (head.length >= 8 && head[4] == 0x66 && head[5] == 0x74 && head[6] == 0x79 && head[7] == 0x70) {
        return 'mp4';
      }
      if (head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) return 'mp3';
    }
    final m = mime.toLowerCase();
    if (m.contains('jpeg') || m.contains('jpg')) return 'jpg';
    if (m.contains('png')) return 'png';
    if (m.contains('webp')) return 'webp';
    if (m.contains('gif')) return 'gif';
    if (m.contains('bmp')) return 'bmp';
    if (m.contains('tiff')) return 'tiff';
    if (m.contains('pdf')) return 'pdf';
    if (m.contains('mp4')) return 'mp4';
    if (m.contains('mpeg') || m.contains('mp3')) return 'mp3';
    if (m.contains('wav')) return 'wav';
    if (m.contains('wordprocessingml')) return 'docx';
    if (m.contains('msword')) return 'doc';
    if (m.contains('text/plain')) return 'txt';
    return '';
  }

  String _asciiFallbackName(String name) {
    final replaced = name.replaceAll(RegExp(r'[^\x20-\x7E]'), '_').replaceAll('"', '_');
    return replaced.isEmpty ? 'file.bin' : replaced;
  }

  String _escapeWifiQr(String value) {
    return value
        .replaceAll('\\', '\\\\')
        .replaceAll(';', '\\;')
        .replaceAll(',', '\\,')
        .replaceAll(':', '\\:')
        .replaceAll('"', '\\"');
  }

  String _buildWifiJoinQrPayload(String ssid, String password) {
    final s = _escapeWifiQr(ssid);
    final p = _escapeWifiQr(password);
    if (p.isEmpty) return 'WIFI:T:nopass;S:$s;;';
    return 'WIFI:T:WPA;S:$s;P:$p;;';
  }

  Future<String?> _findLocalIpv4({bool preferHotspot = false}) async {
    if (preferHotspot) {
      final nativeInfo = await NativeBridge.getHotspotIp();
      final nativeIp = (nativeInfo?['ip'] as String?)?.trim() ?? '';
      final isHotspotIface = (nativeInfo?['isHotspotInterface'] as bool?) ?? false;
      if (nativeIp.isNotEmpty && isHotspotIface) {
        return nativeIp;
      }
      try {
        final ifaces = await NetworkInterface.list(
          type: InternetAddressType.IPv4,
          includeLinkLocal: false,
        );
        String? hotspotIp;
        String? lanIp;
        for (final iface in ifaces) {
          final name = iface.name.toLowerCase();
          final isAp = name.startsWith('ap') ||
              name.contains('softap') ||
              name.contains('swlan') ||
              name == 'wlan1' ||
              name == 'wlan2' ||
              name.contains('p2p') ||
              name.contains('rndis');
          for (final addr in iface.addresses) {
            final ip = addr.address;
            if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
            final isApSubnet = ip.startsWith('192.168.43.') ||
                ip.startsWith('192.168.49.') ||
                ip.startsWith('192.168.137.');
            if (isAp || isApSubnet) {
              hotspotIp = ip;
              break;
            }
            if ((ip.startsWith('192.168.') || ip.startsWith('10.') || ip.startsWith('172.')) &&
                lanIp == null) {
              lanIp = ip;
            }
          }
          if (hotspotIp != null) break;
        }
        if (hotspotIp != null) return hotspotIp;
        if (nativeIp.isNotEmpty) return nativeIp;
        if (lanIp != null) return lanIp;
      } catch (_) {
        if (nativeIp.isNotEmpty) return nativeIp;
      }
      return null;
    }

    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      String? preferred;
      String? fallback;
      for (final iface in ifaces) {
        final name = iface.name.toLowerCase();
        final isWifi = name.contains('wlan') ||
            name.contains('wifi') ||
            name.contains('en') ||
            name.contains('ap') ||
            name.contains('swlan');
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          final isLan = ip.startsWith('192.168.') ||
              ip.startsWith('10.') ||
              ip.startsWith('172.');
          if (isWifi && isLan) return ip;
          if (isLan && preferred == null) preferred = ip;
          fallback ??= ip;
        }
      }
      return preferred ?? fallback;
    } catch (_) {
      return null;
    }
  }

  Future<void> _switchTransferMode(bool toHotspot) async {
    if (_hotspotMode == toHotspot) return;
    if (!toHotspot) {
      if (_hotspotActive) {
        await NativeBridge.stopLocalHotspot();
      }
      if (!mounted) return;
      setState(() {
        _hotspotMode = false;
        _hotspotActive = false;
        _hotspotStarting = false;
        _manualHotspotDetected = false;
        _showWifiJoinQr = false;
        _hotspotSsid = null;
        _hotspotPassword = null;
        _hotspotError = null;
      });
      await _startServer(preferHotspot: false);
    } else {
      setState(() {
        _hotspotMode = true;
        _hotspotError = null;
        _manualHotspotDetected = false;
        _showWifiJoinQr = false;
      });
      // Если системная точка доступа уже включена — сразу подхватим её без лишних шагов
      await _detectManualHotspotAndStart(showNotFoundError: false);
    }
  }

  Future<void> _detectManualHotspotAndStart({bool showNotFoundError = true}) async {
    final info = await NativeBridge.getHotspotIp();
    final ip = (info?['ip'] as String?)?.trim() ?? '';
    final isHotspotIface = (info?['isHotspotInterface'] as bool?) ?? false;
    if (!mounted) return;
    if (ip.isNotEmpty && isHotspotIface) {
      setState(() {
        _manualHotspotDetected = true;
        _hotspotError = null;
      });
      await _startServer(preferHotspot: true, explicitIp: ip);
      _addLog('Обнаружена точка доступа: $ip');
      return;
    }
    if (showNotFoundError) {
      setState(() {
        _manualHotspotDetected = false;
        _hotspotError =
            'Активная точка доступа не найдена. Нажмите «Запустить точку доступа» выше или включите «Точку доступа / Режим модема» в настройках телефона.';
      });
    } else {
      setState(() {
        _manualHotspotDetected = false;
        _serverUrl = null;
        _starting = false;
        _error = null;
      });
    }
  }

  Future<void> _startLocalHotspotFlow() async {
    if (_hotspotStarting) return;
    setState(() {
      _hotspotStarting = true;
      _hotspotError = null;
      _manualHotspotDetected = false;
    });

    final res = await NativeBridge.startLocalHotspot();
    if (!mounted) return;

    final ok = (res['ok'] as bool?) ?? false;
    if (!ok) {
      final msg = (res['message'] as String?) ??
          'Не удалось автоматически запустить точку доступа. Попробуйте включить её в настройках телефона.';
      setState(() {
        _hotspotStarting = false;
        _hotspotActive = false;
        _hotspotError = msg;
      });
      _addLog('Точка доступа: $msg');
      return;
    }

    final ssid = (res['ssid'] as String?)?.trim() ?? '';
    final pass = (res['password'] as String?)?.trim() ?? '';

    setState(() {
      _hotspotActive = true;
      _hotspotSsid = ssid.isNotEmpty ? ssid : 'AndroidShare';
      _hotspotPassword = pass;
      _hotspotError = null;
    });
    _addLog('Локальная точка доступа создана: $_hotspotSsid');

    // Даём системе до ~2.5 сек поднять IPv4 интерфейс (ap0/swlan0/192.168.43.x)
    String? detectedIp;
    for (int attempt = 0; attempt < 6; attempt++) {
      await Future.delayed(Duration(milliseconds: attempt == 0 ? 350 : 450));
      if (!mounted || !_hotspotActive) return;
      final info = await NativeBridge.getHotspotIp();
      final ip = (info?['ip'] as String?)?.trim() ?? '';
      final isHotspotIface = (info?['isHotspotInterface'] as bool?) ?? false;
      if (ip.isNotEmpty && isHotspotIface) {
        detectedIp = ip;
        break;
      }
      final dartIp = await _findLocalIpv4(preferHotspot: true);
      if (dartIp != null &&
          (dartIp.startsWith('192.168.43.') ||
              dartIp.startsWith('192.168.49.') ||
              attempt >= 4)) {
        detectedIp = dartIp;
        break;
      }
    }

    if (!mounted) return;
    setState(() => _hotspotStarting = false);
    await _startServer(preferHotspot: true, explicitIp: detectedIp);
  }

  Future<void> _stopLocalHotspotFlow() async {
    await NativeBridge.stopLocalHotspot();
    await _server?.close(force: true);
    _server = null;
    if (!mounted) return;
    setState(() {
      _hotspotActive = false;
      _hotspotStarting = false;
      _manualHotspotDetected = false;
      _showWifiJoinQr = false;
      _hotspotSsid = null;
      _hotspotPassword = null;
      _serverUrl = null;
      _error = null;
      _starting = false;
    });
    _addLog('Локальная точка доступа остановлена');
  }

  Future<void> _startServer({bool? preferHotspot, String? explicitIp}) async {
    final useHotspot = preferHotspot ?? _hotspotMode;
    setState(() {
      _starting = true;
      _error = null;
    });
    await _server?.close(force: true);
    _server = null;

    final ip = (explicitIp != null && explicitIp.isNotEmpty)
        ? explicitIp
        : await _findLocalIpv4(preferHotspot: useHotspot);
    if (!mounted) return;
    if (ip == null) {
      setState(() {
        _starting = false;
        _serverUrl = null;
        _error = useHotspot
            ? 'Не удалось получить IP точки доступа.\nУбедитесь, что точка доступа включена, и нажмите «Обновить».'
            : 'Не найден локальный Wi-Fi адрес.\nПодключите телефон к Wi-Fi сети или переключитесь на вкладку «Точка доступа» для работы без интернета.';
      });
      return;
    }

    try {
      HttpServer srv;
      try {
        srv = await HttpServer.bind(InternetAddress.anyIPv4, 8080, shared: true);
      } catch (_) {
        srv = await HttpServer.bind(InternetAddress.anyIPv4, 0, shared: true);
      }
      _server = srv;
      final url = 'http://$ip:${srv.port}';
      srv.listen(_handleRequest);
      if (!mounted) return;
      setState(() {
        _serverUrl = url;
        _starting = false;
      });
      _addLog(useHotspot ? 'Сервер точки доступа: $url' : 'Сервер запущен: $url');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = 'Не удалось запустить сервер обмена: $e';
      });
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    req.response.headers.set('Cache-Control', 'no-store');
    req.response.headers.set('X-Content-Type-Options', 'nosniff');

    try {
      final path = req.uri.path;

      if (req.method == 'OPTIONS') {
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && path == '/') {
        final html = _buildWebPageHtml();
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.html;
        req.response.write(html);
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && path == '/folders') {
        final folders = _collectTargetFolders().map((f) => f.toJson()).toList();
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'ok': true, 'folders': folders}));
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && path == '/upload-status') {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'ok': true,
          'statuses': _uploadStatuses,
        }));
        await req.response.close();
        return;
      }

      if (req.method == 'POST' && path == '/client-confirm') {
        final action = (req.uri.queryParameters['action'] ?? '').toLowerCase();
        final idx = int.tryParse(req.uri.queryParameters['idx'] ?? '');
        if (idx != null && idx >= 0 && idx < _sharedFiles.length) {
          final item = _sharedFiles[idx];
          if (action == 'accept') {
            if (mounted) {
              setState(() => _sharedClientStatus[idx] = 'accepted');
            }
            _addLog('ПК подтвердил получение: ${item.name}');
          } else if (action == 'reject') {
            if (mounted) {
              setState(() => _sharedClientStatus[idx] = 'rejected');
            }
            _addLog('ПК отклонил файл: ${item.name}');
          } else if (action == 'pending') {
            if (mounted) {
              setState(() => _sharedClientStatus[idx] = 'pending');
            }
          }
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'ok': true}));
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && path.startsWith('/download/')) {
        final idx = int.tryParse(path.substring('/download/'.length));
        if (idx == null || idx < 0 || idx >= _sharedFiles.length) {
          req.response.statusCode = HttpStatus.notFound;
          req.response.write('Файл не найден');
          await req.response.close();
          return;
        }
        final item = _sharedFiles[idx];
        final file = File(item.path);
        if (!await file.exists()) {
          req.response.statusCode = HttpStatus.notFound;
          req.response.write('Файл недоступен');
          await req.response.close();
          return;
        }
        final len = await file.length();
        final encodedName = Uri.encodeComponent(item.name);
        final asciiName = _asciiFallbackName(item.name);
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = _contentTypeForFile(item.name);
        req.response.headers.contentLength = len;
        req.response.headers.set(
          'Content-Disposition',
          'attachment; filename="$asciiName"; filename*=UTF-8\'\'$encodedName',
        );
        _addLog('Передача на ПК: ${item.name}');
        await req.response.addStream(file.openRead());
        await req.response.close();
        return;
      }

      if (req.method == 'POST' && path == '/upload') {
        final rawName = req.uri.queryParameters['name'] ?? 'upload';
        final rawDir = req.uri.queryParameters['dir'] ?? 'Download';
        final rawMime = req.uri.queryParameters['mime'] ?? '';
        String safeName = _sanitizeUploadName(rawName);
        final target = _resolveTargetFolder(rawDir);

        final stagingDir = await _ensureStagingDir();
        _pendingSeq++;
        final id = 'u_${DateTime.now().millisecondsSinceEpoch}_$_pendingSeq';
        final stagedPath = '${stagingDir.path}/${id}_$safeName';
        final stagedFile = File(stagedPath);

        IOSink? sink;
        int written = 0;
        final headBuf = BytesBuilder(copy: false);
        try {
          sink = stagedFile.openWrite();
          await for (final chunk in req) {
            if (headBuf.length < 32) {
              final need = 32 - headBuf.length;
              headBuf.add(chunk.length <= need ? chunk : chunk.sublist(0, need));
            }
            sink.add(chunk);
            written += chunk.length;
          }
          await sink.flush();
          await sink.close();
          sink = null;
        } catch (e) {
          try {
            await sink?.close();
          } catch (_) {}
          try {
            if (await stagedFile.exists()) await stagedFile.delete();
          } catch (_) {}
          _addLog('Ошибка приёма $safeName: $e');
          req.response.statusCode = HttpStatus.internalServerError;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'ok': false,
            'error': 'Не удалось принять файл на телефон: $e',
          }));
          await req.response.close();
          return;
        }

        // Если браузер или сканер отправил файл без расширения (или .bin/.blob),
        // аккуратно восстанавливаем исходный формат по сигнатуре байтов, не меняя сами данные
        final dot = safeName.lastIndexOf('.');
        final curExt = dot > 0 ? safeName.substring(dot + 1).toLowerCase() : '';
        if (curExt.isEmpty || curExt == 'bin' || curExt == 'blob') {
          final detected = _detectExtFromBytesOrMime(headBuf.toBytes(), rawMime);
          if (detected.isNotEmpty) {
            final baseName = dot > 0 ? safeName.substring(0, dot) : safeName;
            safeName = '$baseName.$detected';
          }
        }

        if (!await stagedFile.exists()) {
          req.response.statusCode = HttpStatus.internalServerError;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'ok': false,
            'error': 'Временный файл не найден после загрузки',
          }));
          await req.response.close();
          return;
        }

        final now = DateTime.now();
        final timeStr =
            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

        _uploadStatuses[id] = {
          'status': 'pending',
          'savedName': safeName,
        };

        if (mounted) {
          setState(() {
            _pendingUploads.insert(
              0,
              _WifiPendingUpload(
                id: id,
                tempPath: stagedPath,
                originalName: safeName,
                targetDirPath: target.fullPath,
                targetRelPath: target.relPath,
                folderLabel: target.label,
                bytes: written,
                timeStr: timeStr,
              ),
            );
          });
        }
        _addLog('Ожидает подтверждения (${target.label}): $safeName (${formatBytes(written)})');

        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({
          'ok': true,
          'id': id,
          'status': 'pending',
          'name': safeName,
          'folder': target.label,
          'relPath': target.relPath,
          'bytes': written,
        }));
        await req.response.close();
        return;
      }

      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (e) {
      _addLog('Ошибка запроса: $e');
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'ok': false, 'error': e.toString()}));
        await req.response.close();
      } catch (_) {}
    }
  }

  String _sanitizeUploadName(String raw) {
    final leaf = raw.replaceAll('\\', '/').split('/').last.trim();
    final cleaned = leaf.replaceAll(RegExp(r'[\x00-\x1F<>:"|?*]'), '_');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return 'file_${DateTime.now().millisecondsSinceEpoch}.bin';
    }
    return cleaned;
  }

  String _uniquePath(String dir, String fileName) {
    var candidate = '$dir/$fileName';
    if (!File(candidate).existsSync()) return candidate;
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    int i = 1;
    while (File('$dir/$base ($i)$ext').existsSync()) {
      i++;
    }
    return '$dir/$base ($i)$ext';
  }

  String _categoryTagFor(FileCategory cat) {
    switch (cat) {
      case FileCategory.image:
        return 'Фото';
      case FileCategory.video:
        return 'Видео';
      case FileCategory.audio:
        return 'Аудио';
      case FileCategory.doc:
        return 'Документ';
      case FileCategory.archive:
        return 'Архив';
      case FileCategory.apk:
        return 'APK';
      case FileCategory.folder:
        return 'Папка';
      case FileCategory.junk:
        return 'Файл';
      case FileCategory.other:
        return 'Файл';
    }
  }

  String _buildWebPageHtml() {
    final filesJson = jsonEncode([
      for (int i = 0; i < _sharedFiles.length; i++)
        {
          'idx': i,
          'name': _sharedFiles[i].name,
          'size': formatBytes(_sharedFiles[i].sizeBytes),
          'bytes': _sharedFiles[i].sizeBytes,
          'cat': _categoryTagFor(_sharedFiles[i].category),
          'status': _sharedClientStatus[i] ?? 'pending',
        },
    ]);
    final foldersJson =
        jsonEncode(_collectTargetFolders().map((f) => f.toJson()).toList());
    final defaultTheme = _appIsDark ? 'dark' : 'light';

    const template = r'''<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Проводник • Wi-Fi Передатчик</title>
<style>
  :root {
    --bg: #0D111A;
    --surface: #161B26;
    --surface-2: #111622;
    --border: rgba(148, 163, 184, 0.14);
    --text: #F1F5F9;
    --muted: #94A3B8;
    --indigo: #6366F1;
    --indigo-2: #4F46E5;
    --violet: #8B5CF6;
    --blue: #3B82F6;
    --rose: #F43F5E;
    --emerald: #10B981;
    --amber: #F59E0B;
    --cyan: #0EA5E9;
    --shadow: 0 18px 40px rgba(2, 6, 23, 0.45);
  }
  body.light {
    --bg: #F4F6FB;
    --surface: #FFFFFF;
    --surface-2: #F8FAFC;
    --border: rgba(15, 23, 42, 0.08);
    --text: #0F172A;
    --muted: #64748B;
    --shadow: 0 14px 32px rgba(15, 23, 42, 0.07);
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Inter, Roboto, sans-serif;
    background: var(--bg);
    color: var(--text);
    min-height: 100vh;
    padding: 24px 16px 56px;
    transition: background .2s, color .2s;
  }
  .wrap { max-width: 840px; margin: 0 auto; }

  .hero {
    background: linear-gradient(135deg, #4F46E5 0%, #6366F1 52%, #7C3AED 100%);
    border-radius: 26px;
    padding: 22px 24px;
    margin-bottom: 20px;
    color: #fff;
    box-shadow: 0 18px 42px rgba(79, 70, 229, 0.28);
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
    flex-wrap: wrap;
  }
  .brand { display: flex; align-items: center; gap: 14px; }
  .logo {
    width: 50px; height: 50px; border-radius: 17px;
    background: rgba(255,255,255,0.18);
    border: 1px solid rgba(255,255,255,0.22);
    display: grid; place-items: center;
  }
  .hero h1 { margin: 0 0 4px; font-size: 21px; font-weight: 800; letter-spacing: -0.02em; }
  .hero p { margin: 0; opacity: .9; font-size: 13.5px; }
  .theme-btn {
    display: inline-flex; align-items: center; gap: 7px;
    border: 1px solid rgba(255,255,255,0.28);
    background: rgba(255,255,255,0.15);
    color: #fff;
    border-radius: 13px;
    padding: 8px 14px;
    font-size: 12.5px;
    font-weight: 700;
    cursor: pointer;
    transition: background .15s;
  }
  .theme-btn:hover { background: rgba(255,255,255,0.25); }

  .card {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 24px;
    padding: 20px 22px;
    margin-bottom: 18px;
    box-shadow: var(--shadow);
  }
  .card-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin-bottom: 14px;
    flex-wrap: wrap;
  }
  .card-title { display: flex; align-items: center; gap: 10px; }
  .card-ico {
    width: 34px; height: 34px; border-radius: 11px;
    display: grid; place-items: center;
    background: rgba(99, 102, 241, 0.16);
    color: #818CF8;
  }
  body.light .card-ico { color: #4F46E5; }
  .card-ico.emerald { background: rgba(16, 185, 129, 0.16); color: #34D399; }
  body.light .card-ico.emerald { color: #059669; }
  .card h2 { margin: 0; font-size: 17px; font-weight: 800; letter-spacing: -0.01em; }
  .pill {
    font-size: 12px; font-weight: 700;
    padding: 5px 11px; border-radius: 999px;
    background: rgba(99, 102, 241, 0.15);
    color: #818CF8;
  }
  body.light .pill { color: #4F46E5; }

  .section-label {
    font-size: 12.5px; font-weight: 700; color: var(--muted);
    margin-bottom: 10px;
  }
  .folder-grid {
    display: grid;
    grid-template-columns: repeat(5, minmax(0, 1fr));
    gap: 10px;
    margin-bottom: 16px;
  }
  @media (max-width: 640px) {
    .folder-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  }
  .f-card {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 8px;
    padding: 13px 8px;
    border-radius: 18px;
    border: 1.5px solid var(--border);
    background: var(--surface-2);
    color: var(--text);
    cursor: pointer;
    transition: all .16s ease;
    font-family: inherit;
  }
  .f-card:hover { transform: translateY(-1px); border-color: rgba(99, 102, 241, 0.45); }
  .f-card.active {
    border-color: var(--f-color, #6366F1);
    background: color-mix(in srgb, var(--f-color, #6366F1) 14%, var(--surface));
    box-shadow: 0 8px 20px color-mix(in srgb, var(--f-color, #6366F1) 24%, transparent);
  }
  .f-icon {
    width: 38px; height: 38px; border-radius: 12px;
    display: grid; place-items: center;
    background: color-mix(in srgb, var(--f-color, #6366F1) 18%, transparent);
    color: var(--f-color, #6366F1);
  }
  .f-card.active .f-icon {
    background: var(--f-color, #6366F1);
    color: #fff;
  }
  .f-name { font-size: 12.5px; font-weight: 800; text-align: center; }

  .pc-save-bar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    flex-wrap: wrap;
    padding: 13px 15px;
    border-radius: 17px;
    background: var(--surface-2);
    border: 1px solid var(--border);
    margin-bottom: 14px;
  }
  .pc-save-info { display: flex; align-items: center; gap: 11px; min-width: 0; flex: 1; }
  .pc-save-ico {
    width: 36px; height: 36px; border-radius: 11px; flex-shrink: 0;
    display: grid; place-items: center;
    background: rgba(16, 185, 129, 0.16); color: #10B981;
  }
  .pc-save-title { font-size: 12px; font-weight: 700; color: var(--muted); }
  .pc-save-path { font-size: 13.5px; font-weight: 800; margin-top: 2px; word-break: break-word; }
  .pc-save-actions { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }

  .pc-help {
    display: none;
    margin-bottom: 14px;
    padding: 14px 16px;
    border-radius: 16px;
    background: rgba(99, 102, 241, 0.09);
    border: 1px solid rgba(99, 102, 241, 0.28);
    font-size: 12.8px;
    line-height: 1.5;
  }
  .pc-help.open { display: block; }
  .pc-help-head { display: flex; justify-content: space-between; align-items: center; margin-bottom: 8px; font-weight: 800; font-size: 13.5px; }
  .pc-help-step { margin: 8px 0; }
  .code-row {
    display: flex; align-items: center; gap: 8px; flex-wrap: wrap;
    margin-top: 5px;
  }
  .code-pill {
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 11.8px;
    padding: 5px 9px;
    border-radius: 9px;
    background: var(--surface);
    border: 1px solid var(--border);
    color: var(--text);
    word-break: break-all;
  }

  .btn {
    display: inline-flex; align-items: center; gap: 7px;
    background: linear-gradient(135deg, #4F46E5, #6366F1);
    color: #fff; text-decoration: none; font-weight: 700; font-size: 13px;
    padding: 9px 15px; border-radius: 13px; border: 0; cursor: pointer;
    white-space: nowrap; transition: transform .1s, opacity .15s;
    font-family: inherit;
  }
  .btn:hover { opacity: .93; }
  .btn:active { transform: scale(0.98); }
  .btn:disabled { opacity: .55; cursor: default; }
  .btn-emerald { background: linear-gradient(135deg, #059669, #10B981); }
  .btn-ghost {
    display: inline-flex; align-items: center; gap: 6px;
    background: var(--surface); color: var(--text);
    border: 1px solid var(--border); padding: 8px 12px;
    border-radius: 12px; font-size: 12.5px; font-weight: 700; cursor: pointer;
    font-family: inherit;
    white-space: nowrap;
  }
  .btn-ghost:hover { border-color: rgba(99, 102, 241, 0.5); }
  .btn-danger-ghost {
    display: inline-flex; align-items: center; gap: 6px;
    background: rgba(244, 63, 94, 0.10); color: #FB7185;
    border: 1px solid rgba(244, 63, 94, 0.28); padding: 8px 12px;
    border-radius: 12px; font-size: 12.5px; font-weight: 700; cursor: pointer;
    font-family: inherit;
    white-space: nowrap;
  }
  body.light .btn-danger-ghost { color: #E11D48; }
  .btn-danger-ghost:hover { background: rgba(244, 63, 94, 0.18); }

  .drop {
    border: 2px dashed rgba(99, 102, 241, 0.45);
    border-radius: 20px;
    padding: 26px 18px;
    text-align: center;
    cursor: pointer;
    background: rgba(99, 102, 241, 0.06);
    transition: all .18s;
  }
  .drop:hover, .drop.over {
    background: rgba(99, 102, 241, 0.13);
    border-color: #6366F1;
  }
  .drop-title { font-size: 15.5px; font-weight: 800; margin-bottom: 5px; }
  .drop-sub { font-size: 12.5px; color: var(--muted); margin-bottom: 14px; }

  .queue { margin-top: 16px; display: flex; flex-direction: column; gap: 10px; }
  .q-card {
    background: var(--surface-2);
    border: 1px solid var(--border);
    border-radius: 16px;
    padding: 12px 14px;
  }
  .q-top { display: flex; justify-content: space-between; align-items: center; gap: 10px; margin-bottom: 6px; flex-wrap: wrap; }
  .q-name { font-weight: 700; font-size: 13.5px; word-break: break-word; }
  .q-state { font-size: 12px; font-weight: 800; white-space: nowrap; }
  .q-state.sending { color: #38BDF8; }
  .q-state.waiting { color: #F59E0B; }
  .q-state.done { color: var(--emerald); }
  .q-state.err { color: var(--rose); }
  .q-meta { font-size: 11.5px; color: var(--muted); margin-bottom: 8px; }

  .item {
    display: flex; flex-direction: column; gap: 8px;
    padding: 13px 15px;
    background: var(--surface-2);
    border: 1px solid var(--border);
    border-radius: 16px;
    margin-bottom: 10px;
    transition: opacity .18s, border-color .18s;
  }
  .item.accepted { border-color: rgba(16, 185, 129, 0.35); }
  .item.rejected { opacity: 0.62; border-color: rgba(244, 63, 94, 0.25); }
  .item-top { display: flex; align-items: center; justify-content: space-between; gap: 12px; flex-wrap: wrap; }
  .item-actions { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
  .meta { min-width: 180px; flex: 1; }
  .name { font-weight: 700; font-size: 14px; word-break: break-word; }
  .sub { font-size: 12px; color: var(--muted); margin-top: 4px; display: flex; gap: 8px; flex-wrap: wrap; align-items: center; }
  .cat-tag {
    padding: 2px 8px; border-radius: 7px; font-size: 11px; font-weight: 700;
    background: rgba(99, 102, 241, 0.16); color: #818CF8;
  }
  body.light .cat-tag { color: #4F46E5; }
  .st-tag {
    padding: 2px 8px; border-radius: 7px; font-size: 11px; font-weight: 800;
  }
  .st-tag.pending { background: rgba(245, 158, 11, 0.16); color: #F59E0B; }
  .st-tag.accepted { background: rgba(16, 185, 129, 0.16); color: #10B981; }
  .st-tag.rejected { background: rgba(244, 63, 94, 0.15); color: #F43F5E; }

  .bar-bg { height: 7px; background: rgba(148,163,184,0.18); border-radius: 99px; overflow: hidden; }
  .bar-fill {
    height: 100%; width: 0%;
    background: linear-gradient(90deg, #6366F1, #8B5CF6);
    border-radius: 99px;
    transition: width .12s linear;
  }
  .bar-fill.waiting { background: linear-gradient(90deg, #F59E0B, #FBBF24); }
  .bar-fill.done { background: linear-gradient(90deg, #10B981, #14B8A6); }
  .bar-fill.err { background: #F43F5E; }
  .empty { font-size: 13px; color: var(--muted); padding: 6px 0; }
</style>
</head>
<body>
<div class="wrap">
  <div class="hero">
    <div class="brand">
      <div class="logo">
        <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="white" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
          <path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>
        </svg>
      </div>
      <div>
        <h1>Проводник • Wi-Fi Передатчик</h1>
        <p>Прямой обмен файлами по локальной сети с подтверждением передачи на обеих сторонах</p>
      </div>
    </div>
    <button type="button" id="themeBtn" class="theme-btn">Светлая тема</button>
  </div>

  <div class="card">
    <div class="card-head">
      <div class="card-title">
        <div class="card-ico">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
            <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/>
            <polyline points="17 8 12 3 7 8"/>
            <line x1="12" y1="3" x2="12" y2="15"/>
          </svg>
        </div>
        <h2>Отправить файлы на телефон</h2>
      </div>
      <span id="uploadSummary" class="pill">Готов к отправке</span>
    </div>

    <div class="section-label">Куда сохранить на телефоне после подтверждения:</div>
    <div id="folderGrid" class="folder-grid"></div>

    <input id="picker" type="file" multiple style="display:none">
    <div id="drop" class="drop">
      <div class="drop-title">Перетащите файлы сюда или нажмите кнопку</div>
      <div id="dropHint" class="drop-sub">После отправки подтвердите приём в телефоне (папка «Загрузки»)</div>
      <button type="button" id="pickBtn" class="btn">Выбрать файлы с ПК</button>
    </div>

    <div id="queue" class="queue"></div>
  </div>

  <div class="card">
    <div class="card-head">
      <div class="card-title">
        <div class="card-ico emerald">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
            <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/>
            <polyline points="7 10 12 15 17 10"/>
            <line x1="12" y1="15" x2="12" y2="3"/>
          </svg>
        </div>
        <h2>Файлы с телефона</h2>
      </div>
      <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
        <span id="sharedCount" class="pill"></span>
        <button type="button" id="confirmAllBtn" class="btn btn-emerald" style="display:none;">Подтвердить все</button>
        <button type="button" id="rejectAllBtn" class="btn-danger-ghost" style="display:none;">Отклонить все</button>
      </div>
    </div>

    <div id="pcSaveBar" class="pc-save-bar" style="display:none;">
      <div class="pc-save-info">
        <div class="pc-save-ico">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
            <path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/>
          </svg>
        </div>
        <div>
          <div class="pc-save-title">Папка сохранения на ПК</div>
          <div id="pcFolderLabel" class="pc-save-path"></div>
        </div>
      </div>
      <div class="pc-save-actions">
        <button type="button" id="pickPcFolderBtn" class="btn-ghost">Выбрать папку</button>
        <button type="button" id="resetPcFolderBtn" class="btn-ghost" style="display:none;">Сбросить</button>
      </div>
    </div>

    <div id="files"></div>
  </div>
</div>

<script>
const shared = __FILES_JSON__;
const folders = __FOLDERS_JSON__;
const defaultTheme = '__DEFAULT_THEME__';
let selectedRelPath = folders.length ? folders[0].relPath : 'Download';
let totalAccepted = 0;
let uploadSeq = 0;
let pcDirHandle = null;

const themeBtn = document.getElementById('themeBtn');
function applyTheme(light) {
  document.body.classList.toggle('light', light);
  themeBtn.textContent = light ? 'Тёмная тема' : 'Светлая тема';
}
applyTheme(defaultTheme === 'light');
themeBtn.addEventListener('click', () => {
  applyTheme(!document.body.classList.contains('light'));
});

function fmtBytes(bytes) {
  if (!bytes || bytes < 1024) return (bytes || 0) + ' Б';
  const u = ['КБ', 'МБ', 'ГБ'];
  let v = bytes / 1024, i = 0;
  while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
  return (v >= 10 ? v.toFixed(1) : v.toFixed(2)) + ' ' + u[i];
}

const folderStyles = {
  Download:  { color: '#6366F1', svg: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>' },
  Documents: { color: '#3B82F6', svg: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/><line x1="16" y1="13" x2="8" y2="13"/><line x1="16" y1="17" x2="8" y2="17"/></svg>' },
  Pictures:  { color: '#F43F5E', svg: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="8.5" cy="8.5" r="1.5"/><polyline points="21 15 16 10 5 21"/></svg>' },
  Movies:    { color: '#8B5CF6', svg: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="4" width="20" height="16" rx="2"/><polygon points="10 9 15 12 10 15 10 9"/></svg>' },
  Music:     { color: '#10B981', svg: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>' }
};

const folderGrid = document.getElementById('folderGrid');
const dropHint = document.getElementById('dropHint');

function currentFolderLabel() {
  const found = folders.find(f => f.relPath === selectedRelPath);
  return found ? found.label : selectedRelPath;
}

function renderFolders() {
  folderGrid.innerHTML = '';
  folders.forEach(f => {
    const st = folderStyles[f.relPath] || folderStyles.Download;
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'f-card' + (f.relPath === selectedRelPath ? ' active' : '');
    btn.style.setProperty('--f-color', st.color);
    btn.innerHTML = '<div class="f-icon">' + st.svg + '</div><div class="f-name"></div>';
    btn.querySelector('.f-name').textContent = f.label;
    btn.addEventListener('click', () => {
      selectedRelPath = f.relPath;
      renderFolders();
    });
    folderGrid.appendChild(btn);
  });
  dropHint.textContent = 'После отправки подтвердите приём на телефоне (папка «' + currentFolderLabel() + '»)';
}
renderFolders();

const pcSaveBar = document.getElementById('pcSaveBar');
const pcFolderLabel = document.getElementById('pcFolderLabel');
const pickPcFolderBtn = document.getElementById('pickPcFolderBtn');
const resetPcFolderBtn = document.getElementById('resetPcFolderBtn');

// Показываем кнопку выбора папки на ПК только когда браузер поддерживает системный выбор папки напрямую
if (typeof window.showDirectoryPicker === 'function') {
  pcSaveBar.style.display = 'flex';
}

function updatePcFolderUi() {
  if (pcDirHandle) {
    pcFolderLabel.textContent = pcDirHandle.name;
    resetPcFolderBtn.style.display = 'inline-flex';
  } else {
    pcFolderLabel.textContent = '';
    resetPcFolderBtn.style.display = 'none';
  }
}

pickPcFolderBtn.addEventListener('click', async () => {
  if (typeof window.showDirectoryPicker !== 'function') return;
  try {
    const handle = await window.showDirectoryPicker({ mode: 'readwrite' });
    pcDirHandle = handle;
    updatePcFolderUi();
  } catch (err) {
    if (err && err.name === 'AbortError') return;
  }
});

resetPcFolderBtn.addEventListener('click', () => {
  pcDirHandle = null;
  updatePcFolderUi();
});

// Файлы с телефона — с подтверждением каждого файла и кнопкой «Подтвердить все»
const filesEl = document.getElementById('files');
const sharedCountEl = document.getElementById('sharedCount');
const confirmAllBtn = document.getElementById('confirmAllBtn');
const rejectAllBtn = document.getElementById('rejectAllBtn');
const sharedControls = [];

async function notifyPhoneConfirm(idx, action) {
  try {
    await fetch('/client-confirm?idx=' + encodeURIComponent(idx) + '&action=' + encodeURIComponent(action), {
      method: 'POST',
      cache: 'no-store'
    });
  } catch (_) {}
}

function updateSharedHeader() {
  if (!shared.length) {
    sharedCountEl.textContent = 'Нет выбранных';
    confirmAllBtn.style.display = 'none';
    rejectAllBtn.style.display = 'none';
    return;
  }
  const pendingCount = sharedControls.filter(c => c.status === 'pending').length;
  const acceptedCount = sharedControls.filter(c => c.status === 'accepted').length;
  if (pendingCount > 0) {
    sharedCountEl.textContent = shared.length + ' шт. • ждут: ' + pendingCount;
    confirmAllBtn.style.display = 'inline-flex';
    confirmAllBtn.disabled = false;
    confirmAllBtn.textContent = 'Подтвердить все (' + pendingCount + ')';
    rejectAllBtn.style.display = 'inline-flex';
    rejectAllBtn.disabled = false;
  } else {
    sharedCountEl.textContent = 'Подтверждено: ' + acceptedCount + ' из ' + shared.length;
    confirmAllBtn.style.display = 'none';
    rejectAllBtn.style.display = 'none';
  }
}

async function downloadFileItem(ctrl) {
  const { f, confirmBtn, rejectBtn, statusTag, row, dlBarWrap, dlBar } = ctrl;
  confirmBtn.disabled = true;
  rejectBtn.disabled = true;
  confirmBtn.textContent = 'Загрузка 0%';
  dlBarWrap.style.display = 'block';
  dlBar.className = 'bar-fill';
  dlBar.style.width = '4%';

  try {
    if (pcDirHandle) {
      const res = await fetch('/download/' + f.idx, { cache: 'no-store' });
      if (!res.ok) throw new Error('HTTP ' + res.status);
      const total = Number(res.headers.get('Content-Length') || f.bytes || 0);
      const fileHandle = await pcDirHandle.getFileHandle(f.name, { create: true });
      const writable = await fileHandle.createWritable();
      try {
        if (res.body && res.body.getReader) {
          const reader = res.body.getReader();
          let received = 0;
          while (true) {
            const { done, value } = await reader.read();
            if (done) break;
            await writable.write(value);
            received += value.length;
            if (total > 0) {
              const pct = Math.min(100, Math.round((received / total) * 100));
              dlBar.style.width = pct + '%';
              confirmBtn.textContent = 'Сохранение ' + pct + '%';
            }
          }
        } else {
          const blob = await res.blob();
          await writable.write(blob);
        }
        await writable.close();
      } catch (writeErr) {
        try { await writable.abort(); } catch (_) {}
        throw writeErr;
      }
    } else {
      // Прямое скачивание файла браузером без JS Blob-конвертации — 100% сохраняет исходное имя и формат
      const a = document.createElement('a');
      a.href = '/download/' + f.idx;
      a.download = f.name;
      document.body.appendChild(a);
      a.click();
      a.remove();
      dlBar.style.width = '100%';
    }

    await notifyPhoneConfirm(f.idx, 'accept');
    ctrl.status = 'accepted';
    row.className = 'item accepted';
    statusTag.className = 'st-tag accepted';
    statusTag.textContent = 'Подтверждено ✓';
    dlBar.style.width = '100%';
    dlBar.classList.add('done');
    confirmBtn.disabled = false;
    confirmBtn.className = 'btn-ghost';
    confirmBtn.textContent = 'Скачать снова';
    rejectBtn.style.display = 'none';
    updateSharedHeader();
    return true;
  } catch (err) {
    dlBar.classList.add('err');
    confirmBtn.disabled = false;
    rejectBtn.disabled = false;
    confirmBtn.textContent = 'Повторить';
    return false;
  }
}

async function rejectFileItem(ctrl) {
  ctrl.status = 'rejected';
  ctrl.row.className = 'item rejected';
  ctrl.statusTag.className = 'st-tag rejected';
  ctrl.statusTag.textContent = 'Отклонено';
  ctrl.rejectBtn.style.display = 'none';
  ctrl.confirmBtn.className = 'btn-ghost';
  ctrl.confirmBtn.textContent = 'Вернуть и скачать';
  ctrl.confirmBtn.disabled = false;
  await notifyPhoneConfirm(ctrl.f.idx, 'reject');
  updateSharedHeader();
}

if (!shared.length) {
  filesEl.innerHTML = '<div class="empty">Файлы с телефона не выбраны — используйте блок выше, чтобы отправить файлы с ПК на телефон.</div>';
  updateSharedHeader();
} else {
  shared.forEach(f => {
    const row = document.createElement('div');
    const initStatus = f.status || 'pending';
    row.className = 'item' + (initStatus === 'accepted' ? ' accepted' : (initStatus === 'rejected' ? ' rejected' : ''));

    const top = document.createElement('div');
    top.className = 'item-top';

    const meta = document.createElement('div');
    meta.className = 'meta';
    const n = document.createElement('div'); n.className = 'name'; n.textContent = f.name;
    const sub = document.createElement('div'); sub.className = 'sub';
    const tag = document.createElement('span'); tag.className = 'cat-tag'; tag.textContent = f.cat;
    const sz = document.createElement('span'); sz.textContent = f.size;
    const statusTag = document.createElement('span');
    statusTag.className = 'st-tag ' + initStatus;
    statusTag.textContent = initStatus === 'accepted'
      ? 'Подтверждено ✓'
      : (initStatus === 'rejected' ? 'Отклонено' : 'Ожидает подтверждения');
    sub.appendChild(tag);
    sub.appendChild(sz);
    sub.appendChild(statusTag);
    meta.appendChild(n);
    meta.appendChild(sub);

    const actions = document.createElement('div');
    actions.className = 'item-actions';

    const confirmBtn = document.createElement('button');
    confirmBtn.type = 'button';
    confirmBtn.className = initStatus === 'pending' ? 'btn btn-emerald' : 'btn-ghost';
    confirmBtn.textContent = initStatus === 'accepted'
      ? 'Скачать снова'
      : (initStatus === 'rejected' ? 'Вернуть и скачать' : 'Подтвердить');

    const rejectBtn = document.createElement('button');
    rejectBtn.type = 'button';
    rejectBtn.className = 'btn-danger-ghost';
    rejectBtn.textContent = 'Отклонить';
    if (initStatus !== 'pending') rejectBtn.style.display = 'none';

    const dlBarWrap = document.createElement('div');
    dlBarWrap.className = 'bar-bg';
    dlBarWrap.style.display = 'none';
    const dlBar = document.createElement('div');
    dlBar.className = 'bar-fill';
    dlBarWrap.appendChild(dlBar);

    const ctrl = { f, row, statusTag, confirmBtn, rejectBtn, dlBarWrap, dlBar, status: initStatus };
    confirmBtn.addEventListener('click', () => downloadFileItem(ctrl));
    rejectBtn.addEventListener('click', () => rejectFileItem(ctrl));
    sharedControls.push(ctrl);

    actions.appendChild(confirmBtn);
    actions.appendChild(rejectBtn);
    top.appendChild(meta);
    top.appendChild(actions);
    row.appendChild(top);
    row.appendChild(dlBarWrap);
    filesEl.appendChild(row);
  });

  updateSharedHeader();

  confirmAllBtn.addEventListener('click', async () => {
    const list = sharedControls.filter(c => c.status === 'pending');
    if (!list.length) return;
    confirmAllBtn.disabled = true;
    rejectAllBtn.disabled = true;
    for (let i = 0; i < list.length; i++) {
      confirmAllBtn.textContent = 'Подтверждение ' + (i + 1) + ' из ' + list.length;
      await downloadFileItem(list[i]);
    }
    updateSharedHeader();
  });

  rejectAllBtn.addEventListener('click', async () => {
    const list = sharedControls.filter(c => c.status === 'pending');
    if (!list.length) return;
    confirmAllBtn.disabled = true;
    rejectAllBtn.disabled = true;
    for (let i = 0; i < list.length; i++) {
      await rejectFileItem(list[i]);
    }
    updateSharedHeader();
  });
}

// Загрузка файлов ПК -> телефон (отправка -> ожидание подтверждения на телефоне)
const drop = document.getElementById('drop');
const picker = document.getElementById('picker');
const pickBtn = document.getElementById('pickBtn');
const queueEl = document.getElementById('queue');
const uploadSummary = document.getElementById('uploadSummary');

pickBtn.addEventListener('click', (e) => {
  e.stopPropagation();
  picker.click();
});
drop.addEventListener('click', () => picker.click());
drop.addEventListener('dragover', e => { e.preventDefault(); drop.classList.add('over'); });
drop.addEventListener('dragleave', () => drop.classList.remove('over'));
drop.addEventListener('drop', e => {
  e.preventDefault();
  drop.classList.remove('over');
  if (e.dataTransfer && e.dataTransfer.files && e.dataTransfer.files.length) {
    enqueueFiles(e.dataTransfer.files);
  }
});
picker.addEventListener('change', () => {
  if (picker.files && picker.files.length) {
    enqueueFiles(picker.files);
    picker.value = '';
  }
});

const pendingJobs = [];
const awaitingConfirm = new Map();
let uploadingNow = false;
let statusPollTimer = null;

function updateUploadSummary() {
  if (uploadingNow) return;
  const waiting = awaitingConfirm.size;
  if (waiting > 0) {
    uploadSummary.textContent = 'Ждут подтверждения на телефоне: ' + waiting;
  } else if (totalAccepted > 0) {
    uploadSummary.textContent = 'Принято на телефоне: ' + totalAccepted;
  } else {
    uploadSummary.textContent = 'Готов к отправке';
  }
}

function ensureStatusPolling() {
  if (statusPollTimer || awaitingConfirm.size === 0) return;
  statusPollTimer = setInterval(async () => {
    if (awaitingConfirm.size === 0) {
      clearInterval(statusPollTimer);
      statusPollTimer = null;
      updateUploadSummary();
      return;
    }
    try {
      const res = await fetch('/upload-status', { cache: 'no-store' });
      if (!res.ok) return;
      const data = await res.json();
      const map = (data && data.statuses) ? data.statuses : {};
      for (const [id, entry] of Array.from(awaitingConfirm.entries())) {
        const info = map[id];
        if (!info || info.status === 'pending') continue;
        awaitingConfirm.delete(id);
        entry.barFill.classList.remove('waiting');
        if (info.status === 'accepted') {
          totalAccepted++;
          entry.barFill.classList.add('done');
          entry.stateEl.className = 'q-state done';
          entry.stateEl.textContent = 'Принято на телефоне ✓';
          if (info.savedName && info.savedName !== entry.origName) {
            entry.nameEl.textContent += ' → ' + info.savedName;
          }
        } else {
          entry.barFill.classList.add('err');
          entry.stateEl.className = 'q-state err';
          entry.stateEl.textContent = 'Отклонено на телефоне ✕';
        }
      }
      if (awaitingConfirm.size === 0 && statusPollTimer) {
        clearInterval(statusPollTimer);
        statusPollTimer = null;
      }
      updateUploadSummary();
    } catch (_) {}
  }, 1200);
}

function enqueueFiles(fileList) {
  const targetDir = selectedRelPath;
  const targetLabel = currentFolderLabel();
  Array.from(fileList).forEach(file => {
    uploadSeq++;
    const card = document.createElement('div');
    card.className = 'q-card';

    const top = document.createElement('div');
    top.className = 'q-top';
    const nameEl = document.createElement('div');
    nameEl.className = 'q-name';
    nameEl.textContent = '#' + uploadSeq + ' • ' + file.name;
    const stateEl = document.createElement('div');
    stateEl.className = 'q-state sending';
    stateEl.textContent = 'В очереди...';
    top.appendChild(nameEl);
    top.appendChild(stateEl);

    const metaEl = document.createElement('div');
    metaEl.className = 'q-meta';
    metaEl.textContent = fmtBytes(file.size) + ' • → ' + targetLabel;

    const barBg = document.createElement('div');
    barBg.className = 'bar-bg';
    const barFill = document.createElement('div');
    barFill.className = 'bar-fill';
    barBg.appendChild(barFill);

    card.appendChild(top);
    card.appendChild(metaEl);
    card.appendChild(barBg);

    queueEl.prepend(card);
    pendingJobs.push({ file, targetDir, targetLabel, stateEl, barFill, nameEl });
  });
  processQueue();
}

async function processQueue() {
  if (uploadingNow) return;
  uploadingNow = true;
  while (pendingJobs.length > 0) {
    const job = pendingJobs.shift();
    uploadSummary.textContent = 'Отправка: ' + job.file.name;
    job.stateEl.textContent = 'Отправка 0%';
    job.stateEl.className = 'q-state sending';

    try {
      const result = await uploadSingleFile(job.file, job.targetDir, (pct) => {
        job.barFill.style.width = pct + '%';
        job.stateEl.textContent = pct >= 100 ? 'Передано на телефон...' : ('Отправка ' + pct + '%');
      });
      job.barFill.style.width = '100%';
      if (result && result.status === 'pending' && result.id) {
        job.barFill.classList.add('waiting');
        job.stateEl.className = 'q-state waiting';
        job.stateEl.textContent = 'Ожидает подтверждения на телефоне...';
        awaitingConfirm.set(result.id, {
          stateEl: job.stateEl,
          barFill: job.barFill,
          nameEl: job.nameEl,
          origName: job.file.name
        });
        ensureStatusPolling();
      } else {
        totalAccepted++;
        job.barFill.classList.add('done');
        job.stateEl.className = 'q-state done';
        job.stateEl.textContent = 'Принято на телефоне ✓';
      }
    } catch (err) {
      job.barFill.style.width = '100%';
      job.barFill.classList.add('err');
      job.stateEl.className = 'q-state err';
      job.stateEl.textContent = 'Ошибка: ' + (err && err.message ? err.message : 'Сбой сети');
    }
  }
  uploadingNow = false;
  updateUploadSummary();
}

function uploadSingleFile(file, targetDir, onProgress) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    const url = '/upload?name=' + encodeURIComponent(file.name) +
      '&dir=' + encodeURIComponent(targetDir) +
      '&mime=' + encodeURIComponent(file.type || '');
    xhr.open('POST', url, true);
    xhr.setRequestHeader('Content-Type', 'application/octet-stream');
    xhr.upload.onprogress = (e) => {
      if (e.lengthComputable && e.total > 0) {
        onProgress(Math.min(100, Math.round((e.loaded / e.total) * 100)));
      }
    };
    xhr.onload = () => {
      let data = null;
      try { data = JSON.parse(xhr.responseText || '{}'); } catch (_) {}
      if (xhr.status === 200 && data && data.ok === true) {
        resolve(data);
      } else {
        reject(new Error((data && data.error) ? data.error : ('HTTP ' + xhr.status)));
      }
    };
    xhr.onerror = () => reject(new Error('Нет связи с телефоном'));
    xhr.onabort = () => reject(new Error('Отменено'));
    xhr.send(file);
  });
}
</script>
</body>
</html>''';
    return template
        .replaceFirst('__FILES_JSON__', filesJson)
        .replaceFirst('__FOLDERS_JSON__', foldersJson)
        .replaceFirst('__DEFAULT_THEME__', defaultTheme);
  }

  Widget _buildSharedClientBadge(int idx) {
    final st = _sharedClientStatus[idx] ?? 'pending';
    if (st == 'accepted') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withAlpha(32),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Text(
          'Принят на ПК ✓',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Color(0xFF10B981),
          ),
        ),
      );
    }
    if (st == 'rejected') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF43F5E).withAlpha(28),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Text(
          'Отклонён ПК',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Color(0xFFF43F5E),
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withAlpha(32),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Text(
        'Ждёт ПК',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: Color(0xFFF59E0B),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    _appIsDark = isDark;
    final cardColor = isDark ? const Color(0xFF161B26) : Colors.white;
    final barBg = isDark ? const Color(0xFF111622) : const Color(0xFFFFFFFF);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_uploadedAny);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'Wi-Fi Передатчик',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(_uploadedAny),
          ),
          actions: [
            IconButton(
              onPressed: () {
                if (_hotspotMode && !_hotspotActive) {
                  _detectManualHotspotAndStart(showNotFoundError: true);
                } else {
                  _startServer();
                }
              },
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Обновить адрес',
            ),
          ],
        ),
        body: Scrollbar(
          child: ListView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            children: [
              // Переключатель режима: «Одна сеть Wi-Fi» vs «Точка доступа (офлайн без интернета)»
              Container(
                padding: const EdgeInsets.all(4),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF161B26) : const Color(0xFFEFF3F9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.grey.withAlpha(isDark ? 36 : 45),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _switchTransferMode(false),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: !_hotspotMode
                                ? const Color(0xFF4F46E5)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.wifi_rounded,
                                size: 17,
                                color: !_hotspotMode
                                    ? Colors.white
                                    : (isDark ? Colors.grey.shade400 : Colors.grey.shade700),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Одна сеть Wi-Fi',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.8,
                                    fontWeight: FontWeight.w800,
                                    color: !_hotspotMode
                                        ? Colors.white
                                        : (isDark ? Colors.grey.shade300 : Colors.grey.shade800),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _switchTransferMode(true),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                          decoration: BoxDecoration(
                            color: _hotspotMode
                                ? const Color(0xFF0D9488)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.wifi_tethering_rounded,
                                size: 17,
                                color: _hotspotMode
                                    ? Colors.white
                                    : (isDark ? Colors.grey.shade400 : Colors.grey.shade700),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Точка доступа',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.8,
                                    fontWeight: FontWeight.w800,
                                    color: _hotspotMode
                                        ? Colors.white
                                        : (isDark ? Colors.grey.shade300 : Colors.grey.shade800),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_pendingUploads.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withAlpha(170),
                      width: 1.4,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withAlpha(35),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.mark_email_unread_rounded,
                              color: Color(0xFFF59E0B),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Ожидают подтверждения (${_pendingUploads.length})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                  ),
                                ),
                                Text(
                                  'Файлы не сохранятся, пока вы их не подтвердите',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _processingPending ? null : _acceptAllPendingUploads,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                              icon: const Icon(Icons.done_all_rounded, size: 18),
                              label: Text(
                                'Подтвердить все (${_pendingUploads.length})',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: _processingPending ? null : _rejectAllPendingUploads,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFF43F5E),
                              side: BorderSide(
                                color: const Color(0xFFF43F5E).withAlpha(110),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 11,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                            child: const Text(
                              'Отклонить все',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ..._pendingUploads.map(
                        (item) => Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF111622)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.grey.withAlpha(isDark ? 36 : 45),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.originalName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '→ ${item.folderLabel} • ${formatBytes(item.bytes)} • ${item.timeStr}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.grey.shade500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton.filled(
                                onPressed: _processingPending
                                    ? null
                                    : () => _acceptPendingUpload(item),
                                style: IconButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.check_rounded, size: 19),
                                tooltip: 'Принять файл',
                              ),
                              const SizedBox(width: 4),
                              IconButton.outlined(
                                onPressed: _processingPending
                                    ? null
                                    : () => _rejectPendingUpload(item),
                                style: IconButton.styleFrom(
                                  foregroundColor: const Color(0xFFF43F5E),
                                  side: BorderSide(
                                    color: const Color(0xFFF43F5E).withAlpha(110),
                                  ),
                                ),
                                icon: const Icon(Icons.close_rounded, size: 19),
                                tooltip: 'Отклонить файл',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (_hotspotMode) ...[
                if (!_hotspotActive && !_manualHotspotDetected) ...[
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: const Color(0xFF0D9488).withAlpha(110),
                        width: 1.2,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0D9488).withAlpha(32),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: const Icon(
                                Icons.wifi_tethering_rounded,
                                color: Color(0xFF0D9488),
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Офлайн-точка доступа',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 16,
                                    ),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Без роутера, интернета и серверов',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF0D9488),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Телефон создаст прямую Wi-Fi сеть. Подключите к ней компьютер (Windows / Mac / Linux) или другой смартфон и откройте адрес обмена в браузере — файлы пойдут напрямую на максимальной скорости.',
                          style: TextStyle(
                            fontSize: 12.8,
                            height: 1.4,
                            color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _hotspotStarting ? null : _startLocalHotspotFlow,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0D9488),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: _hotspotStarting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.bolt_rounded, size: 20),
                            label: Text(
                              _hotspotStarting
                                  ? 'Запуск точки доступа...'
                                  : 'Запустить точку доступа',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => NativeBridge.openHotspotSettings(),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(Icons.settings_rounded, size: 17),
                                label: const Text(
                                  'Настройки',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    _detectManualHotspotAndStart(showNotFoundError: true),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(Icons.radar_rounded, size: 17),
                                label: const Text(
                                  'Я уже включил',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_hotspotError != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withAlpha(isDark ? 32 : 24),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFF59E0B).withAlpha(110),
                              ),
                            ),
                            child: Text(
                              _hotspotError!,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: isDark
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ] else if (_hotspotActive) ...[
                  // Шаг 1: Имя сети и пароль созданной точки доступа (для ПК и второго телефона)
                  Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: const Color(0xFF0D9488).withAlpha(150),
                        width: 1.3,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0D9488).withAlpha(34),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.wifi_tethering_rounded,
                                color: Color(0xFF0D9488),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Шаг 1 · Подключите ПК или телефон к Wi-Fi',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    'Точка доступа активна (интернет не требуется)',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF0D9488),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF111622)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.grey.withAlpha(isDark ? 36 : 45),
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'Сеть (Wi-Fi): ',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: Colors.grey.shade500,
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      _hotspotSsid ?? '—',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      if ((_hotspotSsid ?? '').isEmpty) return;
                                      Clipboard.setData(
                                        ClipboardData(text: _hotspotSsid!),
                                      );
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Имя Wi-Fi сети скопировано'),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.copy_rounded, size: 17),
                                    tooltip: 'Скопировать имя сети',
                                  ),
                                ],
                              ),
                              Divider(
                                height: 10,
                                color: Colors.grey.withAlpha(isDark ? 30 : 40),
                              ),
                              Row(
                                children: [
                                  Text(
                                    'Пароль: ',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: Colors.grey.shade500,
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      (_hotspotPassword ?? '').isEmpty
                                          ? 'Без пароля'
                                          : _hotspotPassword!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w900,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ),
                                  if ((_hotspotPassword ?? '').isNotEmpty)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        Clipboard.setData(
                                          ClipboardData(text: _hotspotPassword!),
                                        );
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text('Пароль Wi-Fi скопирован'),
                                          ),
                                        );
                                      },
                                      icon: const Icon(Icons.copy_rounded, size: 17),
                                      tooltip: 'Скопировать пароль',
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (_showWifiJoinQr && (_hotspotSsid ?? '').isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Center(
                            child: Column(
                              children: [
                                QrCodeWidget(
                                  data: _buildWifiJoinQrPayload(
                                    _hotspotSsid!,
                                    _hotspotPassword ?? '',
                                  ),
                                  size: 168,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Отсканируйте камерой второго телефона для автоподключения к Wi-Fi',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    setState(() => _showWifiJoinQr = !_showWifiJoinQr),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                    horizontal: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                                label: Text(
                                  _showWifiJoinQr ? 'Скрыть QR Wi-Fi' : 'QR входа в Wi-Fi',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _stopLocalHotspotFlow,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFF43F5E),
                                side: BorderSide(
                                  color: const Color(0xFFF43F5E).withAlpha(110),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                  horizontal: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.stop_circle_outlined, size: 17),
                              label: const Text(
                                'Остановить',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ] else if (_manualHotspotDetected) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xFF10B981).withAlpha(130),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.wifi_tethering_rounded,
                          color: Color(0xFF10B981),
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Системная точка доступа активна',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                'Подключите ПК или другой телефон к вашей точке доступа и откройте ссылку ниже',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => NativeBridge.openHotspotSettings(),
                          icon: const Icon(Icons.settings_rounded, size: 19),
                          tooltip: 'Настройки точки доступа',
                        ),
                      ],
                    ),
                  ),
                ],
              ],
              if (!_hotspotMode || _hotspotActive || _manualHotspotDetected)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: _hotspotMode
                          ? const [Color(0xFF0D9488), Color(0xFF0284C7)]
                          : const [Color(0xFF4F46E5), Color(0xFF0EA5E9)],
                    ),
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Column(
                    children: [
                      if (_starting)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 44),
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      else if (_error != null) ...[
                        const Icon(
                          Icons.wifi_off_rounded,
                          color: Colors.white,
                          size: 48,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.tonalIcon(
                          onPressed: () => _startServer(),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Повторить'),
                        ),
                      ] else if (_serverUrl != null) ...[
                        if (_hotspotMode) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: Colors.white.withAlpha(36),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              'Шаг 2 · Откройте на ПК или телефоне',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                        QrCodeWidget(data: _serverUrl!, size: 196),
                        const SizedBox(height: 14),
                        Text(
                          _hotspotMode
                              ? 'Введите этот адрес в браузере ПК (или отсканируйте QR):'
                              : 'Отсканируйте QR или откройте в браузере ПК:',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: _serverUrl!));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Ссылка скопирована в буфер обмена'),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withAlpha(35),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.white.withAlpha(80)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _serverUrl!,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w900,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.copy_rounded,
                                  color: Colors.white,
                                  size: 17,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _hotspotMode
                              ? 'Работает без интернета, роутера и серверов — подходит для ПК, ноутбука и второго телефона.\nВсе входящие и исходящие файлы подтверждаются получателем.'
                              : 'Оба устройства должны быть в одной сети Wi-Fi.\nВсе входящие и исходящие файлы подтверждаются получателем.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withAlpha(220),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (_receivedFiles.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFF10B981).withAlpha(90),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF10B981),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Подтверждено и сохранено (${_receivedFiles.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ..._receivedFiles.map(
                        (r) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          leading: const Icon(
                            Icons.file_download_done_rounded,
                            color: Color(0xFF10B981),
                          ),
                          title: Text(
                            r.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${r.folderLabel} • ${formatBytes(r.bytes)} • ${r.timeStr}',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _sharedFiles.isEmpty
                          ? 'Режим приёма файлов с ПК'
                          : 'Раздаётся ${pluralize(_sharedFiles.length, 'файл', 'файла', 'файлов')}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_sharedFiles.isEmpty)
                      Text(
                        'Откройте ссылку выше в браузере на ПК, выберите папку назначения и перетащите нужные файлы. Они появятся здесь для подтверждения.',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                      )
                    else
                      ...List.generate(_sharedFiles.length, (idx) {
                        final f = _sharedFiles[idx];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          leading: Icon(
                            iconForCategory(f.category),
                            color: const Color(0xFF0EA5E9),
                          ),
                          title: Text(
                            f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(formatBytes(f.sizeBytes)),
                          trailing: _buildSharedClientBadge(idx),
                        );
                      }),
                  ],
                ),
              ),
              if (_logs.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Журнал передачи',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      ..._logs.map(
                        (line) => Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text(
                            line,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: barBg,
            border: Border(
              top: BorderSide(
                color: isDark
                    ? Colors.white.withAlpha(22)
                    : Colors.black.withAlpha(18),
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(isDark ? 90 : 18),
                blurRadius: 16,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_pendingUploads.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Неподтверждённых файлов: ${_pendingUploads.length} (при выходе они будут отменены)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF59E0B),
                        ),
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).pop(_uploadedAny),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text(
                        'Остановить передачу и выйти',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* =========================================================================
   14. «ВРЕМЕННАЯ ШКАЛА» (ДИЗАЙНЕРСКИЙ КАЛЕНДАРЬ + МУЛЬТИВЫБОР И WI-FI)
   ========================================================================= */

class _SmoothCalendarScrollPhysics extends PageScrollPhysics {
  const _SmoothCalendarScrollPhysics({super.parent});

  @override
  _SmoothCalendarScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _SmoothCalendarScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  SpringDescription get spring => const SpringDescription(
        mass: 1.0,
        stiffness: 145.0,
        damping: 24.0,
      );
}

class TimelineScreen extends StatefulWidget {
  final List<ExplorerItem> files;
  final FolderColorPalette Function(ExplorerItem item) colorForItem;
  final String Function(String path) formatReadablePath;
  final Future<void> Function(ExplorerItem item, List<ExplorerItem> contextItems)
      onTapItem;
  final Future<void> Function(ExplorerItem item) onMenuItem;
  final Future<void> Function(List<ExplorerItem> items)? onSendWifi;
  final Future<void> Function(List<ExplorerItem> items)? onShareMultiple;
  final Future<bool> Function(List<ExplorerItem> items)? onDeleteMultiple;

  const TimelineScreen({
    super.key,
    required this.files,
    required this.colorForItem,
    required this.formatReadablePath,
    required this.onTapItem,
    required this.onMenuItem,
    this.onSendWifi,
    this.onShareMultiple,
    this.onDeleteMultiple,
  });

  @override
  State<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends State<TimelineScreen> {
  String _filter = 'all';
  DateTime? _pickedStartDay;
  DateTime? _pickedEndDay;
  late List<ExplorerItem> _allFiles;
  final Set<String> _selectedPaths = {};

  bool get _isSelecting => _selectedPaths.isNotEmpty;
  bool get _hasDateFilter => _pickedStartDay != null;
  bool get _isDateRange =>
      _pickedStartDay != null &&
      _pickedEndDay != null &&
      _pickedStartDay != _pickedEndDay;

  static const int _calendarStartYear = 2012;
  static const int _calendarEndYear = 2035;

  static const _monthsGenitiveRu = [
    'января',
    'февраля',
    'марта',
    'апреля',
    'мая',
    'июня',
    'июля',
    'августа',
    'сентября',
    'октября',
    'ноября',
    'декабря',
  ];

  static const _monthsShortRu = [
    'янв',
    'фев',
    'мар',
    'апр',
    'мая',
    'июн',
    'июл',
    'авг',
    'сен',
    'окт',
    'ноя',
    'дек',
  ];

  static const _monthsNominativeRu = [
    'Январь',
    'Февраль',
    'Март',
    'Апрель',
    'Май',
    'Июнь',
    'Июль',
    'Август',
    'Сентябрь',
    'Октябрь',
    'Ноябрь',
    'Декабрь',
  ];

  static const _weekdaysRu = [
    'Пн',
    'Вт',
    'Ср',
    'Чт',
    'Пт',
    'Сб',
    'Вс',
  ];

  @override
  void initState() {
    super.initState();
    _allFiles = List<ExplorerItem>.from(widget.files);
  }

  DateTime _dayOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  int _monthToPageIndex(int year, int month) {
    final totalMonths = (_calendarEndYear - _calendarStartYear + 1) * 12;
    final idx = (year - _calendarStartYear) * 12 + (month - 1);
    return idx.clamp(0, totalMonths - 1);
  }

  DateTime _pageIndexToMonth(int index) {
    final year = _calendarStartYear + (index ~/ 12);
    final month = (index % 12) + 1;
    return DateTime(year, month, 1);
  }

  String _formatShortDay(DateTime day) {
    return '${day.day} ${_monthsShortRu[day.month - 1]} ${day.year}';
  }

  String _formatActiveDateLabel() {
    final s = _pickedStartDay;
    if (s == null) return '';
    final e = _pickedEndDay;
    if (e == null || e == s) {
      return _formatDayHeading(s);
    }
    final daysCount = e.difference(s).inDays + 1;
    return '${_formatShortDay(s)} — ${_formatShortDay(e)} • ${pluralize(daysCount, 'день', 'дня', 'дней')}';
  }

  String _formatDayHeading(DateTime day) {
    final now = _dayOnly(DateTime.now());
    final diff = now.difference(day).inDays;
    final wd = _weekdaysRu[(day.weekday - 1).clamp(0, 6)];
    final base = '${day.day} ${_monthsGenitiveRu[day.month - 1]} ${day.year} • $wd';
    if (diff == 0) return 'Сегодня • $base';
    if (diff == 1) return 'Вчера • $base';
    return base;
  }

  bool _matchesCategoryFilter(ExplorerItem f) {
    switch (_filter) {
      case 'image':
        return f.category == FileCategory.image;
      case 'video':
        return f.category == FileCategory.video;
      case 'doc':
        return f.category == FileCategory.doc;
      case 'audio':
        return f.category == FileCategory.audio;
      case 'downloads':
        return f.path.toLowerCase().contains('/download/');
      default:
        return true;
    }
  }

  List<ExplorerItem> get _filteredFiles {
    final start = _pickedStartDay;
    final end = _pickedEndDay ?? _pickedStartDay;
    final list = _allFiles.where((f) {
      if (start != null && end != null) {
        final d = _dayOnly(f.modified);
        if (d.isBefore(start) || d.isAfter(end)) {
          return false;
        }
      }
      return _matchesCategoryFilter(f);
    }).toList();
    list.sort((a, b) => b.modified.compareTo(a.modified));
    return list;
  }

  List<ExplorerItem> _selectedItems() {
    return _allFiles.where((f) => _selectedPaths.contains(f.path)).toList();
  }

  void _toggleSelect(ExplorerItem item) {
    setState(() {
      if (_selectedPaths.contains(item.path)) {
        _selectedPaths.remove(item.path);
      } else {
        _selectedPaths.add(item.path);
      }
    });
  }

  void _clearSelection() {
    setState(() => _selectedPaths.clear());
  }

  void _clearDateFilter() {
    setState(() {
      _pickedStartDay = null;
      _pickedEndDay = null;
    });
  }

  Color _dotColorForCategory(FileCategory cat) {
    switch (cat) {
      case FileCategory.image:
        return const Color(0xFFF43F5E);
      case FileCategory.video:
        return const Color(0xFF8B5CF6);
      case FileCategory.doc:
        return const Color(0xFF3B82F6);
      case FileCategory.audio:
        return const Color(0xFF10B981);
      case FileCategory.archive:
      case FileCategory.apk:
      case FileCategory.folder:
      case FileCategory.junk:
      case FileCategory.other:
        return const Color(0xFFF59E0B);
    }
  }

  Future<void> _showDesignerCalendar() async {
    final now = _dayOnly(DateTime.now());
    final totalMonths = (_calendarEndYear - _calendarStartYear + 1) * 12;
    final initialAnchor = _pickedStartDay ?? now;
    int currentPageIndex =
        _monthToPageIndex(initialAnchor.year, initialAnchor.month);
    DateTime displayedMonth = _pageIndexToMonth(currentPageIndex);

    DateTime? draftStart = _pickedStartDay;
    DateTime? draftEnd = _pickedEndDay;
    bool showMonthYearPicker = false;
    int pickerYear = displayedMonth.year;

    final pageCtrl = PageController(initialPage: currentPageIndex);

    // Карта цветов категорий файлов по дням и месяцам (с учётом активного фильтра)
    final dotsByDay = <DateTime, List<Color>>{};
    final countByDay = <DateTime, int>{};
    final monthsWithFiles = <int>{};
    for (final f in _allFiles) {
      if (!_matchesCategoryFilter(f)) continue;
      final d = _dayOnly(f.modified);
      countByDay[d] = (countByDay[d] ?? 0) + 1;
      monthsWithFiles.add(d.year * 100 + d.month);
      final list = dotsByDay.putIfAbsent(d, () => <Color>[]);
      final c = _dotColorForCategory(f.category);
      if (!list.contains(c) && list.length < 4) {
        list.add(c);
      }
    }

    final yearsList = List<int>.generate(
      _calendarEndYear - _calendarStartYear + 1,
      (i) => _calendarStartYear + i,
    );

    try {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              void animateToMonthIndex(int targetIndex) {
                final clamped = targetIndex.clamp(0, totalMonths - 1);
                if (!pageCtrl.hasClients) {
                  setSheetState(() {
                    currentPageIndex = clamped;
                    displayedMonth = _pageIndexToMonth(clamped);
                    pickerYear = displayedMonth.year;
                  });
                  return;
                }
                final delta = (clamped - currentPageIndex).abs();
                if (delta > 6) {
                  final pre = clamped > currentPageIndex
                      ? (clamped - 1).clamp(0, totalMonths - 1)
                      : (clamped + 1).clamp(0, totalMonths - 1);
                  pageCtrl.jumpToPage(pre);
                }
                pageCtrl.animateToPage(
                  clamped,
                  duration: const Duration(milliseconds: 360),
                  curve: Curves.easeOutCubic,
                );
              }

              void shiftMonth(int delta) {
                if (showMonthYearPicker) {
                  setSheetState(() {
                    pickerYear = (pickerYear + delta).clamp(
                      _calendarStartYear,
                      _calendarEndYear,
                    );
                  });
                  return;
                }
                animateToMonthIndex(currentPageIndex + delta);
              }

              void onDayTapped(DateTime cellDate) {
                setSheetState(() {
                  if (draftStart == null || draftEnd != null) {
                    draftStart = cellDate;
                    draftEnd = null;
                  } else if (cellDate == draftStart) {
                    draftEnd = null;
                  } else if (cellDate.isBefore(draftStart!)) {
                    draftEnd = draftStart;
                    draftStart = cellDate;
                  } else {
                    draftEnd = cellDate;
                  }
                });
              }

              String headerSubtitle() {
                if (draftStart == null) {
                  return 'Листайте влево/вправо • 1 или 2 даты для диапазона';
                }
                if (draftEnd == null || draftEnd == draftStart) {
                  return '${_formatShortDay(draftStart!)} — нажмите 2-ю дату для диапазона';
                }
                final span = draftEnd!.difference(draftStart!).inDays + 1;
                return '${_formatShortDay(draftStart!)} — ${_formatShortDay(draftEnd!)} (${pluralize(span, 'день', 'дня', 'дней')})';
              }

              String applyButtonLabel() {
                if (draftStart == null) return 'Все дни';
                if (draftEnd == null || draftEnd == draftStart) {
                  return 'Показать ${_formatShortDay(draftStart!)}';
                }
                final span = draftEnd!.difference(draftStart!).inDays + 1;
                return 'Показать ${pluralize(span, 'день', 'дня', 'дней')}';
              }

              Widget buildMonthGrid(DateTime month) {
                final daysInMonth =
                    DateTime(month.year, month.month + 1, 0).day;
                final leadingBlanks = month.weekday - 1;
                const totalCells = 42; // 6 фиксированных строк — без скачков высоты

                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: totalCells,
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisSpacing: 5,
                    crossAxisSpacing: 0,
                    childAspectRatio: 1.02,
                  ),
                  itemBuilder: (_, cellIndex) {
                    final dayNum = cellIndex - leadingBlanks + 1;
                    if (dayNum < 1 || dayNum > daysInMonth) {
                      return const SizedBox.shrink();
                    }
                    final cellDate = DateTime(month.year, month.month, dayNum);
                    final isStart = draftStart != null && cellDate == draftStart;
                    final isEnd = draftEnd != null && cellDate == draftEnd;
                    final isRangeEdge = isStart || isEnd;
                    final hasRange = draftStart != null &&
                        draftEnd != null &&
                        draftStart != draftEnd;
                    final isInRange = hasRange &&
                        cellDate.isAfter(draftStart!) &&
                        cellDate.isBefore(draftEnd!);
                    final isToday = cellDate == now;
                    final dots = dotsByDay[cellDate] ?? const <Color>[];
                    final hasFiles = (countByDay[cellDate] ?? 0) > 0;
                    final isWeekend = cellDate.weekday >= 6;
                    final col = cellIndex % 7;

                    final bandColor = const Color(0xFF6366F1)
                        .withAlpha(isDark ? 68 : 34);

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onDayTapped(cellDate),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (hasRange && (isInRange || isStart || isEnd))
                            Positioned.fill(
                              top: 2,
                              bottom: 2,
                              left: isStart ? 10 : 0,
                              right: isEnd ? 10 : 0,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: bandColor,
                                  borderRadius: BorderRadius.horizontal(
                                    left: (isStart || col == 0 || dayNum == 1)
                                        ? const Radius.circular(14)
                                        : Radius.zero,
                                    right: (isEnd ||
                                            col == 6 ||
                                            dayNum == daysInMonth)
                                        ? const Radius.circular(14)
                                        : Radius.zero,
                                  ),
                                ),
                              ),
                            ),
                          Container(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 2.5,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              gradient: isRangeEdge
                                  ? const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Color(0xFF4F46E5),
                                        Color(0xFF0EA5E9),
                                      ],
                                    )
                                  : null,
                              color: isRangeEdge || isInRange
                                  ? null
                                  : hasFiles
                                      ? const Color(0xFF6366F1)
                                          .withAlpha(isDark ? 24 : 14)
                                      : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                              border: isToday && !isRangeEdge
                                  ? Border.all(
                                      color: const Color(0xFF6366F1),
                                      width: 1.6,
                                    )
                                  : null,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '$dayNum',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: isRangeEdge ||
                                            isInRange ||
                                            isToday ||
                                            hasFiles
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: isRangeEdge
                                        ? Colors.white
                                        : isInRange
                                            ? (isDark
                                                ? Colors.white
                                                : const Color(0xFF3730A3))
                                            : isWeekend && !hasFiles
                                                ? const Color(0xFFF43F5E)
                                                    .withAlpha(185)
                                                : hasFiles
                                                    ? null
                                                    : Colors.grey.shade500,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                SizedBox(
                                  height: 5,
                                  child: dots.isEmpty
                                      ? null
                                      : Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: dots
                                              .map(
                                                (c) => Container(
                                                  width: 4.5,
                                                  height: 4.5,
                                                  margin: const EdgeInsets
                                                      .symmetric(horizontal: 1),
                                                  decoration: BoxDecoration(
                                                    color: isRangeEdge
                                                        ? Colors.white
                                                        : c,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                              )
                                              .toList(),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              }

              Widget buildMonthYearDropdown() {
                return Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Выбор года (горизонтальная лента)
                      Row(
                        children: [
                          Text(
                            'Год',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.grey.shade500,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '$pickerYear',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF6366F1),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 38,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          itemCount: yearsList.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (_, idx) {
                            final y = yearsList[idx];
                            final selected = y == pickerYear;
                            return ChoiceChip(
                              label: Text(
                                '$y',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: selected ? Colors.white : null,
                                ),
                              ),
                              selected: selected,
                              showCheckmark: false,
                              selectedColor: const Color(0xFF4F46E5),
                              onSelected: (_) {
                                setSheetState(() => pickerYear = y);
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Месяц',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.grey.shade500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: 12,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 2.35,
                        ),
                        itemBuilder: (_, i) {
                          final m = i + 1;
                          final isCurrent = pickerYear == displayedMonth.year &&
                              m == displayedMonth.month;
                          final hasFilesInMonth =
                              monthsWithFiles.contains(pickerYear * 100 + m);
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              final target = _monthToPageIndex(pickerYear, m);
                              setSheetState(() {
                                showMonthYearPicker = false;
                                displayedMonth = DateTime(pickerYear, m, 1);
                              });
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                animateToMonthIndex(target);
                              });
                            },
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: isCurrent
                                    ? const LinearGradient(
                                        colors: [
                                          Color(0xFF4F46E5),
                                          Color(0xFF0EA5E9),
                                        ],
                                      )
                                    : null,
                                color: isCurrent
                                    ? null
                                    : isDark
                                        ? Colors.white.withAlpha(14)
                                        : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(14),
                                border: hasFilesInMonth && !isCurrent
                                    ? Border.all(
                                        color: const Color(0xFF6366F1)
                                            .withAlpha(95),
                                      )
                                    : null,
                              ),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: Text(
                                      _monthsNominativeRu[i],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: isCurrent ? Colors.white : null,
                                      ),
                                    ),
                                  ),
                                  if (hasFilesInMonth) ...[
                                    const SizedBox(width: 5),
                                    Container(
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: isCurrent
                                            ? Colors.white
                                            : const Color(0xFF6366F1),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                );
              }

              return SafeArea(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF151B28) : Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(65),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Градиентный заголовок с раскрывающимся выбором месяца и года
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF4F46E5), Color(0xFF0EA5E9)],
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 38,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: Colors.white.withAlpha(120),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  onPressed: () => shiftMonth(-1),
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.white.withAlpha(32),
                                  ),
                                  icon: const Icon(
                                    Icons.chevron_left_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                                Expanded(
                                  child: Center(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () {
                                        setSheetState(() {
                                          showMonthYearPicker =
                                              !showMonthYearPicker;
                                          pickerYear = displayedMonth.year;
                                        });
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withAlpha(
                                            showMonthYearPicker ? 52 : 28,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color: Colors.white.withAlpha(70),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '${_monthsNominativeRu[displayedMonth.month - 1]} ${displayedMonth.year}',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 16.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            AnimatedRotation(
                                              turns: showMonthYearPicker
                                                  ? 0.5
                                                  : 0.0,
                                              duration: const Duration(
                                                milliseconds: 220,
                                              ),
                                              child: const Icon(
                                                Icons.keyboard_arrow_down_rounded,
                                                color: Colors.white,
                                                size: 20,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => shiftMonth(1),
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.white.withAlpha(32),
                                  ),
                                  icon: const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              headerSubtitle(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withAlpha(225),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Тело календаря: либо раскрытый выбор месяца/года, либо плавный свайп по месяцам
                      AnimatedCrossFade(
                        duration: const Duration(milliseconds: 240),
                        sizeCurve: Curves.easeOutCubic,
                        crossFadeState: showMonthYearPicker
                            ? CrossFadeState.showSecond
                            : CrossFadeState.showFirst,
                        firstChild: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(14, 12, 14, 4),
                              child: Row(
                                children: List.generate(7, (idx) {
                                  final isWeekend = idx >= 5;
                                  return Expanded(
                                    child: Center(
                                      child: Text(
                                        _weekdaysRu[idx],
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: isWeekend
                                              ? const Color(0xFFF43F5E)
                                              : Colors.grey.shade500,
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            ),
                            SizedBox(
                              height: 302,
                              child: PageView.builder(
                                controller: pageCtrl,
                                physics: const _SmoothCalendarScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                itemCount: totalMonths,
                                onPageChanged: (idx) {
                                  setSheetState(() {
                                    currentPageIndex = idx;
                                    displayedMonth = _pageIndexToMonth(idx);
                                    pickerYear = displayedMonth.year;
                                  });
                                },
                                itemBuilder: (_, pageIdx) {
                                  return buildMonthGrid(
                                    _pageIndexToMonth(pageIdx),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                        secondChild: buildMonthYearDropdown(),
                      ),

                      // Нижняя панель: Сегодня / Сбросить / Применить
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                        child: Row(
                          children: [
                            TextButton.icon(
                              onPressed: () {
                                final todayPage =
                                    _monthToPageIndex(now.year, now.month);
                                setSheetState(() {
                                  showMonthYearPicker = false;
                                  draftStart = now;
                                  draftEnd = null;
                                  displayedMonth =
                                      DateTime(now.year, now.month, 1);
                                  pickerYear = now.year;
                                });
                                WidgetsBinding.instance
                                    .addPostFrameCallback((_) {
                                  animateToMonthIndex(todayPage);
                                });
                              },
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                              ),
                              icon: const Icon(Icons.today_rounded, size: 17),
                              label: const Text(
                                'Сегодня',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (draftStart != null)
                              TextButton(
                                onPressed: () {
                                  setSheetState(() {
                                    draftStart = null;
                                    draftEnd = null;
                                  });
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                ),
                                child: const Text(
                                  'Сбросить',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            const Spacer(),
                            FilledButton(
                              onPressed: () {
                                setState(() {
                                  _pickedStartDay = draftStart;
                                  _pickedEndDay = draftEnd;
                                });
                                Navigator.pop(ctx);
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF4F46E5),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: Text(
                                applyButtonLabel(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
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
    } finally {
      pageCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = _filteredFiles;

    final grouped = <DateTime, List<ExplorerItem>>{};
    for (final f in items) {
      final key = _dayOnly(f.modified);
      grouped.putIfAbsent(key, () => []).add(f);
    }
    final days = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    const chips = [
      ('all', 'Все'),
      ('image', 'Фото'),
      ('video', 'Видео'),
      ('doc', 'Документы'),
      ('downloads', 'Загрузки'),
      ('audio', 'Аудио'),
    ];

    final allVisibleSelected =
        items.isNotEmpty && items.every((e) => _selectedPaths.contains(e.path));

    return PopScope(
      canPop: !_isSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSelecting) {
          _clearSelection();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _isSelecting
              ? IconButton(
                  onPressed: _clearSelection,
                  icon: const Icon(Icons.close_rounded),
                )
              : null,
          title: Text(
            _isSelecting
                ? 'Выбрано: ${_selectedPaths.length}'
                : 'Временная шкала',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
          actions: _isSelecting
              ? [
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (allVisibleSelected) {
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
                    child: Text(
                      allVisibleSelected ? 'Снять всё' : 'Выбрать всё',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ]
              : [
                  if (_hasDateFilter)
                    IconButton(
                      onPressed: _clearDateFilter,
                      icon: const Icon(Icons.event_busy_rounded),
                      tooltip: 'Сбросить даты',
                    ),
                  IconButton(
                    onPressed: _showDesignerCalendar,
                    icon: const Icon(Icons.calendar_month_rounded),
                    tooltip: 'Открыть календарь',
                  ),
                ],
        ),
        body: Column(
          children: [
            SizedBox(
              height: 46,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                itemCount: chips.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final (key, label) = chips[i];
                  final selected = _filter == key;
                  return ChoiceChip(
                    label: Text(
                      label,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: selected ? Colors.white : null,
                      ),
                    ),
                    selected: selected,
                    selectedColor: const Color(0xFF6366F1),
                    onSelected: (_) => setState(() => _filter = key),
                  );
                },
              ),
            ),
            if (_hasDateFilter)
              GestureDetector(
                onTap: _showDesignerCalendar,
                child: Container(
                  margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withAlpha(24),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFF6366F1).withAlpha(90),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isDateRange
                            ? Icons.date_range_rounded
                            : Icons.event_rounded,
                        color: const Color(0xFF6366F1),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _formatActiveDateLabel(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _clearDateFilter,
                        child: const Text('Все дни'),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: days.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 52,
                              color: Colors.grey.shade400,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _hasDateFilter
                                  ? (_isDateRange
                                      ? 'За выбранный диапазон дат файлов не найдено'
                                      : 'За выбранный день файлов не найдено')
                                  : 'Файлы для отображения не найдены',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Colors.grey.shade500,
                              ),
                            ),
                            if (_hasDateFilter) ...[
                              const SizedBox(height: 12),
                              FilledButton.tonal(
                                onPressed: _clearDateFilter,
                                child: const Text('Показать все дни'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(
                        14,
                        6,
                        14,
                        _isSelecting ? 96 : 28,
                      ),
                      itemCount: days.length,
                      itemBuilder: (_, idx) {
                        final day = days[idx];
                        final dayItems = grouped[day]!;
                        final dayBytes = dayItems.fold<int>(
                          0,
                          (sum, e) => sum + e.sizeBytes,
                        );

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _formatDayHeading(day),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${pluralize(dayItems.length, 'файл', 'файла', 'файлов')} • ${formatBytes(dayBytes)}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.grey.shade500,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                                childAspectRatio: 0.88,
                              ),
                              itemCount: dayItems.length,
                              itemBuilder: (_, i) {
                                final item = dayItems[i];
                                final pal = widget.colorForItem(item);
                                final isSelected =
                                    _selectedPaths.contains(item.path);
                                return GestureDetector(
                                  onTap: () {
                                    if (_isSelecting) {
                                      _toggleSelect(item);
                                    } else {
                                      widget.onTapItem(item, dayItems);
                                    }
                                  },
                                  onLongPress: () => _toggleSelect(item),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 140),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF161B26)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isSelected
                                            ? const Color(0xFF6366F1)
                                            : Colors.grey.withAlpha(35),
                                        width: isSelected ? 2.6 : 1,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        FileThumbnailWidget(
                                          item: item,
                                          palette: pal,
                                          size: 130,
                                          borderRadius: 0,
                                          fill: true,
                                        ),
                                        if (isSelected)
                                          Container(
                                            color: const Color(0xFF6366F1)
                                                .withAlpha(55),
                                          ),
                                        if (item.category == FileCategory.video)
                                          Center(
                                            child: Container(
                                              width: 34,
                                              height: 34,
                                              decoration: BoxDecoration(
                                                color: Colors.black.withAlpha(140),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.play_arrow_rounded,
                                                color: Colors.white,
                                                size: 22,
                                              ),
                                            ),
                                          ),
                                        if (_isSelecting)
                                          Positioned(
                                            top: 6,
                                            right: 6,
                                            child: Container(
                                              width: 24,
                                              height: 24,
                                              decoration: BoxDecoration(
                                                color: isSelected
                                                    ? const Color(0xFF6366F1)
                                                    : Colors.black.withAlpha(120),
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.white,
                                                  width: 1.8,
                                                ),
                                              ),
                                              child: isSelected
                                                  ? const Icon(
                                                      Icons.check_rounded,
                                                      color: Colors.white,
                                                      size: 15,
                                                    )
                                                  : null,
                                            ),
                                          ),
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            padding: const EdgeInsets.fromLTRB(
                                              6,
                                              14,
                                              6,
                                              5,
                                            ),
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                begin: Alignment.topCenter,
                                                end: Alignment.bottomCenter,
                                                colors: [
                                                  Colors.transparent,
                                                  Colors.black.withAlpha(195),
                                                ],
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  item.name,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                                Text(
                                                  formatBytes(item.sizeBytes),
                                                  style: const TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 9.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
        bottomNavigationBar: _isSelecting
            ? SafeArea(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1B2333) : Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFF6366F1).withAlpha(110),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF6366F1).withAlpha(40),
                        blurRadius: 16,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      if (widget.onSendWifi != null)
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            onPressed: () async {
                              final selected = _selectedItems();
                              if (selected.isEmpty) return;
                              await widget.onSendWifi!(selected);
                              if (mounted) _clearSelection();
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0EA5E9),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.wifi_tethering_rounded, size: 19),
                            label: const Text(
                              'По Wi-Fi',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      if (widget.onShareMultiple != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final selected = _selectedItems();
                              if (selected.isEmpty) return;
                              await widget.onShareMultiple!(selected);
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Icon(
                              Icons.share_rounded,
                              color: Color(0xFF10B981),
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                      if (widget.onDeleteMultiple != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final selected = _selectedItems();
                              if (selected.isEmpty) return;
                              final deletedPaths =
                                  selected.map((e) => e.path).toSet();
                              await widget.onDeleteMultiple!(selected);
                              if (!mounted) return;
                              setState(() {
                                _allFiles.removeWhere(
                                  (f) =>
                                      deletedPaths.contains(f.path) &&
                                      !File(f.path).existsSync(),
                                );
                                _selectedPaths.clear();
                              });
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              color: Color(0xFFE11D48),
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            : null,
      ),
    );
  }
}
