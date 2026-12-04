import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const ProvodnikApp());
}

/* ============================================================================
   НАТИВНЫЙ МОСТ С ANDROID (РАЗРЕШЕНИЯ, ПАМЯТЬ, ОТКРЫТИЕ ФАЙЛОВ)
   ============================================================================ */

class NativeBridge {
  static const _channel = MethodChannel('provodnik/native');

  static Future<bool> hasStoragePermission() async {
    try {
      final result = await _channel.invokeMethod<bool>('checkStoragePermission');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestStoragePermission() async {
    try {
      await _channel.invokeMethod('requestStoragePermission');
    } catch (_) {}
  }

  static Future<StorageStats> getStorageInfo() async {
    try {
      final map = await _channel.invokeMethod<Map>('getStorageInfo');
      if (map != null) {
        return StorageStats(
          totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
          freeBytes: (map['freeBytes'] as num?)?.toInt() ?? 0,
          rootPath: (map['rootPath'] as String?) ?? '/storage/emulated/0',
        );
      }
    } catch (_) {}
    return const StorageStats(
      totalBytes: 128 * 1024 * 1024 * 1024,
      freeBytes: 64 * 1024 * 1024 * 1024,
      rootPath: '/storage/emulated/0',
    );
  }

  static Future<bool> openFile(String path) async {
    try {
      final ok = await _channel.invokeMethod<bool>('openFile', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> getConfigDir() async {
    try {
      return await _channel.invokeMethod<String>('getAppConfigDir');
    } catch (_) {
      return null;
    }
  }
}

/* ============================================================================
   МОДЕЛИ ДАННЫХ И ЦВЕТОВАЯ ПАЛИТРА
   ============================================================================ */

class StorageStats {
  final int totalBytes;
  final int freeBytes;
  final String rootPath;

  const StorageStats({
    required this.totalBytes,
    required this.freeBytes,
    required this.rootPath,
  });

  int get usedBytes => math.max(0, totalBytes - freeBytes);
  double get usedPercent => totalBytes > 0 ? (usedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
}

class PaletteColor {
  final String id;
  final String name;
  final Color primary;
  final Color secondary;

  const PaletteColor(this.id, this.name, this.primary, this.secondary);
}

const List<PaletteColor> kPalette = [
  PaletteColor('indigo', 'Индиго', Color(0xFF4F46E5), Color(0xFF7C3AED)),
  PaletteColor('rose', 'Розовый', Color(0xFFF43F5E), Color(0xFFEC4899)),
  PaletteColor('cyan', 'Бирюза', Color(0xFF06B6D4), Color(0xFF2563EB)),
  PaletteColor('amber', 'Янтарь', Color(0xFFF59E0B), Color(0xFFEA580C)),
  PaletteColor('emerald', 'Изумруд', Color(0xFF10B981), Color(0xFF0D9488)),
  PaletteColor('violet', 'Фиолет', Color(0xFF8B5CF6), Color(0xFF9333EA)),
  PaletteColor('orange', 'Оранж', Color(0xFFF97316), Color(0xFFEF4444)),
  PaletteColor('blue', 'Синий', Color(0xFF3B82F6), Color(0xFF4F46E5)),
  PaletteColor('slate', 'Графит', Color(0xFF64748B), Color(0xFF334155)),
];

PaletteColor getPaletteById(String? id) {
  return kPalette.firstWhere((c) => c.id == id, orElse: () => kPalette.first);
}

enum FileCategory { folder, image, video, audio, doc, archive, apk, junk, other }

class ExplorerItem {
  final String path;
  final String name;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime modified;
  final FileCategory category;
  final String? cleanupReason;
  final String? cleanupTag;

  const ExplorerItem({
    required this.path,
    required this.name,
    required this.isDirectory,
    required this.sizeBytes,
    required this.modified,
    required this.category,
    this.cleanupReason,
    this.cleanupTag,
  });

  int get daysSinceModified => DateTime.now().difference(modified).inDays;

  String get parentPath => File(path).parent.path;
}

/* ============================================================================
   ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
   ============================================================================ */

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 Б';
  const units = ['Б', 'КБ', 'МБ', 'ГБ', 'ТБ'];
  int idx = 0;
  double val = bytes.toDouble();
  while (val >= 1024 && idx < units.length - 1) {
    val /= 1024;
    idx++;
  }
  if (idx == 0) return '${val.round()} Б';
  if (val < 10) return '${val.toStringAsFixed(1).replaceAll('.', ',')} ${units[idx]}';
  return '${val.round()} ${units[idx]}';
}

String formatDateShort(DateTime dt) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(dt.year, dt.month, dt.day);
  final diff = today.difference(target).inDays;

  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');

  if (diff == 0) return 'Сегодня, $hh:$mm';
  if (diff == 1) return 'Вчера, $hh:$mm';
  const months = [
    'янв.', 'февр.', 'мар.', 'апр.', 'мая', 'июн.',
    'июл.', 'авг.', 'сент.', 'окт.', 'нояб.', 'дек.'
  ];
  if (dt.year == now.year) {
    return '${dt.day} ${months[dt.month - 1]}';
  }
  return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
}

String pluralRu(int count, String one, String few, String many) {
  final m10 = count % 10;
  final m100 = count % 100;
  if (m10 == 1 && m100 != 11) return '$count $one';
  if (m10 >= 2 && m10 <= 4 && (m100 < 10 || m100 >= 20)) return '$count $few';
  return '$count $many';
}

FileCategory detectCategory(String name, bool isDir) {
  if (isDir) return FileCategory.folder;
  final lower = name.toLowerCase();
  final dot = lower.lastIndexOf('.');
  final ext = dot != -1 ? lower.substring(dot + 1) : '';

  if (['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'svg'].contains(ext)) {
    return FileCategory.image;
  }
  if (['mp4', 'mkv', 'avi', 'mov', 'webm', '3gp', 'm4v'].contains(ext)) {
    return FileCategory.video;
  }
  if (['mp3', 'wav', 'flac', 'ogg', 'm4a', 'aac', 'opus'].contains(ext)) {
    return FileCategory.audio;
  }
  if (['pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'rtf', 'csv', 'md', 'epub', 'fb2'].contains(ext)) {
    return FileCategory.doc;
  }
  if (['zip', 'rar', '7z', 'tar', 'gz', 'bz2'].contains(ext)) {
    return FileCategory.archive;
  }
  if (ext == 'apk' || ext == 'apks' || ext == 'xapk') {
    return FileCategory.apk;
  }
  if (['tmp', 'temp', 'log', 'bak', 'cache', 'dmp'].contains(ext)) {
    return FileCategory.junk;
  }
  return FileCategory.other;
}

IconData categoryIcon(FileCategory cat) {
  switch (cat) {
    case FileCategory.folder:
      return Icons.folder_rounded;
    case FileCategory.image:
      return Icons.photo_rounded;
    case FileCategory.video:
      return Icons.play_circle_fill_rounded;
    case FileCategory.audio:
      return Icons.music_note_rounded;
    case FileCategory.doc:
      return Icons.description_rounded;
    case FileCategory.archive:
      return Icons.inventory_2_rounded;
    case FileCategory.apk:
      return Icons.android_rounded;
    case FileCategory.junk:
      return Icons.cleaning_services_rounded;
    case FileCategory.other:
      return Icons.insert_drive_file_rounded;
  }
}

PaletteColor defaultCategoryPalette(FileCategory cat, String name) {
  switch (cat) {
    case FileCategory.folder:
      final lower = name.toLowerCase();
      if (lower.contains('download') || lower.contains('загруз')) return getPaletteById('cyan');
      if (lower.contains('dcim') || lower.contains('picture') || lower.contains('photo') || lower.contains('фото')) {
        return getPaletteById('rose');
      }
      if (lower.contains('music') || lower.contains('audio') || lower.contains('музык')) return getPaletteById('emerald');
      if (lower.contains('movie') || lower.contains('video') || lower.contains('видео')) return getPaletteById('violet');
      if (lower.contains('doc') || lower.contains('документ')) return getPaletteById('blue');
      if (lower.contains('telegram') || lower.contains('whatsapp')) return getPaletteById('indigo');
      final idx = name.codeUnits.fold<int>(0, (a, b) => a + b) % (kPalette.length - 1);
      return kPalette[idx];
    case FileCategory.image:
      return getPaletteById('rose');
    case FileCategory.video:
      return getPaletteById('violet');
    case FileCategory.audio:
      return getPaletteById('emerald');
    case FileCategory.doc:
      return getPaletteById('blue');
    case FileCategory.archive:
      return getPaletteById('amber');
    case FileCategory.apk:
      return getPaletteById('orange');
    case FileCategory.junk:
      return getPaletteById('slate');
    case FileCategory.other:
      return getPaletteById('indigo');
  }
}

/* ============================================================================
   КОРНЕВОЕ ПРИЛОЖЕНИЕ И ПЕРЕКЛЮЧЕНИЕ ТЕМЫ
   ============================================================================ */

class ProvodnikApp extends StatefulWidget {
  const ProvodnikApp({super.key});

  @override
  State<ProvodnikApp> createState() => _ProvodnikAppState();
}

class _ProvodnikAppState extends State<ProvodnikApp> {
  ThemeMode _themeMode = ThemeMode.light;
  bool _showSplash = true;

  void _toggleTheme() {
    setState(() {
      _themeMode = _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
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
          seedColor: const Color(0xFF4F46E5),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF4F6FB),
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
        duration: const Duration(milliseconds: 550),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: _showSplash
            ? SplashScreen(
                key: const ValueKey('splash'),
                onFinished: () {
                  if (mounted) {
                    setState(() => _showSplash = false);
                  }
                },
              )
            : MainShellScreen(
                key: const ValueKey('main'),
                isDark: _themeMode == ThemeMode.dark,
                onToggleTheme: _toggleTheme,
              ),
      ),
    );
  }
}

/* ============================================================================
   КРАСИВАЯ АНИМИРОВАННАЯ ЗАСТАВКА (SPLASH SCREEN)
   ============================================================================ */

class SplashScreen extends StatefulWidget {
  final VoidCallback onFinished;

  const SplashScreen({super.key, required this.onFinished});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _introCtrl;
  late final AnimationController _pulseCtrl;
  late final Animation<double> _logoScale;
  late final Animation<double> _textOpacity;
  late final Animation<Offset> _textSlide;
  late final Animation<double> _progressAnim;

  @override
  void initState() {
    super.initState();

    _introCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2100),
    );

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _logoScale = CurvedAnimation(
      parent: _introCtrl,
      curve: const Interval(0.0, 0.45, curve: Curves.easeOutBack),
    );

    _textOpacity = CurvedAnimation(
      parent: _introCtrl,
      curve: const Interval(0.25, 0.65, curve: Curves.easeOut),
    );

    _textSlide = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _introCtrl,
        curve: const Interval(0.25, 0.65, curve: Curves.easeOutCubic),
      ),
    );

    _progressAnim = CurvedAnimation(
      parent: _introCtrl,
      curve: const Interval(0.2, 0.95, curve: Curves.easeInOutCubic),
    );

    _introCtrl.forward().whenComplete(() {
      Future.delayed(const Duration(milliseconds: 220), widget.onFinished);
    });
  }

  @override
  void dispose() {
    _introCtrl.dispose();
    _pulseCtrl.dispose();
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
              Color(0xFF312E81),
              Color(0xFF4F46E5),
              Color(0xFF7C3AED),
              Color(0xFFDB2777),
            ],
          ),
        ),
        child: Stack(
          children: [
            // Декоративные светящиеся сферы на фоне
            AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (_, __) {
                final shift = _pulseCtrl.value * 18;
                return Stack(
                  children: [
                    Positioned(
                      top: -70 + shift,
                      right: -60,
                      child: Container(
                        width: 240,
                        height: 240,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.cyanAccent.withAlpha(38),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: -90 - shift,
                      left: -70,
                      child: Container(
                        width: 280,
                        height: 280,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.amberAccent.withAlpha(35),
                        ),
                      ),
                    ),
                    Positioned(
                      top: MediaQuery.of(context).size.height * 0.36,
                      left: -40 + shift,
                      child: Container(
                        width: 130,
                        height: 130,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withAlpha(20),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),

            // Центральная композиция заставки
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 36),
                child: Column(
                  children: [
                    const Spacer(flex: 2),
                    ScaleTransition(
                      scale: _logoScale,
                      child: AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, child) {
                          return Container(
                            padding: EdgeInsets.all(14 + _pulseCtrl.value * 6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withAlpha(28),
                              border: Border.all(
                                color: Colors.white.withAlpha(70),
                                width: 1.5,
                              ),
                            ),
                            child: child,
                          );
                        },
                        child: Container(
                          width: 108,
                          height: 108,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(32),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFFFFFFFF),
                                Color(0xFFE0E7FF),
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withAlpha(65),
                                blurRadius: 28,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              const Icon(
                                Icons.folder_rounded,
                                size: 64,
                                color: Color(0xFF4F46E5),
                              ),
                              Positioned(
                                right: 20,
                                bottom: 20,
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      colors: [Color(0xFFF43F5E), Color(0xFFF59E0B)],
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 15,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    FadeTransition(
                      opacity: _textOpacity,
                      child: SlideTransition(
                        position: _textSlide,
                        child: Column(
                          children: [
                            const Text(
                              'Проводник',
                              style: TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: -0.6,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withAlpha(32),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Text(
                                'Яркая навигация и умная очистка',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(flex: 2),
                    // Плавная полоса загрузки снизу
                    AnimatedBuilder(
                      animation: _progressAnim,
                      builder: (_, __) {
                        return Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: LinearProgressIndicator(
                                value: _progressAnim.value,
                                minHeight: 6,
                                backgroundColor: Colors.white.withAlpha(45),
                                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Подготовка файловой системы...',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withAlpha(215),
                              ),
                            ),
                          ],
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
    );
  }
}

/* ============================================================================
   ГЛАВНЫЙ ЭКРАН ПРИЛОЖЕНИЯ (НАВИГАЦИЯ, ПОИСК, ХРАНИЛИЩЕ, ОЧИСТКА)
   ============================================================================ */

class MainShellScreen extends StatefulWidget {
  final bool isDark;
  final VoidCallback onToggleTheme;

  const MainShellScreen({
    super.key,
    required this.isDark,
    required this.onToggleTheme,
  });

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> with WidgetsBindingObserver {
  int _tabIndex = 0; // 0: Обзор, 1: Файлы, 2: Загрузки, 3: Очистка
  bool _hasPermission = false;
  bool _isLoading = true;
  bool _isIndexing = false;

  StorageStats _storage = const StorageStats(
    totalBytes: 0,
    freeBytes: 0,
    rootPath: '/storage/emulated/0',
  );

  // Текущая директория и данные проводника
  String _currentPath = '/storage/emulated/0';
  FileCategory? _activeCategoryFilter;
  List<ExplorerItem> _currentEntries = [];
  List<ExplorerItem> _rootFolders = [];

  // Проиндексированные файлы устройства (для категорий, поиска, загрузок и очистки)
  List<ExplorerItem> _allIndexedFiles = [];
  List<ExplorerItem> _recentDownloads = [];
  List<ExplorerItem> _cleanupCandidates = [];
  final Set<String> _selectedCleanupPaths = {};

  // Пользовательские цвета папок (сохраняются в JSON)
  Map<String, String> _customFolderColors = {};
  String? _configFilePath;

  // Параметры отображения и фильтрации
  bool _isGridView = true;
  String _sortBy = 'name'; // 'name' | 'date' | 'size'
  String _cleanupFilter = 'all'; // 'all' | 'unused' | 'junk' | 'apk' | 'large'
  String _searchQuery = '';
  String _searchTypeFilter = 'all';
  int _totalFreedBytesSession = 0;

  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initApp();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  // Автоматическая проверка разрешения после возврата из настроек Android
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _recheckPermissionOnResume();
    }
  }

  Future<void> _recheckPermissionOnResume() async {
    final granted = await NativeBridge.hasStoragePermission();
    if (granted && !_hasPermission) {
      setState(() => _hasPermission = true);
      await _loadAllData();
    }
  }

  Future<void> _initApp() async {
    await _loadCustomColors();
    final granted = await NativeBridge.hasStoragePermission();
    final info = await NativeBridge.getStorageInfo();
    if (!mounted) return;
    setState(() {
      _hasPermission = granted;
      _storage = info;
      _currentPath = info.rootPath;
      _isLoading = false;
    });
    if (granted) {
      await _loadAllData();
    }
  }

  Future<void> _loadCustomColors() async {
    try {
      final dir = await NativeBridge.getConfigDir();
      if (dir == null) return;
      _configFilePath = '$dir/provodnik_colors.json';
      final file = File(_configFilePath!);
      if (await file.exists()) {
        final content = await file.readAsString();
        final decoded = jsonDecode(content);
        if (decoded is Map) {
          _customFolderColors = decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
        }
      }
    } catch (_) {}
  }

  Future<void> _saveCustomColors() async {
    try {
      if (_configFilePath == null) return;
      await File(_configFilePath!).writeAsString(jsonEncode(_customFolderColors));
    } catch (_) {}
  }

  Future<void> _loadAllData() async {
    final info = await NativeBridge.getStorageInfo();
    if (!mounted) return;
    setState(() {
      _storage = info;
      _isIndexing = true;
    });

    await _loadDirectory(_currentPath);
    await _loadRootFolders();
    await _scanDeviceFiles();
  }

  Future<void> _loadRootFolders() async {
    final items = await _listSingleDirectory(_storage.rootPath);
    if (!mounted) return;
    setState(() {
      _rootFolders = items.where((e) => e.isDirectory && !e.name.startsWith('.')).toList();
    });
  }

  Future<void> _loadDirectory(String dirPath) async {
    final items = await _listSingleDirectory(dirPath);
    if (!mounted) return;
    setState(() {
      _currentPath = dirPath;
      _currentEntries = items;
    });
  }

  Future<List<ExplorerItem>> _listSingleDirectory(String dirPath) async {
    final List<ExplorerItem> result = [];
    try {
      final dir = Directory(dirPath);
      if (!await dir.exists()) return result;
      final entities = dir.listSync(followLinks: false);
      for (final entity in entities) {
        try {
          final path = entity.path;
          final name = path.split('/').last;
          if (name.isEmpty || name.startsWith('.')) continue;
          final stat = entity.statSync();
          final isDir = stat.type == FileSystemEntityType.directory;
          result.add(
            ExplorerItem(
              path: path,
              name: name,
              isDirectory: isDir,
              sizeBytes: isDir ? 0 : stat.size,
              modified: stat.modified,
              category: detectCategory(name, isDir),
            ),
          );
        } catch (_) {}
      }
    } catch (_) {}
    return _sortItems(result);
  }

  List<ExplorerItem> _sortItems(List<ExplorerItem> items) {
    final copy = List<ExplorerItem>.from(items);
    copy.sort((a, b) {
      if (a.isDirectory && !b.isDirectory) return -1;
      if (!a.isDirectory && b.isDirectory) return 1;
      if (_sortBy == 'size') return b.sizeBytes.compareTo(a.sizeBytes);
      if (_sortBy == 'date') return b.modified.compareTo(a.modified);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return copy;
  }

  // Безопасное индексирование файлов (с пропуском системных Android/data и Android/obb)
  Future<void> _scanDeviceFiles() async {
    final List<ExplorerItem> indexed = [];
    final List<ExplorerItem> downloads = [];
    final List<ExplorerItem> cleanup = [];

    final root = _storage.rootPath;
    final downloadDirLower = '$root/download'.toLowerCase();
    final now = DateTime.now();

    Future<void> walk(String path, int depth) async {
      if (depth > 5 || indexed.length > 5000) return;
      try {
        final dir = Directory(path);
        if (!dir.existsSync()) return;
        final children = dir.listSync(followLinks: false);
        int step = 0;
        for (final entity in children) {
          step++;
          if (step % 40 == 0) {
            await Future<void>.delayed(Duration.zero);
          }
          try {
            final p = entity.path;
            final name = p.split('/').last;
            if (name.isEmpty || name.startsWith('.')) continue;

            final lowerP = p.toLowerCase();
            if (lowerP.endsWith('/android/data') ||
                lowerP.endsWith('/android/obb') ||
                lowerP.endsWith('/android/media')) {
              continue;
            }

            final stat = entity.statSync();
            final isDir = stat.type == FileSystemEntityType.directory;
            final cat = detectCategory(name, isDir);

            if (isDir) {
              indexed.add(
                ExplorerItem(
                  path: p,
                  name: name,
                  isDirectory: true,
                  sizeBytes: 0,
                  modified: stat.modified,
                  category: FileCategory.folder,
                ),
              );
              await walk(p, depth + 1);
            } else {
              final daysOld = now.difference(stat.modified).inDays;
              String? reason;
              String? tag;

              if (cat == FileCategory.junk || stat.size == 0) {
                reason = stat.size == 0 ? 'Пустой файл (0 Б)' : 'Временный кэш / лог';
                tag = 'junk';
              } else if (cat == FileCategory.apk) {
                reason = 'Установочный APK (${daysOld > 0 ? '$daysOld дн.' : 'новый'})';
                tag = 'apk';
              } else if (daysOld >= 90 && stat.size >= 512 * 1024) {
                reason = 'Не использовался $daysOld дн.';
                tag = 'unused';
              } else if (stat.size >= 50 * 1024 * 1024) {
                reason = 'Крупный файл (${formatBytes(stat.size)})';
                tag = 'large';
              }

              final item = ExplorerItem(
                path: p,
                name: name,
                isDirectory: false,
                sizeBytes: stat.size,
                modified: stat.modified,
                category: cat,
                cleanupReason: reason,
                cleanupTag: tag,
              );

              indexed.add(item);

              if (lowerP.startsWith(downloadDirLower) || lowerP.contains('/telegram/')) {
                downloads.add(item);
              }

              if (reason != null) {
                cleanup.add(item);
              }
            }
          } catch (_) {}
        }
      } catch (_) {}
    }

    await walk(root, 0);

    downloads.sort((a, b) => b.modified.compareTo(a.modified));
    cleanup.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));

    if (!mounted) return;
    setState(() {
      _allIndexedFiles = indexed;
      _recentDownloads = downloads;
      _cleanupCandidates = cleanup;
      _selectedCleanupPaths.removeWhere(
        (p) => !cleanup.any((c) => c.path == p),
      );
      _isIndexing = false;
    });
  }

  PaletteColor _colorForItem(ExplorerItem item) {
    if (item.isDirectory && _customFolderColors.containsKey(item.path)) {
      return getPaletteById(_customFolderColors[item.path]);
    }
    return defaultCategoryPalette(item.category, item.name);
  }

  void _showSnack(String text, {bool isError = false, bool isSuccess = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError
            ? const Color(0xFFE11D48)
            : isSuccess
                ? const Color(0xFF059669)
                : const Color(0xFF1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openItem(ExplorerItem item) async {
    if (item.isDirectory) {
      setState(() {
        _tabIndex = 1;
        _activeCategoryFilter = null;
        _searchQuery = '';
        _searchController.clear();
      });
      await _loadDirectory(item.path);
    } else {
      final ok = await NativeBridge.openFile(item.path);
      if (!ok) {
        _showSnack('Нет подходящего приложения для открытия этого файла', isError: true);
      }
    }
  }

  void _jumpToFolder(String folderPath) {
    setState(() {
      _tabIndex = 1;
      _activeCategoryFilter = null;
      _searchQuery = '';
      _searchController.clear();
    });
    _loadDirectory(folderPath);
  }

  /* ==========================================================================
     ОПЕРАЦИИ С ФАЙЛАМИ: СОЗДАНИЕ ПАПКИ, ЦВЕТ, ПЕРЕИМЕНОВАНИЕ, УДАЛЕНИЕ
     ========================================================================== */

  void _showCreateFolderSheet() {
    final nameCtrl = TextEditingController();
    String selectedColorId = 'indigo';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF161B26) : Colors.white,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: Colors.grey.withAlpha(80),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Новая цветная папка',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Например: Отпуск, Важное, Учёба...',
                        filled: true,
                        fillColor: isDark ? const Color(0xFF1F2735) : const Color(0xFFF1F5F9),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Цвет папки',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: kPalette.map((p) {
                        final selected = p.id == selectedColorId;
                        return GestureDetector(
                          onTap: () => setModalState(() => selectedColorId = p.id),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(colors: [p.primary, p.secondary]),
                              border: selected
                                  ? Border.all(
                                      color: isDark ? Colors.white : Colors.black87,
                                      width: 3,
                                    )
                                  : null,
                            ),
                            child: selected
                                ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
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
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            child: const Text('Отмена'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty) {
                                _showSnack('Введите название папки', isError: true);
                                return;
                              }
                              final newPath = '$_currentPath/$name';
                              try {
                                await Directory(newPath).create(recursive: false);
                                _customFolderColors[newPath] = selectedColorId;
                                await _saveCustomColors();
                                if (ctx.mounted) Navigator.pop(ctx);
                                await _loadDirectory(_currentPath);
                                await _loadRootFolders();
                                _showSnack('Папка «$name» создана', isSuccess: true);
                              } catch (e) {
                                _showSnack('Не удалось создать папку (возможно, уже существует)', isError: true);
                              }
                            },
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            child: const Text('Создать', style: TextStyle(fontWeight: FontWeight.w700)),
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

  void _showItemActionsSheet(ExplorerItem item) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = _colorForItem(item);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF161B26) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.withAlpha(80),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(colors: [palette.primary, palette.secondary]),
                    ),
                    child: Icon(categoryIcon(item.category), color: Colors.white),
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
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)} • ${formatDateShort(item.modified)}',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.open_in_new_rounded, color: Color(0xFF4F46E5)),
                title: Text(item.isDirectory ? 'Открыть папку' : 'Открыть файл'),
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
        );
      },
    );
  }

  void _showChangeColorSheet(ExplorerItem folder) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF161B26) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Цвет для «${folder.name}»',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: kPalette.map((p) {
                  return ActionChip(
                    avatar: CircleAvatar(backgroundColor: p.primary),
                    label: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    onPressed: () async {
                      _customFolderColors[folder.path] = p.id;
                      await _saveCustomColors();
                      if (ctx.mounted) Navigator.pop(ctx);
                      setState(() {});
                      _showSnack('Цвет папки изменён на «${p.name}»', isSuccess: true);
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

  void _showRenameDialog(ExplorerItem item) {
    final ctrl = TextEditingController(text: item.name);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () async {
              final newName = ctrl.text.trim();
              if (newName.isEmpty || newName == item.name) {
                Navigator.pop(ctx);
                return;
              }
              final newPath = '${item.parentPath}/$newName';
              try {
                if (item.isDirectory) {
                  await Directory(item.path).rename(newPath);
                  if (_customFolderColors.containsKey(item.path)) {
                    _customFolderColors[newPath] = _customFolderColors.remove(item.path)!;
                    await _saveCustomColors();
                  }
                } else {
                  await File(item.path).rename(newPath);
                }
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadAllData();
                _showSnack('Переименовано в «$newName»', isSuccess: true);
              } catch (_) {
                _showSnack('Ошибка переименования', isError: true);
              }
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteSingle(ExplorerItem item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить ${item.isDirectory ? 'папку' : 'файл'}?'),
        content: Text(
          'Объект «${item.name}»${item.isDirectory ? ' и всё его содержимое будут' : ' будет'} удалён безвозвратно.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            onPressed: () async {
              try {
                if (item.isDirectory) {
                  await Directory(item.path).delete(recursive: true);
                } else {
                  await File(item.path).delete();
                }
                if (ctx.mounted) Navigator.pop(ctx);
                await _loadAllData();
                _showSnack('Удалено: ${item.name}', isSuccess: true);
              } catch (_) {
                _showSnack('Не удалось удалить объект', isError: true);
              }
            },
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
  }

  // ПОДТВЕРЖДЕНИЕ УМНОЙ ОЧИСТКИ ПОЛЬЗОВАТЕЛЕМ
  void _showCleanupConfirmSheet() {
    final selectedItems = _cleanupCandidates
        .where((c) => _selectedCleanupPaths.contains(c.path))
        .toList();
    if (selectedItems.isEmpty) return;

    final totalBytes = selectedItems.fold<int>(0, (sum, e) => sum + e.sizeBytes);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.78),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF161B26) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.withAlpha(80),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF43F5E).withAlpha(32),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.delete_sweep_rounded, color: Color(0xFFE11D48), size: 26),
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
                          'Освободится ${formatBytes(totalBytes)} (${pluralRu(selectedItems.length, 'файл', 'файла', 'файлов')})',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFE11D48),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Проверьте список перед безвозвратным удалением:',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: selectedItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final item = selectedItems[i];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1F2735) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                ),
                                Text(
                                  item.cleanupReason ?? '',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFFE11D48)),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatBytes(item.sizeBytes),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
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
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text('Отмена'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE11D48),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () async {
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
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadAllData();
                        _showSnack(
                          'Удалено $deletedCount • Освобождено ${formatBytes(freedBytes)}',
                          isSuccess: true,
                        );
                      },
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
        );
      },
    );
  }

  /* ==========================================================================
     ОСНОВНОЙ ИНТЕРФЕЙС (SCAFFOLD + НАВИГАЦИЯ)
     ========================================================================== */

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final canPopFolder = _tabIndex == 1 &&
        _activeCategoryFilter == null &&
        _searchQuery.isEmpty &&
        _currentPath != _storage.rootPath;

    return PopScope(
      canPop: !canPopFolder && _searchQuery.isEmpty && _activeCategoryFilter == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_searchQuery.isNotEmpty) {
          setState(() {
            _searchQuery = '';
            _searchController.clear();
          });
        } else if (_activeCategoryFilter != null) {
          setState(() {
            _activeCategoryFilter = null;
            _tabIndex = 0;
          });
        } else if (canPopFolder) {
          final parent = Directory(_currentPath).parent.path;
          _loadDirectory(parent.startsWith(_storage.rootPath) ? parent : _storage.rootPath);
        }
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
            ],
          ),
        ),
        floatingActionButton: (_hasPermission &&
                _tabIndex == 1 &&
                _activeCategoryFilter == null &&
                _searchQuery.isEmpty)
            ? FloatingActionButton.extended(
                onPressed: _showCreateFolderSheet,
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                icon: const Icon(Icons.create_new_folder_rounded),
                label: const Text('Новая папка', style: TextStyle(fontWeight: FontWeight.w700)),
              )
            : null,
        bottomNavigationBar: _hasPermission ? _buildBottomNav(isDark) : null,
      ),
    );
  }

  Widget _buildHeader(bool isDark) {
    final cardColor = isDark ? const Color(0xFF161B26) : Colors.white;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF4F46E5), Color(0xFF9333EA), Color(0xFFEC4899)],
                  ),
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
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: -0.3),
                    ),
                    Text(
                      _hasPermission
                          ? 'Свободно ${formatBytes(_storage.freeBytes)} из ${formatBytes(_storage.totalBytes)}'
                          : 'Требуется доступ к памяти',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (_hasPermission)
                IconButton(
                  onPressed: _isIndexing ? null : _loadAllData,
                  style: IconButton.styleFrom(backgroundColor: cardColor),
                  icon: _isIndexing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 20),
                  tooltip: 'Обновить',
                ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: widget.onToggleTheme,
                style: IconButton.styleFrom(backgroundColor: cardColor),
                icon: Icon(
                  widget.isDark ? Icons.wb_sunny_rounded : Icons.dark_mode_rounded,
                  size: 20,
                  color: widget.isDark ? Colors.amber : const Color(0xFF4F46E5),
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
                hintText: 'Поиск файлов, папок, документов...',
                hintStyle: TextStyle(fontSize: 14, color: Colors.grey.shade500),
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
                fillColor: cardColor,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: Colors.grey.withAlpha(45)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: Colors.grey.withAlpha(45)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomNav(bool isDark) {
    final cleanupCount = _cleanupCandidates.length;
    return NavigationBar(
      selectedIndex: _tabIndex,
      backgroundColor: isDark ? const Color(0xFF151A24) : Colors.white,
      indicatorColor: const Color(0xFF4F46E5).withAlpha(40),
      onDestinationSelected: (idx) {
        setState(() {
          _tabIndex = idx;
          _activeCategoryFilter = null;
          _searchQuery = '';
          _searchController.clear();
        });
      },
      destinations: [
        const NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard_rounded, color: Color(0xFF4F46E5)),
          label: 'Обзор',
        ),
        const NavigationDestination(
          icon: Icon(Icons.folder_outlined),
          selectedIcon: Icon(Icons.folder_rounded, color: Color(0xFF4F46E5)),
          label: 'Файлы',
        ),
        const NavigationDestination(
          icon: Icon(Icons.download_outlined),
          selectedIcon: Icon(Icons.download_rounded, color: Color(0xFF06B6D4)),
          label: 'Загрузки',
        ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: cleanupCount > 0,
            label: Text(cleanupCount > 99 ? '99+' : '$cleanupCount'),
            backgroundColor: const Color(0xFFE11D48),
            child: const Icon(Icons.cleaning_services_outlined),
          ),
          selectedIcon: Badge(
            isLabelVisible: cleanupCount > 0,
            label: Text(cleanupCount > 99 ? '99+' : '$cleanupCount'),
            backgroundColor: const Color(0xFFE11D48),
            child: const Icon(Icons.cleaning_services_rounded, color: Color(0xFFE11D48)),
          ),
          label: 'Очистка',
        ),
      ],
    );
  }

  Widget _buildPermissionRequestView(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF161B26) : Colors.white,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(20),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF4F46E5), Color(0xFFEC4899)],
                  ),
                ),
                child: const Icon(Icons.sd_storage_rounded, color: Colors.white, size: 38),
              ),
              const SizedBox(height: 20),
              const Text(
                'Доступ к файлам устройства',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 10),
              Text(
                'Чтобы Проводник мог показывать ваши папки, искать документы, находить последние загрузки и очищать ненужные файлы по вашему подтверждению, разрешите доступ ко всем файлам в настройках Android.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: Colors.grey.shade500, height: 1.45),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    await NativeBridge.requestStoragePermission();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text(
                    'Разрешить доступ',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _initApp,
                child: const Text('Я уже разрешил — проверить'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveTab(bool isDark) {
    switch (_tabIndex) {
      case 0:
        return _buildHomeTab(isDark);
      case 1:
        return _buildFilesTab(isDark);
      case 2:
        return _buildDownloadsTab(isDark);
      case 3:
        return _buildCleanupTab(isDark);
      default:
        return _buildHomeTab(isDark);
    }
  }

  /* ==========================================================================
     ВКЛАДКА 1: ОБЗОР
     ========================================================================== */

  Widget _buildHomeTab(bool isDark) {
    final cardBg = isDark ? const Color(0xFF161B26) : Colors.white;
    final cleanupSize = _cleanupCandidates.fold<int>(0, (s, e) => s + e.sizeBytes);

    final categories = [
      (FileCategory.image, 'Фото', getPaletteById('rose')),
      (FileCategory.video, 'Видео', getPaletteById('violet')),
      (FileCategory.audio, 'Аудио', getPaletteById('emerald')),
      (FileCategory.doc, 'Документы', getPaletteById('blue')),
      (FileCategory.archive, 'Архивы', getPaletteById('amber')),
      (FileCategory.apk, 'APK', getPaletteById('orange')),
    ];

    return RefreshIndicator(
      onRefresh: _loadAllData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          // Карточка памяти
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.grey.withAlpha(35)),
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
                        color: const Color(0xFF4F46E5).withAlpha(30),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.smartphone_rounded, color: Color(0xFF4F46E5)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Внутренняя память', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          Text(
                            'Занято ${formatBytes(_storage.usedBytes)} из ${formatBytes(_storage.totalBytes)}',
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => _jumpToFolder(_storage.rootPath),
                      child: const Text('Открыть', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: _storage.usedPercent,
                    minHeight: 11,
                    backgroundColor: isDark ? Colors.white12 : const Color(0xFFE2E8F0),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      _storage.usedPercent > 0.85 ? const Color(0xFFE11D48) : const Color(0xFF4F46E5),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Свободно: ${formatBytes(_storage.freeBytes)}',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${(_storage.usedPercent * 100).round()}%',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Баннер умной очистки
          GestureDetector(
            onTap: () => setState(() => _tabIndex = 3),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  colors: _cleanupCandidates.isNotEmpty
                      ? const [Color(0xFFF43F5E), Color(0xFFEC4899), Color(0xFFF97316)]
                      : const [Color(0xFF10B981), Color(0xFF0D9488)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: (_cleanupCandidates.isNotEmpty ? const Color(0xFFF43F5E) : const Color(0xFF10B981))
                        .withAlpha(70),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(48),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      _cleanupCandidates.isNotEmpty ? Icons.auto_awesome_rounded : Icons.check_circle_rounded,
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
                          _cleanupCandidates.isNotEmpty ? 'УМНАЯ ОЧИСТКА' : 'ПАМЯТЬ В ПОРЯДКЕ',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white70,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _cleanupCandidates.isNotEmpty
                              ? 'Можно освободить ${formatBytes(cleanupSize)}'
                              : 'Ненужных файлов не найдено',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                        if (_cleanupCandidates.isNotEmpty)
                          Text(
                            pluralRu(_cleanupCandidates.length, 'кандидат на очистку', 'кандидата на очистку', 'кандидатов на очистку'),
                            style: const TextStyle(fontSize: 12, color: Colors.white70),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 28),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Категории
          const Text('Категории', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.96,
            ),
            itemCount: categories.length,
            itemBuilder: (_, i) {
              final (cat, label, pal) = categories[i];
              final items = _allIndexedFiles.where((f) => f.category == cat).toList();
              final total = items.fold<int>(0, (s, f) => s + f.sizeBytes);
              return GestureDetector(
                onTap: () {
                  setState(() {
                    _activeCategoryFilter = cat;
                    _tabIndex = 1;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: pal.primary.withAlpha(55)),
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
                              color: pal.primary.withAlpha(32),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(categoryIcon(cat), color: pal.primary, size: 20),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: pal.primary.withAlpha(28),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${items.length}',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.primary),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                          Text(
                            formatBytes(total),
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          if (_rootFolders.isNotEmpty) ...[
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Цветные папки', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                TextButton(
                  onPressed: () => _jumpToFolder(_storage.rootPath),
                  child: const Text('Все →'),
                ),
              ],
            ),
            SizedBox(
              height: 112,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: math.min(_rootFolders.length, 10),
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final folder = _rootFolders[i];
                  final pal = _colorForItem(folder);
                  return GestureDetector(
                    onTap: () => _openItem(folder),
                    onLongPress: () => _showItemActionsSheet(folder),
                    child: Container(
                      width: 118,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: pal.primary.withAlpha(60)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(13),
                              gradient: LinearGradient(colors: [pal.primary, pal.secondary]),
                            ),
                            child: const Icon(Icons.folder_rounded, color: Colors.white, size: 22),
                          ),
                          Text(
                            folder.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Последние загрузки', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              TextButton(
                onPressed: () => setState(() => _tabIndex = 2),
                child: const Text('Все →'),
              ),
            ],
          ),
          if (_recentDownloads.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(20)),
              child: Text(
                _isIndexing ? 'Сканируем загрузки...' : 'Недавних загрузок пока нет',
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

  /* ==========================================================================
     ВКЛАДКА 2: ПРОВОДНИК ФАЙЛОВ И ПАПОК
     ========================================================================== */

  Widget _buildFilesTab(bool isDark) {
    final List<ExplorerItem> items = _activeCategoryFilter != null
        ? _sortItems(_allIndexedFiles.where((f) => f.category == _activeCategoryFilter).toList())
        : _sortItems(_currentEntries);

    return Column(
      children: [
        // Хлебные крошки или заголовок категории
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: _activeCategoryFilter != null
              ? _buildCategoryBanner(_activeCategoryFilter!, items)
              : _buildBreadcrumbs(isDark),
        ),

        // Панель сортировки и переключения Сетка/Список
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              _sortChip('Имя', 'name', isDark),
              const SizedBox(width: 6),
              _sortChip('Дата', 'date', isDark),
              const SizedBox(width: 6),
              _sortChip('Размер', 'size', isDark),
              const Spacer(),
              Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF161B26) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.grid_view_rounded,
                        size: 20,
                        color: _isGridView ? const Color(0xFF4F46E5) : Colors.grey,
                      ),
                      onPressed: () => setState(() => _isGridView = true),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.view_list_rounded,
                        size: 20,
                        color: !_isGridView ? const Color(0xFF4F46E5) : Colors.grey,
                      ),
                      onPressed: () => setState(() => _isGridView = false),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Список или сетка
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.folder_open_rounded, size: 56, color: Colors.grey.withAlpha(110)),
                      const SizedBox(height: 10),
                      Text(
                        'Здесь пока пусто',
                        style: TextStyle(fontWeight: FontWeight.w700, color: Colors.grey.shade500),
                      ),
                    ],
                  ),
                )
              : _isGridView
                  ? GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.25,
                      ),
                      itemCount: items.length,
                      itemBuilder: (_, i) => _buildFileGridCard(items[i], isDark),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                      itemCount: items.length,
                      itemBuilder: (_, i) => _buildFileListTile(items[i], isDark),
                    ),
        ),
      ],
    );
  }

  Widget _buildCategoryBanner(FileCategory cat, List<ExplorerItem> items) {
    final pal = defaultCategoryPalette(cat, '');
    final names = {
      FileCategory.image: 'Фотографии',
      FileCategory.video: 'Видеозаписи',
      FileCategory.audio: 'Аудио и музыка',
      FileCategory.doc: 'Документы',
      FileCategory.archive: 'Архивы',
      FileCategory.apk: 'Установочные APK',
    };
    final total = items.fold<int>(0, (s, e) => s + e.sizeBytes);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(colors: [pal.primary, pal.secondary]),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => setState(() {
              _activeCategoryFilter = null;
              _tabIndex = 0;
            }),
            style: IconButton.styleFrom(backgroundColor: Colors.white.withAlpha(48)),
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  names[cat] ?? 'Категория',
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                ),
                Text(
                  '${pluralRu(items.length, 'файл', 'файла', 'файлов')} • ${formatBytes(total)}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
          Icon(categoryIcon(cat), color: Colors.white, size: 28),
        ],
      ),
    );
  }

  Widget _buildBreadcrumbs(bool isDark) {
    final root = _storage.rootPath;
    final rel = _currentPath.startsWith(root)
        ? _currentPath.substring(root.length)
        : '';
    final parts = rel.split('/').where((s) => s.isNotEmpty).toList();

    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _crumbChip('Память', root, parts.isEmpty, isDark),
          for (int i = 0; i < parts.length; i++) ...[
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Icon(Icons.chevron_right_rounded, size: 18, color: Colors.grey),
            ),
            _crumbChip(
              parts[i],
              '$root/${parts.sublist(0, i + 1).join('/')}',
              i == parts.length - 1,
              isDark,
            ),
          ],
        ],
      ),
    );
  }

  Widget _crumbChip(String label, String path, bool active, bool isDark) {
    return GestureDetector(
      onTap: () => _loadDirectory(path),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF4F46E5)
              : (isDark ? const Color(0xFF161B26) : Colors.white),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : null,
          ),
        ),
      ),
    );
  }

  Widget _sortChip(String label, String key, bool isDark) {
    final active = _sortBy == key;
    return GestureDetector(
      onTap: () => setState(() => _sortBy = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? (isDark ? Colors.white : const Color(0xFF0F172A))
              : (isDark ? const Color(0xFF161B26) : Colors.white),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? (isDark ? Colors.black : Colors.white) : Colors.grey.shade500,
          ),
        ),
      ),
    );
  }

  Widget _buildFileGridCard(ExplorerItem item, bool isDark) {
    final pal = _colorForItem(item);
    return GestureDetector(
      onTap: () => _openItem(item),
      onLongPress: () => _showItemActionsSheet(item),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161B26) : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: item.isDirectory ? pal.primary.withAlpha(55) : Colors.grey.withAlpha(35),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: item.isDirectory
                        ? LinearGradient(colors: [pal.primary, pal.secondary])
                        : null,
                    color: item.isDirectory ? null : pal.primary.withAlpha(32),
                  ),
                  child: Icon(
                    categoryIcon(item.category),
                    color: item.isDirectory ? Colors.white : pal.primary,
                    size: 23,
                  ),
                ),
                InkWell(
                  onTap: () => _showItemActionsSheet(item),
                  borderRadius: BorderRadius.circular(10),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.more_vert_rounded, size: 19, color: Colors.grey),
                  ),
                ),
              ],
            ),
            Column(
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
                  item.isDirectory
                      ? formatDateShort(item.modified)
                      : '${formatBytes(item.sizeBytes)} • ${formatDateShort(item.modified)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileListTile(ExplorerItem item, bool isDark) {
    final pal = _colorForItem(item);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161B26) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.withAlpha(30)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        onTap: () => _openItem(item),
        onLongPress: () => _showItemActionsSheet(item),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: item.isDirectory
                ? LinearGradient(colors: [pal.primary, pal.secondary])
                : null,
            color: item.isDirectory ? null : pal.primary.withAlpha(32),
          ),
          child: Icon(
            categoryIcon(item.category),
            color: item.isDirectory ? Colors.white : pal.primary,
            size: 22,
          ),
        ),
        title: Text(
          item.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        subtitle: Text(
          item.isDirectory
              ? formatDateShort(item.modified)
              : '${formatBytes(item.sizeBytes)} • ${formatDateShort(item.modified)}',
          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
        ),
        trailing: IconButton(
          icon: const Icon(Icons.more_vert_rounded, size: 20, color: Colors.grey),
          onPressed: () => _showItemActionsSheet(item),
        ),
      ),
    );
  }

  /* ==========================================================================
     ВКЛАДКА 3: ПОСЛЕДНИЕ ЗАГРУЗКИ
     ========================================================================== */

  Widget _buildDownloadsTab(bool isDark) {
    final totalBytes = _recentDownloads.fold<int>(0, (s, f) => s + f.sizeBytes);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final todayList = <ExplorerItem>[];
    final yesterdayList = <ExplorerItem>[];
    final weekList = <ExplorerItem>[];
    final olderList = <ExplorerItem>[];

    for (final item in _recentDownloads) {
      final d = DateTime(item.modified.year, item.modified.month, item.modified.day);
      final diff = today.difference(d).inDays;
      if (diff <= 0) {
        todayList.add(item);
      } else if (diff == 1) {
        yesterdayList.add(item);
      } else if (diff <= 7) {
        weekList.add(item);
      } else {
        olderList.add(item);
      }
    }

    return RefreshIndicator(
      onRefresh: _loadAllData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [Color(0xFF06B6D4), Color(0xFF2563EB)],
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ИСТОРИЯ СКАЧИВАНИЙ',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white70),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Последние загрузки',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${pluralRu(_recentDownloads.length, 'файл', 'файла', 'файлов')} • ${formatBytes(totalBytes)}',
                        style: const TextStyle(fontSize: 12.5, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(48),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.download_rounded, color: Colors.white, size: 26),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_recentDownloads.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Text(
                  'В папке «Загрузки» пока нет файлов',
                  style: TextStyle(color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                ),
              ),
            )
          else ...[
            if (todayList.isNotEmpty) ..._buildDownloadGroup('Сегодня', todayList, isDark),
            if (yesterdayList.isNotEmpty) ..._buildDownloadGroup('Вчера', yesterdayList, isDark),
            if (weekList.isNotEmpty) ..._buildDownloadGroup('На этой неделе', weekList, isDark),
            if (olderList.isNotEmpty) ..._buildDownloadGroup('Ранее', olderList.take(40).toList(), isDark),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildDownloadGroup(String title, List<ExplorerItem> list, bool isDark) {
    return [
      Padding(
        padding: const EdgeInsets.only(left: 4, top: 8, bottom: 8),
        child: Text(
          title.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Colors.grey.shade500,
            letterSpacing: 0.6,
          ),
        ),
      ),
      ...list.map((f) => _buildFileListTile(f, isDark)),
    ];
  }

  /* ==========================================================================
     ВКЛАДКА 4: УМНАЯ ОЧИСТКА С ПОДТВЕРЖДЕНИЕМ ПОЛЬЗОВАТЕЛЯ
     ========================================================================== */

  Widget _buildCleanupTab(bool isDark) {
    final filtered = _cleanupCandidates.where((f) {
      if (_cleanupFilter == 'all') return true;
      return f.cleanupTag == _cleanupFilter;
    }).toList();

    final totalAvailable = _cleanupCandidates.fold<int>(0, (s, e) => s + e.sizeBytes);
    final selectedItems = _cleanupCandidates.where((f) => _selectedCleanupPaths.contains(f.path)).toList();
    final selectedBytes = selectedItems.fold<int>(0, (s, e) => s + e.sizeBytes);
    final allVisibleSelected =
        filtered.isNotEmpty && filtered.every((f) => _selectedCleanupPaths.contains(f.path));

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadAllData,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                // Шапка анализатора
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: LinearGradient(
                      colors: _cleanupCandidates.isNotEmpty
                          ? const [Color(0xFFE11D48), Color(0xFFDB2777), Color(0xFFF97316)]
                          : const [Color(0xFF10B981), Color(0xFF0D9488)],
                    ),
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
                                  'УМНЫЙ АНАЛИЗАТОР',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white70),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _cleanupCandidates.isNotEmpty ? formatBytes(totalAvailable) : 'Чисто!',
                                  style: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                  ),
                                ),
                                Text(
                                  _cleanupCandidates.isNotEmpty
                                      ? 'Найдено ${pluralRu(_cleanupCandidates.length, 'файл', 'файла', 'файлов')}'
                                      : (_totalFreedBytesSession > 0
                                          ? 'Освобождено за сеанс: ${formatBytes(_totalFreedBytesSession)}'
                                          : 'Давно неиспользуемых файлов нет'),
                                  style: const TextStyle(fontSize: 12.5, color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _isIndexing ? null : _loadAllData,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white.withAlpha(50),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.radar_rounded, size: 18),
                            label: const Text('Скан'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withAlpha(35),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.verified_user_rounded, color: Colors.white, size: 16),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Ничего не удаляется само — только после вашего личного подтверждения.',
                                style: TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.w500),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                if (_cleanupCandidates.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 38,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _cleanupFilterChip('all', 'Все (${_cleanupCandidates.length})', isDark),
                        _cleanupFilterChip('unused', 'Давно не открывались', isDark),
                        _cleanupFilterChip('junk', 'Кэш и мусор', isDark),
                        _cleanupFilterChip('apk', 'APK файлы', isDark),
                        _cleanupFilterChip('large', 'Крупные >50 МБ', isDark),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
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
                          allVisibleSelected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                          size: 20,
                        ),
                        label: Text(allVisibleSelected ? 'Снять все' : 'Выбрать показанные'),
                      ),
                      Text(
                        'Выбрано: ${selectedItems.length}',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade500, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  if (filtered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36),
                      child: Center(
                        child: Text(
                          'В этой категории ничего не найдено',
                          style: TextStyle(color: Colors.grey.shade500),
                        ),
                      ),
                    )
                  else
                    ...filtered.map((item) {
                      final checked = _selectedCleanupPaths.contains(item.path);
                      final pal = _colorForItem(item);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF161B26) : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: checked ? const Color(0xFFE11D48) : Colors.grey.withAlpha(35),
                            width: checked ? 1.8 : 1,
                          ),
                        ),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          onTap: () {
                            setState(() {
                              if (checked) {
                                _selectedCleanupPaths.remove(item.path);
                              } else {
                                _selectedCleanupPaths.add(item.path);
                              }
                            });
                          },
                          leading: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: checked,
                                activeColor: const Color(0xFFE11D48),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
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
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: pal.primary.withAlpha(30),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(categoryIcon(item.category), color: pal.primary, size: 20),
                              ),
                            ],
                          ),
                          title: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE11D48).withAlpha(28),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        item.cleanupReason ?? '',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFE11D48),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    formatBytes(item.sizeBytes),
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.visibility_outlined, size: 20),
                            tooltip: 'Открыть файл',
                            onPressed: () => _openItem(item),
                          ),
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
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: selectedItems.isEmpty ? null : _showCleanupConfirmSheet,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE11D48),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      selectedItems.isEmpty
                          ? 'Выберите файлы для очистки'
                          : 'Перейти к очистке (${selectedItems.length})',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(45),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        formatBytes(selectedBytes),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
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

  Widget _cleanupFilterChip(String id, String label, bool isDark) {
    final active = _cleanupFilter == id;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        selected: active,
        onSelected: (_) => setState(() => _cleanupFilter = id),
      ),
    );
  }

  /* ==========================================================================
     ЭКРАН ПОИСКА
     ========================================================================== */

  Widget _buildSearchView(bool isDark) {
    final q = _searchQuery.toLowerCase();
    final results = _allIndexedFiles.where((item) {
      if (!item.name.toLowerCase().contains(q)) return false;
      if (_searchTypeFilter == 'all') return true;
      if (_searchTypeFilter == 'folder') return item.isDirectory;
      if (_searchTypeFilter == 'image') return item.category == FileCategory.image;
      if (_searchTypeFilter == 'video') return item.category == FileCategory.video;
      if (_searchTypeFilter == 'audio') return item.category == FileCategory.audio;
      if (_searchTypeFilter == 'doc') return item.category == FileCategory.doc;
      if (_searchTypeFilter == 'archive') {
        return item.category == FileCategory.archive || item.category == FileCategory.apk;
      }
      return true;
    }).take(100).toList();

    final filters = [
      ('all', 'Все'),
      ('folder', 'Папки'),
      ('doc', 'Документы'),
      ('image', 'Фото'),
      ('video', 'Видео'),
      ('audio', 'Аудио'),
      ('archive', 'Архивы/APK'),
    ];

    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: filters.map((f) {
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  selected: _searchTypeFilter == f.$1,
                  onSelected: (_) => setState(() => _searchTypeFilter = f.$1),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: results.isEmpty
              ? Center(
                  child: Text(
                    'По запросу «$_searchQuery» ничего не найдено',
                    style: TextStyle(color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: results.length,
                  itemBuilder: (_, i) {
                    final item = results[i];
                    final pal = _colorForItem(item);
                    final shortPath = item.parentPath.replaceFirst(_storage.rootPath, 'Память');
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF161B26) : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: ListTile(
                        onTap: () => _openItem(item),
                        leading: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            color: pal.primary.withAlpha(32),
                          ),
                          child: Icon(categoryIcon(item.category), color: pal.primary),
                        ),
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                        subtitle: Text(
                          '$shortPath • ${item.isDirectory ? 'Папка' : formatBytes(item.sizeBytes)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                        ),
                        trailing: TextButton(
                          onPressed: () => _jumpToFolder(item.parentPath),
                          child: const Text('В папку', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
