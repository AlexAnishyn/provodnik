import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

  const FileThumbnailWidget({
    super.key,
    required this.item,
    required this.palette,
    this.size = 48,
    this.borderRadius = 14,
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
    if (oldWidget.item.path != widget.item.path) {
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
    final targetPx = (widget.size * 2.5).round().clamp(120, 320);

    if (item.category == FileCategory.video) {
      final bytes = await ThumbnailCache.loadBytes(item.path, 'video', maxSize: targetPx);
      if (mounted && bytes != null) setState(() => _thumbBytes = bytes);
    } else if (ext == 'pdf') {
      final bytes = await ThumbnailCache.loadBytes(item.path, 'pdf', maxSize: targetPx);
      if (mounted && bytes != null) setState(() => _thumbBytes = bytes);
    } else if (item.category == FileCategory.apk) {
      final bytes = await ThumbnailCache.loadBytes(item.path, 'apk', maxSize: targetPx);
      if (mounted && bytes != null) setState(() => _thumbBytes = bytes);
    } else if (isTextPreviewable(ext) && widget.size >= 56) {
      final txt = await ThumbnailCache.loadTextSnippet(item.path, maxChars: 110);
      if (mounted && txt != null) setState(() => _textSnippet = txt);
    }
  }

  Widget _buildFallbackBox() {
    final isFolder = widget.item.isDirectory;
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        gradient: isFolder ? widget.palette.gradient : null,
        color: isFolder ? null : widget.palette.primary.withAlpha(34),
        borderRadius: BorderRadius.circular(widget.borderRadius),
      ),
      child: Icon(
        iconForCategory(widget.item.category),
        color: isFolder ? Colors.white : widget.palette.primary,
        size: widget.size * 0.48,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    if (item.isDirectory) return _buildFallbackBox();

    // 1. Настоящие фотографии
    if (item.category == FileCategory.image) {
      final cachePx = (widget.size * 2.6).round().clamp(96, 360);
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Image.file(
            File(item.path),
            fit: BoxFit.cover,
            cacheWidth: cachePx,
            errorBuilder: (_, __, ___) => _buildFallbackBox(),
          ),
        ),
      );
    }

    // 2. Живой стоп-кадр видео
    if (item.category == FileCategory.video && _thumbBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(_thumbBytes!, fit: BoxFit.cover),
              Container(color: Colors.black.withAlpha(60)),
              Center(
                child: Container(
                  width: widget.size * 0.44,
                  height: widget.size * 0.44,
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(140),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: widget.size * 0.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 3. Первая страница PDF
    if (item.extension == 'pdf' && _thumbBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(_thumbBytes!, fit: BoxFit.cover),
              Positioned(
                right: 3,
                bottom: 3,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'PDF',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 8,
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

    // 4. Иконка приложения из APK
    if (item.category == FileCategory.apk && _thumbBytes != null) {
      return Container(
        width: widget.size,
        height: widget.size,
        padding: EdgeInsets.all(widget.size * 0.12),
        decoration: BoxDecoration(
          color: widget.palette.primary.withAlpha(28),
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
        child: Image.memory(_thumbBytes!, fit: BoxFit.contain),
      );
    }

    // 5. Мини-лист текста для текстовых файлов и логов
    if (_textSnippet != null && widget.size >= 56) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Container(
        width: widget.size,
        height: widget.size,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1F2636) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(
            color: widget.palette.primary.withAlpha(70),
            width: 1,
          ),
        ),
        child: Stack(
          children: [
            Text(
              _textSnippet!,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 7.5,
                height: 1.2,
                fontFamily: 'monospace',
                color: isDark ? Colors.white70 : Colors.black87,
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: widget.palette.primary,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  item.extension.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 7,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return _buildFallbackBox();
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

  int _tabIndex = 0; // 0 Обзор, 1 Файлы, 2 Загрузки, 3 Очистка
  FileCategory? _activeCategoryFilter;
  bool _isGridView = true;
  String _sortBy = 'name'; // 'name' | 'date' | 'size'
  String _searchQuery = '';
  String _searchTypeFilter = 'all';
  String _cleanupFilter = 'all'; // 'all' | 'unused' | 'junk' | 'apk' | 'large'
  final Set<String> _selectedCleanupPaths = {};
  int _totalFreedBytesSession = 0;

  // Режим перемещения файла или папки
  ExplorerItem? _pendingMoveItem;
  bool _isMoving = false;

  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initExplorer();
  }

  @override
  void dispose() {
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

    setState(() {
      _volumes = volumes;
      _activeVolume = activeVol;
      _currentPath = targetPath;
      _isLoading = false;
    });

    await _loadDirectory(targetPath);
    await _scanAllVolumes();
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

  Future<void> _scanAllVolumes() async {
    if (_isScanning) return;
    setState(() => _isScanning = true);

    final indexed = <ExplorerItem>[];
    final downloads = <ExplorerItem>[];
    final candidates = <ExplorerItem>[];
    final now = DateTime.now();

    Future<void> walk(Directory dir, int depth, bool insideDownload) async {
      if (depth > 5 || indexed.length >= 4500) return;
      List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } catch (_) {
        return;
      }

      for (final entity in entries) {
        final name = entity.path.split('/').last;
        if (name.isEmpty || name.startsWith('.')) continue;

        final lowPath = entity.path.toLowerCase();
        if (lowPath.contains('/android/data') ||
            lowPath.contains('/android/obb') ||
            lowPath.contains('/android/media')) {
          continue;
        }

        try {
          final stat = entity.statSync();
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
      _isScanning = false;
    });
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
    setState(() {
      _pendingMoveItem = item;
      _tabIndex = 1;
      _activeCategoryFilter = null;
      _searchQuery = '';
      _searchController.clear();
    });
    _loadDirectory(item.parentPath);
    _showSnack('Откройте нужную папку и нажмите «Переместить сюда»');
  }

  void _cancelMoveItem() {
    if (_isMoving) return;
    setState(() => _pendingMoveItem = null);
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

  Future<void> _executeMoveToCurrentFolder() async {
    final item = _pendingMoveItem;
    if (item == null || _isMoving) return;

    final destDir = _currentPath;
    if (destDir == item.parentPath) {
      _showSnack('Объект уже находится в этой папке');
      return;
    }
    if (item.isDirectory &&
        (destDir == item.path || destDir.startsWith('${item.path}/'))) {
      _showSnack('Нельзя переместить папку саму в себя', isError: true);
      return;
    }

    String targetPath = '$destDir/${item.name}';
    if (FileSystemEntity.typeSync(targetPath) != FileSystemEntityType.notFound) {
      final uniquePath = _resolveUniquePath(destDir, item.name, item.isDirectory);
      final uniqueName = uniquePath.split('/').last;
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
      targetPath = uniquePath;
    }

    setState(() => _isMoving = true);
    try {
      if (item.isDirectory) {
        try {
          await Directory(item.path).rename(targetPath);
        } catch (_) {
          // Резервный перенос между разными накопителями (внутренняя память <-> SD-карта)
          await _copyDirectoryRecursive(Directory(item.path), Directory(targetPath));
          await Directory(item.path).delete(recursive: true);
        }
        final oldPrefix = item.path;
        final updatedColors = <String, String>{};
        bool colorsChanged = false;
        _customFolderColors.forEach((k, v) {
          if (k == oldPrefix) {
            updatedColors[targetPath] = v;
            colorsChanged = true;
          } else if (k.startsWith('$oldPrefix/')) {
            updatedColors[k.replaceFirst(oldPrefix, targetPath)] = v;
            colorsChanged = true;
          } else {
            updatedColors[k] = v;
          }
        });
        if (colorsChanged) {
          _customFolderColors = updatedColors;
          await _saveCustomColors();
        }
      } else {
        try {
          await File(item.path).rename(targetPath);
        } catch (_) {
          await File(item.path).copy(targetPath);
          await File(item.path).delete();
        }
      }

      if (!mounted) return;
      final movedName = targetPath.split('/').last;
      setState(() {
        _pendingMoveItem = null;
        _isMoving = false;
      });
      ThumbnailCache.clear();
      await _loadAllData();
      _showSnack('Перемещено: $movedName', isSuccess: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isMoving = false);
      _showSnack('Не удалось переместить (проверьте права записи)', isError: true);
    }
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

  Future<void> _confirmDeleteSingle(ExplorerItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить ${item.isDirectory ? 'папку' : 'файл'}?'),
        content: Text(
          '«${item.name}» будет удалён с устройства без возможности восстановления.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      if (item.isDirectory) {
        await Directory(item.path).delete(recursive: true);
      } else {
        await File(item.path).delete();
      }
      _selectedCleanupPaths.remove(item.path);
      await _loadAllData();
      _showSnack('Удалено: ${item.name}', isSuccess: true);
    } catch (_) {
      _showSnack('Не удалось удалить объект', isError: true);
    }
  }

  Future<void> _showItemMenu(ExplorerItem item) async {
    final pal = _colorForItem(item);
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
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
                Row(
                  children: [
                    FileThumbnailWidget(item: item, palette: pal, size: 46, borderRadius: 13),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}',
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22),
                if (!item.isDirectory)
                  ListTile(
                    leading: const Icon(Icons.visibility_rounded, color: Color(0xFF6366F1)),
                    title: const Text('Предпросмотр'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showPreviewSheet(item);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.open_in_new_rounded, color: Color(0xFF8B5CF6)),
                  title: Text(item.isDirectory ? 'Открыть папку' : 'Открыть'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _openItem(item);
                  },
                ),
                if (item.isDirectory)
                  ListTile(
                    leading: const Icon(Icons.palette_rounded, color: Color(0xFF9333EA)),
                    title: const Text('Сменить цвет папки'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showChangeColorSheet(item);
                    },
                  )
                else
                  ListTile(
                    leading: const Icon(Icons.folder_open_rounded, color: Color(0xFF06B6D4)),
                    title: const Text('Показать в папке'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _jumpToFolder(item.parentPath);
                    },
                  ),
                if (!item.isDirectory)
                  ListTile(
                    leading: const Icon(Icons.share_rounded, color: Color(0xFF10B981)),
                    title: const Text('Поделиться'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _shareItem(item);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.drive_file_move_rounded, color: Color(0xFF3B82F6)),
                  title: const Text('Переместить'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _startMoveItem(item);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.drive_file_rename_outline_rounded, color: Color(0xFFF59E0B)),
                  title: const Text('Переименовать'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showRenameDialog(item);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFE11D48)),
                  title: const Text(
                    'Удалить',
                    style: TextStyle(color: Color(0xFFE11D48), fontWeight: FontWeight.w700),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmDeleteSingle(item);
                  },
                ),
              ],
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
                    const SizedBox(height: 16),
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
                          const SizedBox(width: 10),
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
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _shareItem(item);
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.share_rounded, size: 18, color: Color(0xFF10B981)),
                            label: const Text('Поделиться'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _startMoveItem(item);
                            },
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.drive_file_move_rounded, size: 18, color: Color(0xFF3B82F6)),
                            label: const Text('Переместить'),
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

    int deletedCount = 0;
    int freedBytes = 0;
    for (final item in selectedItems) {
      try {
        final f = File(item.path);
        if (await f.exists()) {
          await f.delete();
          deletedCount++;
          freedBytes += item.sizeBytes;
        }
      } catch (_) {}
    }

    _selectedCleanupPaths.clear();
    _totalFreedBytesSession += freedBytes;
    ThumbnailCache.clear();
    await _loadAllData();

    _showSnack(
      'Удалено ${pluralize(deletedCount, 'файл', 'файла', 'файлов')} • Освобождено ${formatBytes(freedBytes)}',
      isSuccess: true,
    );
  }

  /* =========================================================================
     UI: ШАПКА, БАННЕР ПЕРЕМЕЩЕНИЯ, ПРАВА ДОСТУПА
     ========================================================================= */

  Widget _buildHeader(bool isDark) {
    final activeVol = _activeVolume;
    final subtitle = activeVol != null && activeVol.totalBytes > 0
        ? 'Свободно ${formatBytes(activeVol.freeBytes)} из ${formatBytes(activeVol.totalBytes)}'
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
    final item = _pendingMoveItem!;
    final pal = _colorForItem(item);
    final inBrowser =
        _tabIndex == 1 && _activeCategoryFilter == null && _searchQuery.isEmpty;
    final isSameFolder = inBrowser && _currentPath == item.parentPath;
    final isIntoSelf = inBrowser &&
        item.isDirectory &&
        (_currentPath == item.path || _currentPath.startsWith('${item.path}/'));
    final canDropHere = inBrowser && !isSameFolder && !isIntoSelf && !_isMoving;

    String buttonLabel;
    if (_isMoving) {
      buttonLabel = 'Перенос...';
    } else if (!inBrowser) {
      buttonLabel = 'К папкам';
    } else if (isSameFolder) {
      buttonLabel = 'Уже здесь';
    } else if (isIntoSelf) {
      buttonLabel = 'Нельзя сюда';
    } else {
      buttonLabel = 'Переместить сюда';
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
                item: item,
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
                      'Перемещение: ${item.name}',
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
            ..._recentDownloads.take(4).map((f) => _buildFileListTile(f, isDark)),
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
    final items = _activeCategoryFilter != null
        ? _sortedItems(
            _indexedFiles
                .where((e) => !e.isDirectory && e.category == _activeCategoryFilter)
                .toList(),
          )
        : _sortedItems(_currentEntries);

    return Column(
      children: [
        // Переключатель накопителей (если есть SD-карта) и хлебные крошки
        if (_activeCategoryFilter != null)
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
                        Icons.folder_open_rounded,
                        size: 56,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Здесь пока пусто',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadDirectory(_currentPath),
                  child: _isGridView
                      ? GridView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 1.05,
                          ),
                          itemCount: items.length,
                          itemBuilder: (_, i) => _buildFileGridTile(items[i], isDark),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
                          itemCount: items.length,
                          itemBuilder: (_, i) => _buildFileListTile(items[i], isDark),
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

  Widget _buildFileGridTile(ExplorerItem item, bool isDark) {
    final pal = _colorForItem(item);
    return GestureDetector(
      onTap: () => item.isDirectory ? _openItem(item) : _showPreviewSheet(item),
      onLongPress: () => _showItemMenu(item),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161B26) : Colors.white,
          borderRadius: BorderRadius.circular(22),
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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FileThumbnailWidget(
                  item: item,
                  palette: pal,
                  size: 54,
                  borderRadius: 16,
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => _showItemMenu(item),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(Icons.more_vert_rounded, color: Colors.grey.shade500),
                ),
              ],
            ),
            const Spacer(),
            Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(height: 3),
            Text(
              item.isDirectory
                  ? formatDateRu(item.modified)
                  : '${formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileListTile(ExplorerItem item, bool isDark, {bool showPath = false}) {
    final pal = _colorForItem(item);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161B26) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 25 : 6),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        onTap: () => item.isDirectory ? _openItem(item) : _showPreviewSheet(item),
        onLongPress: () => _showItemMenu(item),
        leading: FileThumbnailWidget(
          item: item,
          palette: pal,
          size: 48,
          borderRadius: 14,
        ),
        title: Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
        ),
        subtitle: Text(
          showPath
              ? '${_formatReadablePath(item.parentPath)} • ${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)}'
              : '${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)} • ${formatDateRu(item.modified)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
        ),
        trailing: IconButton(
          onPressed: () => _showItemMenu(item),
          icon: Icon(Icons.more_vert_rounded, color: Colors.grey.shade500),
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
        ...list.map((f) => _buildFileListTile(f, isDark)),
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
            onRefresh: _scanAllVolumes,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                // Главная карточка очистки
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
                                  _cleanupCandidates.isNotEmpty
                                      ? formatBytes(totalAvailable)
                                      : 'Память чиста!',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 26,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _isScanning ? null : _scanAllVolumes,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white.withAlpha(55),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Сканировать'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _cleanupCandidates.isNotEmpty
                            ? 'Каждый файл показан с миниатюрой. Ничего не удаляется без вашего подтверждения.'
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
                          // Крупная живая миниатюра файла (68x68)
                          GestureDetector(
                            onTap: () => _showPreviewSheet(item, fromCleanup: true),
                            child: FileThumbnailWidget(
                              item: item,
                              palette: pal,
                              size: 68,
                              borderRadius: 16,
                            ),
                          ),
                          const SizedBox(width: 12),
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

        // Нижняя кнопка перехода к подтверждению очистки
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
                          : 'Перейти к очистке (${selectedItems.length})',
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
                  itemBuilder: (_, i) =>
                      _buildFileListTile(results[i], isDark, showPath: true),
                ),
        ),
      ],
    );
  }

  /* =========================================================================
     СБОРКА ОСНОВНОГО SCAFFOLD И ОБРАБОТКА КНОПКИ "НАЗАД"
     ========================================================================= */

  bool _canPopApp() {
    if (_searchQuery.isNotEmpty) return false;
    if (_activeCategoryFilter != null) return false;
    if (_tabIndex == 1) {
      final isRoot = _volumes.any((v) => v.path == _currentPath);
      if (!isRoot) return false;
    }
    if (_tabIndex != 0) return false;
    return true;
  }

  void _handleBackNavigation() {
    if (_searchQuery.isNotEmpty) {
      _searchController.clear();
      setState(() => _searchQuery = '');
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
        _searchQuery.isEmpty;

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
              if (_hasPermission && _pendingMoveItem != null)
                _buildMoveBanner(isDark),
            ],
          ),
        ),
        floatingActionButton: showFab
            ? FloatingActionButton.extended(
                onPressed: _showCreateFolderSheet,
                backgroundColor: const Color(0xFF6366F1),
                foregroundColor: Colors.white,
                icon: const Icon(Icons.create_new_folder_rounded),
                label: const Text(
                  'Новая папка',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              )
            : null,
        bottomNavigationBar: _hasPermission
            ? NavigationBar(
                selectedIndex: _tabIndex,
                onDestinationSelected: (idx) {
                  setState(() {
                    _tabIndex = idx;
                    if (idx != 1) _activeCategoryFilter = null;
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
                ],
              )
            : null,
      ),
    );
  }
}
