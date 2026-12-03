import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'; // For compute()
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image/image.dart' as img;

/// Top-level function for isolate - generates 80x80 thumbnail
/// Must be top-level (not inside a class) to work with compute()
Uint8List? _generateThumbnailInIsolate(Uint8List bytes) {
  try {
    final original = img.decodeImage(bytes);
    if (original == null) return null;

    // Generate small thumbnail for grid
    final thumbnail = img.copyResize(original, width: 80, height: 80);
    return Uint8List.fromList(img.encodeJpg(thumbnail, quality: 60));
  } catch (e) {
    return null;
  }
}

/// Forensic Gallery - Custom Image Picker with Thumbnails
///
/// Features:
/// - Grid view with actual image thumbnails (generated in background)
/// - Directory browser with navigation
/// - Remembers last visited directory
/// - Preview panel before selection
class ForensicGalleryWidget extends StatefulWidget {
  const ForensicGalleryWidget({super.key});

  /// Shows the gallery and returns selected file path
  static Future<String?> show(BuildContext context) async {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Dialog(
        insetPadding: EdgeInsets.all(24),
        child: ForensicGalleryWidget(),
      ),
    );
  }

  @override
  State<ForensicGalleryWidget> createState() => _ForensicGalleryWidgetState();
}

class _ForensicGalleryWidgetState extends State<ForensicGalleryWidget> {
  static const _lastDirKey = 'forensic_gallery_last_dir';
  static const _supportedExtensions = ['.jpg', '.jpeg', '.png'];

  String _currentPath = '';
  List<FileSystemEntity> _items = [];
  bool _isLoading = true;
  String? _selectedFilePath;
  Uint8List? _previewBytes;

  // Thumbnail cache - persists across directory navigation
  final Map<String, Uint8List> _thumbnailCache = {};

  @override
  void initState() {
    super.initState();
    _loadLastDirectory();
  }

  Future<void> _loadLastDirectory() async {
    final prefs = await SharedPreferences.getInstance();
    String lastDir =
        prefs.getString(_lastDirKey) ?? Platform.environment['HOME'] ?? '/home';

    // Verify directory exists
    if (!Directory(lastDir).existsSync()) {
      lastDir = Platform.environment['HOME'] ?? '/home';
    }

    _navigateToDirectory(lastDir);
  }

  Future<void> _saveLastDirectory(String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastDirKey, path);
  }

  Future<void> _navigateToDirectory(String path) async {
    setState(() {
      _isLoading = true;
      _selectedFilePath = null;
      _previewBytes = null;
    });

    try {
      final dir = Directory(path);
      if (!dir.existsSync()) {
        debugPrint('[ForensicGallery] Directory does not exist: $path');
        return;
      }

      final entities = await dir.list().toList();

      // Sort: directories first, then files, both alphabetically
      entities.sort((a, b) {
        final aIsDir = a is Directory;
        final bIsDir = b is Directory;
        if (aIsDir && !bIsDir) return -1;
        if (!aIsDir && bIsDir) return 1;
        return a.path.toLowerCase().compareTo(b.path.toLowerCase());
      });

      // Filter: only directories and supported image files
      final filtered = entities.where((e) {
        if (e is Directory) {
          // Hide hidden directories
          return !e.path.split('/').last.startsWith('.');
        }
        if (e is File) {
          final ext = e.path.toLowerCase();
          return _supportedExtensions.any((s) => ext.endsWith(s));
        }
        return false;
      }).toList();

      setState(() {
        _currentPath = path;
        _items = filtered;
        _isLoading = false;
      });

      await _saveLastDirectory(path);
    } catch (e) {
      debugPrint('[ForensicGallery] Error loading directory: $e');
      setState(() => _isLoading = false);
    }
  }

  /// Generate thumbnail using background isolate to prevent UI freezes
  Future<Uint8List?> _generateThumbnail(String path) async {
    // Return cached thumbnail immediately if available
    if (_thumbnailCache.containsKey(path)) {
      return _thumbnailCache[path];
    }

    try {
      final file = File(path);
      final bytes = await file.readAsBytes();

      // Use compute() to run thumbnail generation in background isolate
      // This prevents UI freezes when loading many images
      final thumbnail = await compute(_generateThumbnailInIsolate, bytes);

      if (thumbnail != null) {
        _thumbnailCache[path] = thumbnail;
      }
      return thumbnail;
    } catch (e) {
      debugPrint('[ForensicGallery] Thumbnail error: $e');
      return null;
    }
  }

  Future<void> _loadPreview(String path) async {
    setState(() {
      _selectedFilePath = path;
      _previewBytes = null;
    });

    try {
      final bytes = await File(path).readAsBytes();
      setState(() => _previewBytes = bytes);
    } catch (e) {
      debugPrint('[ForensicGallery] Preview error: $e');
    }
  }

  void _goToParent() {
    final parent = Directory(_currentPath).parent.path;
    if (parent.isNotEmpty && parent != _currentPath) {
      _navigateToDirectory(parent);
    }
  }

  void _selectAndClose() async {
    if (_selectedFilePath != null) {
      // Save directory so next open starts here
      await _saveLastDirectory(_currentPath);
      if (mounted) Navigator.of(context).pop(_selectedFilePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: MediaQuery.of(context).size.width * 0.85,
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: const Color(0xFF0D1117),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.cyan.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          _buildHeader(),
          _buildBreadcrumb(),
          Expanded(
            child: Row(
              children: [
                // Grid View
                Expanded(flex: 2, child: _buildGridView()),
                // Preview Panel
                Expanded(flex: 1, child: _buildPreviewPanel()),
              ],
            ),
          ),
          _buildFooter(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Color(0xFF161B22),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        children: [
          const Icon(Icons.photo_library, color: Colors.cyan, size: 24),
          const SizedBox(width: 12),
          const Text(
            'Forensic Gallery',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white54),
            onPressed: () => Navigator.of(context).pop(null),
            tooltip: 'Cancel',
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumb() {
    final parts = _currentPath.split('/').where((p) => p.isNotEmpty).toList();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: const Color(0xFF161B22).withOpacity(0.5),
      child: Row(
        children: [
          // Home button
          InkWell(
            onTap: () =>
                _navigateToDirectory(Platform.environment['HOME'] ?? '/home'),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Icon(Icons.home, color: Colors.cyan, size: 18),
            ),
          ),
          // Parent button
          InkWell(
            onTap: _goToParent,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Icon(Icons.arrow_upward, color: Colors.white54, size: 18),
            ),
          ),
          const SizedBox(width: 8),
          // Path breadcrumbs
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  const Text('/', style: TextStyle(color: Colors.white54)),
                  for (int i = 0; i < parts.length; i++) ...[
                    InkWell(
                      onTap: () {
                        final path = '/${parts.sublist(0, i + 1).join('/')}';
                        _navigateToDirectory(path);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 4),
                        child: Text(
                          parts[i],
                          style: TextStyle(
                            color: i == parts.length - 1
                                ? Colors.cyan
                                : Colors.white70,
                            fontWeight: i == parts.length - 1
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    ),
                    if (i < parts.length - 1)
                      const Text(' / ',
                          style: TextStyle(color: Colors.white38)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGridView() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: Colors.cyan));
    }

    if (_items.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.folder_open, color: Colors.white24, size: 48),
            SizedBox(height: 12),
            Text('No images in this directory',
                style: TextStyle(color: Colors.white38)),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 120,
          childAspectRatio: 0.85,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: _items.length,
        itemBuilder: (context, index) {
          final entity = _items[index];
          final name = entity.path.split('/').last;
          final isDirectory = entity is Directory;
          final isSelected = entity.path == _selectedFilePath;

          return GestureDetector(
            onTap: () {
              if (isDirectory) {
                _navigateToDirectory(entity.path);
              } else {
                _loadPreview(entity.path);
              }
            },
            onDoubleTap: () {
              if (isDirectory) {
                _navigateToDirectory(entity.path);
              } else {
                setState(() => _selectedFilePath = entity.path);
                _selectAndClose();
              }
            },
            child: Container(
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.cyan.withOpacity(0.2)
                    : Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isSelected ? Colors.cyan : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(6)),
                      child: isDirectory
                          ? const Icon(Icons.folder,
                              color: Colors.amber, size: 48)
                          : _buildThumbnail(entity.path),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isSelected ? Colors.cyan : Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildThumbnail(String path) {
    // Check cache first for instant display
    if (_thumbnailCache.containsKey(path)) {
      return Image.memory(
        _thumbnailCache[path]!,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
      );
    }

    return FutureBuilder<Uint8List?>(
      future: _generateThumbnail(path),
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          return Image.memory(
            snapshot.data!,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          );
        }
        // Show loading shimmer placeholder
        return Container(
          color: Colors.black26,
          child: const Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.cyan,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPreviewPanel() {
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.preview, color: Colors.cyan, size: 16),
              SizedBox(width: 6),
              Text('Preview',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _previewBytes != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(_previewBytes!, fit: BoxFit.contain),
                  )
                : Container(
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.touch_app,
                              color: Colors.white24, size: 32),
                          SizedBox(height: 8),
                          Text('Click an image\nto preview',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Colors.white38, fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
          ),
          if (_selectedFilePath != null) ...[
            const SizedBox(height: 8),
            Text(
              _selectedFilePath!.split('/').last,
              style: const TextStyle(color: Colors.cyan, fontSize: 11),
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Color(0xFF161B22),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(null),
            child:
                const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: _selectedFilePath != null ? _selectAndClose : null,
            icon: const Icon(Icons.check, size: 18),
            label: const Text('Select'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyan.withOpacity(0.2),
              foregroundColor: Colors.cyan,
              disabledBackgroundColor: Colors.white10,
              disabledForegroundColor: Colors.white24,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }
}
