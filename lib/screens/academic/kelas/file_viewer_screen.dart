import 'dart:convert';
import 'dart:io' show File, Directory, Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../../providers/token_store.dart' as store;
import '../../../services/academic_api_service.dart';

/// Kategori berkas yang didukung oleh [FileViewerScreen].
enum ViewerFileCategory {
  image,
  svg,
  pdf,
  office,
  video,
  audio,
  text,
  archive,
  other,
}

String _extOf(String fileName) {
  final clean = fileName.split('?').first.split('#').first.trim();
  final idx = clean.lastIndexOf('.');
  if (idx < 0 || idx == clean.length - 1) return '';
  return clean.substring(idx + 1).toLowerCase();
}

/// Mendeteksi kategori berkas berdasarkan ekstensi nama file.
ViewerFileCategory detectFileCategory(String fileName) {
  final ext = _extOf(fileName);
  if (['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'].contains(ext)) {
    return ViewerFileCategory.image;
  }
  if (ext == 'svg') return ViewerFileCategory.svg;
  if (ext == 'pdf') return ViewerFileCategory.pdf;
  if (['ppt', 'pptx', 'doc', 'docx', 'xls', 'xlsx', 'odp', 'ods', 'odt', 'rtf']
      .contains(ext)) {
    return ViewerFileCategory.office;
  }
  if (['mp4', 'mov', 'mkv', 'avi', 'webm', 'm4v', '3gp'].contains(ext)) {
    return ViewerFileCategory.video;
  }
  if (['mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac'].contains(ext)) {
    return ViewerFileCategory.audio;
  }
  if ([
    'txt',
    'sql',
    'json',
    'py',
    'js',
    'ts',
    'dart',
    'html',
    'htm',
    'css',
    'csv',
    'md',
    'xml',
    'yaml',
    'yml',
    'log',
  ].contains(ext)) {
    return ViewerFileCategory.text;
  }
  if (['zip', 'rar', '7z', 'tar', 'gz'].contains(ext)) {
    return ViewerFileCategory.archive;
  }
  return ViewerFileCategory.other;
}

/// Mengembalikan MIME type sesuai ekstensi berkas.
String mimeTypeForFile(String fileName) {
  switch (_extOf(fileName)) {
    case 'pdf':
      return 'application/pdf';
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'webp':
      return 'image/webp';
    case 'gif':
      return 'image/gif';
    case 'bmp':
      return 'image/bmp';
    case 'svg':
      return 'image/svg+xml';
    case 'ppt':
      return 'application/vnd.ms-powerpoint';
    case 'pptx':
      return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
    case 'doc':
      return 'application/msword';
    case 'docx':
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    case 'xls':
      return 'application/vnd.ms-excel';
    case 'xlsx':
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    case 'rtf':
      return 'application/rtf';
    case 'mp4':
    case 'm4v':
      return 'video/mp4';
    case 'mov':
      return 'video/quicktime';
    case 'webm':
      return 'video/webm';
    case 'mkv':
      return 'video/x-matroska';
    case 'avi':
      return 'video/x-msvideo';
    case '3gp':
      return 'video/3gpp';
    case 'mp3':
      return 'audio/mpeg';
    case 'wav':
      return 'audio/wav';
    case 'm4a':
      return 'audio/mp4';
    case 'aac':
      return 'audio/aac';
    case 'ogg':
      return 'audio/ogg';
    case 'flac':
      return 'audio/flac';
    case 'json':
      return 'application/json';
    case 'csv':
      return 'text/csv';
    case 'html':
    case 'htm':
      return 'text/html';
    case 'txt':
    case 'md':
    case 'log':
    case 'sql':
    case 'py':
    case 'js':
    case 'ts':
    case 'dart':
    case 'css':
    case 'xml':
    case 'yaml':
    case 'yml':
      return 'text/plain';
    case 'zip':
      return 'application/zip';
    case 'rar':
      return 'application/vnd.rar';
    case '7z':
      return 'application/x-7z-compressed';
    default:
      return 'application/octet-stream';
  }
}

/// Membersihkan nama file agar aman disimpan ke direktori sementara perangkat.
String sanitizeViewerFileName(String fileName) {
  final trimmed = fileName.trim();
  if (trimmed.isEmpty) return 'berkas_tugas';
  return trimmed.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
}

/// Memvalidasi apakah bytes respons benar-benar file valid (bukan HTML error 200).
bool isValidFileBytes(String fileName, Uint8List data) {
  if (data.isEmpty) return false;
  final cat = detectFileCategory(fileName);
  if (cat == ViewerFileCategory.pdf) {
    return String.fromCharCodes(data.take(1024)).contains('%PDF-');
  }
  if (cat != ViewerFileCategory.text && cat != ViewerFileCategory.svg) {
    final head = String.fromCharCodes(data.take(256)).trimLeft().toLowerCase();
    if (head.startsWith('<!doctype html') || head.startsWith('<html')) {
      return false;
    }
  }
  return true;
}

/// Membentuk URL embed untuk dokumen Office (Office Online atau Google Docs Viewer).
String? buildOfficeEmbedUrl(
  String? publicUrl, {
  bool useGoogleFallback = false,
}) {
  if (publicUrl == null || !publicUrl.startsWith('https://')) return null;
  if (publicUrl.contains('localhost') ||
      publicUrl.contains('127.0.0.1') ||
      publicUrl.contains('10.0.2.2')) {
    return null;
  }
  final encoded = Uri.encodeComponent(publicUrl);
  return useGoogleFallback
      ? 'https://docs.google.com/gview?embedded=true&url=$encoded'
      : 'https://view.officeapps.live.com/op/embed.aspx?src=$encoded';
}

/// Halaman penampil file (berkas dosen & mahasiswa) untuk seluruh format umum:
/// - Gambar  -> InteractiveViewer (bytes atau URL langsung)
/// - SVG     -> HTML preview di WebView / buka eksternal
/// - PDF     -> pdfx (Android, iOS, Windows, macOS, Web) dengan fallback WebView / eksternal
/// - Office  -> WebView Office Online / Google Docs Viewer (URL publik) atau buka aplikasi perangkat (lokal)
/// - Video   -> Pemutar HTML5 in-app (stream / web) + buka aplikasi pemutar perangkat
/// - Audio   -> Pemutar audio HTML5 in-app + buka aplikasi pemutar perangkat
/// - Teks    -> SelectableText monospace
/// - Lainnya -> Info berkas + buka dengan aplikasi perangkat / unduh
class FileViewerScreen extends StatefulWidget {
  final String title;
  final String? fileUrl;
  final String? localFilePath;
  final Uint8List? fileBytes;
  final String? taskId;
  final String? submissionId;

  const FileViewerScreen({
    super.key,
    required this.title,
    this.fileUrl,
    this.localFilePath,
    this.fileBytes,
    this.taskId,
    this.submissionId,
  });

  @override
  State<FileViewerScreen> createState() => _FileViewerScreenState();
}

class _FileViewerScreenState extends State<FileViewerScreen> {
  static const _backendBase = 'https://eduinsight-backend.vercel.app';
  static const _timeout = Duration(seconds: 25);
  static const int _maxInlineWebMediaBytes = 15 * 1024 * 1024;

  bool _isLoading = true;
  bool _isOpeningExternal = false;
  bool _useGoogleOfficeFallback = false;
  Uint8List? _bytes;
  int? _localFileSizeBytes;
  String? _textContent;
  PdfControllerPinch? _pdfController;
  WebViewController? _webController;
  String? _loadedWebTarget;

  /// URL absolut untuk dibuka di pemutar atau aplikasi perangkat.
  String? _externalUrl;

  /// Log percobaan pemuatan (ditampilkan saat gagal).
  final List<String> _attempts = [];

  ViewerFileCategory get _category => detectFileCategory(widget.title);

  bool get _supportsWebView =>
      kIsWeb || (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  @override
  void dispose() {
    _pdfController?.dispose();
    super.dispose();
  }

  bool get _hasRemoteUrl {
    final u = widget.fileUrl;
    return u != null && (u.startsWith('http://') || u.startsWith('https://'));
  }

  bool get _hasLocalPath =>
      widget.localFilePath != null && widget.localFilePath!.isNotEmpty;

  /// URL publik (https, bukan localhost) yang bisa dibaca Office Online / Google Viewer.
  String? get _publicUrl {
    final u = _externalUrl;
    if (u == null || !u.startsWith('https://')) return null;
    if (u.contains('localhost') ||
        u.contains('127.0.0.1') ||
        u.contains('10.0.2.2')) {
      return null;
    }
    return u;
  }

  bool _isBackendUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('eduinsight-backend.vercel.app') ||
        lower.contains('localhost') ||
        lower.contains('127.0.0.1') ||
        lower.contains('10.0.2.2');
  }

  void _setBytes(Uint8List data) {
    _bytes = data;
    _localFileSizeBytes = data.length;
    if (_category == ViewerFileCategory.text) {
      _textContent = utf8.decode(data, allowMalformed: true);
    }
  }

  // ───────────────────────── Pemuatan ─────────────────────────

  Future<void> _loadFile() async {
    setState(() {
      _isLoading = true;
      _bytes = null;
      _localFileSizeBytes = null;
      _textContent = null;
      _attempts.clear();
    });
    _pdfController?.dispose();
    _pdfController = null;
    _webController = null;
    _loadedWebTarget = null;

    debugPrint('VIEWER INIT: title=${widget.title}, url=${widget.fileUrl}, '
        'local=${widget.localFilePath}, bytes=${widget.fileBytes?.length}, web=$kIsWeb');

    final activeOrigin = await AcademicApiService.getActiveOrigin();
    final raw = widget.fileUrl?.trim();
    if (_hasRemoteUrl) {
      _externalUrl = raw;
    } else if (raw != null && raw.isNotEmpty) {
      final clean = raw.startsWith('/') ? raw.substring(1) : raw;
      _externalUrl = '$activeOrigin/$clean';
    } else if (widget.taskId != null && widget.taskId!.isNotEmpty) {
      _externalUrl = '$activeOrigin/api/tugas/${widget.taskId}/lampiran';
    } else if (widget.submissionId != null && widget.submissionId!.isNotEmpty) {
      _externalUrl = '$activeOrigin/api/pengumpulan-tugas/${widget.submissionId}/file';
    }

    try {
      final hasLocal =
          (widget.fileBytes != null && widget.fileBytes!.isNotEmpty) ||
              _hasLocalPath;

      // 0. Fast-path streaming/embed tanpa unduh seluruh berkas ke RAM
      if (!hasLocal && _supportsWebView) {
        if (_category == ViewerFileCategory.office && _publicUrl != null) {
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        if ((_category == ViewerFileCategory.video ||
                _category == ViewerFileCategory.audio) &&
            _externalUrl != null) {
          if (mounted) setState(() => _isLoading = false);
          return;
        }
      }

      // 1. Bytes dari memori
      if (widget.fileBytes != null && widget.fileBytes!.isNotEmpty) {
        _setBytes(widget.fileBytes!);
        if (mounted) setState(() => _isLoading = false);
        return;
      }
      _attempts.add('Memori: tidak ada bytes');

      // 2. Path lokal (non-web)
      if (_hasLocalPath && !kIsWeb) {
        final file = File(widget.localFilePath!);
        if (await file.exists()) {
          final size = await file.length();
          _localFileSizeBytes = size;
          // Untuk video/audio lokal di perangkat, hindari memuat file besar ke RAM
          if (_category == ViewerFileCategory.video ||
              _category == ViewerFileCategory.audio) {
            if (mounted) setState(() => _isLoading = false);
            return;
          }
          _setBytes(await file.readAsBytes());
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        _attempts.add('Path lokal tidak ditemukan: ${widget.localFilePath}');
      } else {
        _attempts.add('Path lokal: tidak ada${kIsWeb ? ' (web)' : ''}');
      }

      // 3. Folder backend lokal (desktop, debug)
      if (!kIsWeb && kDebugMode && !_hasRemoteUrl) {
        final dirs = [
          'C:/EduInsight/be/uploads/tugas',
          'C:/EduInsight/eduinsight-backend/uploads/tugas',
          '../be/uploads/tugas',
          'uploads/tugas',
        ];
        final target =
            widget.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
        for (final d in dirs) {
          final dir = Directory(d);
          if (await dir.exists()) {
            for (final f in await dir.list().toList()) {
              if (f is File) {
                final base = f.uri.pathSegments.last
                    .toLowerCase()
                    .replaceAll(RegExp(r'[^a-z0-9]'), '');
                if (base.contains(target) || target.contains(base)) {
                  _setBytes(await f.readAsBytes());
                  if (mounted) setState(() => _isLoading = false);
                  return;
                }
              }
            }
          }
        }
      }

      // 4. HTTP
      final candidates = <String>[];
      void addCandidate(String url) {
        if (!candidates.contains(url)) candidates.add(url);
      }

      if (raw != null && raw.isNotEmpty) {
        if (_hasRemoteUrl) {
          addCandidate(raw);
        } else {
          final clean = raw.startsWith('/') ? raw.substring(1) : raw;
          addCandidate('$activeOrigin/$clean');
          addCandidate('$_backendBase/$clean');
          if (kDebugMode) {
            for (final b in [
              'http://localhost:5001',
              'http://localhost:3000',
              'http://127.0.0.1:3000',
              if (!kIsWeb) 'http://10.0.2.2:3000',
            ]) {
              addCandidate('$b/$clean');
            }
          }
        }
      } else {
        _attempts.add('fileUrl kosong/null (mencoba endpoint lampiran server)');
      }

      // Tambahkan proxy endpoint backend untuk lampiran dosen & pengumpulan mahasiswa
      if (widget.taskId != null && widget.taskId!.isNotEmpty) {
        addCandidate('$activeOrigin/api/tugas/${widget.taskId}/lampiran');
        addCandidate('$_backendBase/api/tugas/${widget.taskId}/lampiran');
      }
      if (widget.submissionId != null && widget.submissionId!.isNotEmpty) {
        addCandidate('$activeOrigin/api/pengumpulan-tugas/${widget.submissionId}/file');
        addCandidate('$_backendBase/api/pengumpulan-tugas/${widget.submissionId}/file');
      }

      final enc = Uri.encodeComponent(widget.title);
      final bases = <String>[
        activeOrigin,
        if (activeOrigin != _backendBase) _backendBase,
        if (kDebugMode) ...[
          'http://localhost:5001',
          'http://localhost:3000',
        ],
      ];
      for (final b in bases) {
        addCandidate('$b/api/tugas/lampiran/$enc');
        addCandidate('$b/uploads/tugas/$enc');
      }

      final token = await store.getToken();

      for (final url in candidates) {
        try {
          final headers = <String, String>{
            if (token != null && token.isNotEmpty && _isBackendUrl(url))
              'Authorization': 'Bearer $token',
          };

          // Untuk video/audio tanpa fileUrl eksplisit, cukup cek ketersediaan via HEAD
          if ((_category == ViewerFileCategory.video ||
                  _category == ViewerFileCategory.audio) &&
              _supportsWebView) {
            final headRes =
                await http.head(Uri.parse(url), headers: headers).timeout(_timeout);
            if (headRes.statusCode >= 200 && headRes.statusCode < 400) {
              _externalUrl = url;
              if (mounted) setState(() => _isLoading = false);
              return;
            }
          }

          final res =
              await http.get(Uri.parse(url), headers: headers).timeout(_timeout);
          debugPrint('VIEWER: $url -> ${res.statusCode} (${res.bodyBytes.length} B)');
          if (res.statusCode == 200 &&
              isValidFileBytes(widget.title, res.bodyBytes)) {
            _externalUrl = url;
            _setBytes(res.bodyBytes);
            if (mounted) setState(() => _isLoading = false);
            return;
          }
          _attempts.add(res.statusCode == 200
              ? '$url -> 200 tapi isinya bukan berkas valid'
              : '$url -> ${res.statusCode}');
        } catch (e) {
          debugPrint('VIEWER ERROR: $url -> $e');
          if (e is http.ClientException) {
            _attempts
                .add('$url -> gagal${kIsWeb ? ' (kemungkinan CORS)' : ''}');
          } else if (e.toString().contains('TimeoutException')) {
            _attempts.add(
                '$url -> timeout ${_timeout.inSeconds} dtk (server tidak merespons)');
          } else {
            _attempts.add('$url -> gagal: ${e.runtimeType}');
          }
        }
      }

      // 5. Fallback JSON base64 preview (kebal CORS / intercept download manager)
      final previewCandidates = <String>[
        if (widget.taskId != null && widget.taskId!.isNotEmpty) ...[
          '$activeOrigin/api/tugas/${widget.taskId}/lampiran/preview',
          if (activeOrigin != _backendBase)
            '$_backendBase/api/tugas/${widget.taskId}/lampiran/preview',
        ],
        if (widget.submissionId != null && widget.submissionId!.isNotEmpty) ...[
          '$activeOrigin/api/pengumpulan-tugas/${widget.submissionId}/preview',
          if (activeOrigin != _backendBase)
            '$_backendBase/api/pengumpulan-tugas/${widget.submissionId}/preview',
        ],
      ];

      for (final pUrl in previewCandidates) {
        try {
          final headers = <String, String>{
            if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          };
          final res =
              await http.get(Uri.parse(pUrl), headers: headers).timeout(_timeout);
          if (res.statusCode == 200) {
            final decoded = jsonDecode(res.body);
            final data = decoded is Map ? decoded['data'] : null;
            final b64 = data is Map ? data['base64']?.toString() : null;
            if (b64 != null && b64.isNotEmpty) {
              final bytes = Uint8List.fromList(base64Decode(b64));
              if (isValidFileBytes(widget.title, bytes)) {
                _setBytes(bytes);
                if (mounted) setState(() => _isLoading = false);
                return;
              }
            }
          }
          _attempts.add('$pUrl -> ${res.statusCode}');
        } catch (e) {
          _attempts.add('$pUrl -> gagal: ${e.runtimeType}');
        }
      }
    } catch (e) {
      debugPrint('VIEWER FATAL: $e');
      _attempts.add('Error tak terduga: $e');
    }

    if (mounted) setState(() => _isLoading = false);
  }

  // ───────────────────────── Buka eksternal ─────────────────────────

  Future<void> _openExternally() async {
    if (_isOpeningExternal) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isOpeningExternal = true);

    try {
      if (!kIsWeb) {
        String? path = widget.localFilePath;
        if ((path == null || path.isEmpty || !File(path).existsSync()) &&
            _bytes != null) {
          final dir = await getTemporaryDirectory();
          final safeName = sanitizeViewerFileName(widget.title);
          final f = File('${dir.path}/$safeName');
          await f.writeAsBytes(_bytes!);
          path = f.path;
        }

        // Untuk berkas non-streaming (mis. PPT/DOC/XLS/ZIP) dari URL remote,
        // unduh ke file sementara agar langsung terbuka di aplikasi HP (WPS/PowerPoint/ZArchiver)
        if ((path == null || path.isEmpty) &&
            _externalUrl != null &&
            _category != ViewerFileCategory.video &&
            _category != ViewerFileCategory.audio) {
          try {
            final token = await store.getToken();
            final headers = <String, String>{
              if (token != null &&
                  token.isNotEmpty &&
                  _isBackendUrl(_externalUrl!))
                'Authorization': 'Bearer $token',
            };
            final res = await http
                .get(Uri.parse(_externalUrl!), headers: headers)
                .timeout(_timeout);
            if (res.statusCode == 200 &&
                isValidFileBytes(widget.title, res.bodyBytes)) {
              final dir = await getTemporaryDirectory();
              final safeName = sanitizeViewerFileName(widget.title);
              final f = File('${dir.path}/$safeName');
              await f.writeAsBytes(res.bodyBytes);
              _bytes = res.bodyBytes;
              _localFileSizeBytes = res.bodyBytes.length;
              path = f.path;
            }
          } catch (_) {}
        }

        if (path != null && path.isNotEmpty) {
          final result = await OpenFilex.open(path);
          if (result.type == ResultType.done) return;

          if (_externalUrl != null) {
            final ok = await launchUrl(
              Uri.parse(_externalUrl!),
              mode: LaunchMode.externalApplication,
            );
            if (ok) return;
          }

          if (mounted) {
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  result.type == ResultType.noAppToOpen
                      ? 'Tidak ada aplikasi di perangkat yang mendukung format berkas ini.'
                      : 'Gagal membuka berkas: ${result.message}',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          return;
        }
      }

      if (_externalUrl != null) {
        final ok = await launchUrl(
          Uri.parse(_externalUrl!),
          mode: LaunchMode.externalApplication,
        );
        if (ok) return;
      }

      if (kIsWeb && _bytes != null) {
        final dataUri = Uri.dataFromBytes(
          _bytes!,
          mimeType: mimeTypeForFile(widget.title),
        );
        final ok = await launchUrl(
          dataUri,
          mode: LaunchMode.externalApplication,
        );
        if (ok) return;
      }

      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Berkas belum tersedia untuk dibuka.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isOpeningExternal = false);
    }
  }

  // ───────────────────────── UI ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF131720) : const Color(0xFFF1F5F9);
    final cardBg = isDark ? const Color(0xFF1E2430) : Colors.white;
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E2B52),
        elevation: 0,
        leading: IconButton(
          tooltip: 'Kembali ke Detail Tugas',
          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (!kIsWeb && (_externalUrl != null || _bytes != null || _hasLocalPath))
            IconButton(
              tooltip: 'Buka dengan aplikasi HP',
              icon: _isOpeningExternal
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.open_in_new_rounded, color: Colors.white),
              onPressed: _isOpeningExternal ? null : _openExternally,
            ),
        ],
      ),
      body: SafeArea(child: _buildContent(isDark, cardBg, titleColor)),
    );
  }

  Widget _buildContent(bool isDark, Color cardBg, Color titleColor) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: Color(0xFF2563EB)),
            const SizedBox(height: 16),
            Text(
              'Membuka berkas...',
              style: TextStyle(
                color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF64748B),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    switch (_category) {
      case ViewerFileCategory.image:
        if (_bytes != null) {
          return SizedBox.expand(
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 5.0,
              boundaryMargin: const EdgeInsets.all(double.infinity),
              child: Center(
                child: Image.memory(
                  _bytes!,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      const Icon(Icons.broken_image, size: 64, color: Colors.grey),
                ),
              ),
            ),
          );
        }
        if (_externalUrl != null) {
          return SizedBox.expand(
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 5.0,
              boundaryMargin: const EdgeInsets.all(double.infinity),
              child: Center(
                child: Image.network(
                  _externalUrl!,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      const Icon(Icons.broken_image, size: 64, color: Colors.grey),
                ),
              ),
            ),
          );
        }
        return _buildGeneralDocumentViewer(isDark, cardBg, titleColor);

      case ViewerFileCategory.svg:
        return _buildSvgViewer(isDark, cardBg, titleColor);

      case ViewerFileCategory.video:
        return _buildVideoViewer(isDark, cardBg, titleColor);

      case ViewerFileCategory.audio:
        return _buildAudioViewer(isDark, cardBg, titleColor);

      case ViewerFileCategory.office:
        return _buildOfficeViewer(isDark, cardBg, titleColor);

      case ViewerFileCategory.pdf:
        return _buildPdfDocumentViewer(isDark, cardBg, titleColor);

      case ViewerFileCategory.text:
        if (_textContent != null) {
          return Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                _textContent!,
                style: TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  color: isDark
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF1E293B),
                  height: 1.5,
                ),
              ),
            ),
          );
        }
        return _buildGeneralDocumentViewer(isDark, cardBg, titleColor);

      case ViewerFileCategory.archive:
      case ViewerFileCategory.other:
        return _buildGeneralDocumentViewer(isDark, cardBg, titleColor);
    }
  }

  /// URL yang ditampilkan lewat WebView (iframe di web), tanpa perlu mengunduh bytes.
  /// - Office : Office Online (dengan opsi fallback Google Docs Viewer)
  /// - PDF    : web -> URL langsung (viewer PDF bawaan browser)
  ///            mobile -> Google Docs viewer (WebView Android tidak bisa render PDF)
  String? get _embedUrl {
    final pub = _publicUrl;
    if (pub == null) return null;
    if (_category == ViewerFileCategory.office) {
      return buildOfficeEmbedUrl(
        pub,
        useGoogleFallback: _useGoogleOfficeFallback,
      );
    }
    if (_category == ViewerFileCategory.pdf) {
      return kIsWeb
          ? pub
          : 'https://docs.google.com/gview?embedded=true&url=${Uri.encodeComponent(pub)}';
    }
    return null;
  }

  Widget _buildWebEmbed(
    String url, {
    List<Widget> extraActions = const [],
  }) {
    if (_webController == null || _loadedWebTarget != url) {
      _loadedWebTarget = url;
      final controller = WebViewController();
      if (!kIsWeb) {
        controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      }
      controller.loadRequest(Uri.parse(url));
      _webController = controller;
    }

    final bool showActionBar = !kIsWeb || extraActions.isNotEmpty;

    return Column(
      children: [
        Expanded(child: WebViewWidget(controller: _webController!)),
        if (showActionBar)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ...extraActions,
                if (!kIsWeb && extraActions.isNotEmpty) const SizedBox(width: 8),
                if (!kIsWeb)
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _isOpeningExternal ? null : _openExternally,
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text(
                        'Buka dengan aplikasi HP',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  String _htmlEscapeAttr(String value) {
    return const HtmlEscape(HtmlEscapeMode.attribute).convert(value);
  }

  String _htmlEscapeText(String value) {
    return const HtmlEscape().convert(value);
  }

  Widget _buildSvgViewer(bool isDark, Color cardBg, Color titleColor) {
    final String? src = _externalUrl ??
        (_bytes != null && _bytes!.length <= _maxInlineWebMediaBytes
            ? 'data:image/svg+xml;base64,${base64Encode(_bytes!)}'
            : null);

    if (src != null && _supportsWebView) {
      final html = '''
<!DOCTYPE html>
<html>
<head><meta name="viewport" content="width=device-width, initial-scale=1.0"></head>
<body style="margin:0;background:${isDark ? '#131720' : '#f1f5f9'};display:flex;align-items:center;justify-content:center;min-height:100vh;">
  <img src="${_htmlEscapeAttr(src)}" style="max-width:96vw;max-height:90vh;object-fit:contain;" />
</body>
</html>
''';
      final dataUrl =
          Uri.dataFromString(html, mimeType: 'text/html', encoding: utf8)
              .toString();
      return _buildWebEmbed(dataUrl);
    }

    return _buildGeneralDocumentViewer(isDark, cardBg, titleColor);
  }

  Widget _buildVideoViewer(bool isDark, Color cardBg, Color titleColor) {
    final String? mediaSrc = _externalUrl ??
        (kIsWeb && _bytes != null && _bytes!.length <= _maxInlineWebMediaBytes
            ? 'data:${mimeTypeForFile(widget.title)};base64,${base64Encode(_bytes!)}'
            : null);

    if (mediaSrc != null && _supportsWebView) {
      final html = '''
<!DOCTYPE html>
<html>
<head><meta name="viewport" content="width=device-width, initial-scale=1.0"></head>
<body style="margin:0;background:#000;display:flex;align-items:center;justify-content:center;height:100vh;">
  <video controls playsinline preload="metadata" style="width:100%;height:100%;max-height:100vh;object-fit:contain;background:#000;" src="${_htmlEscapeAttr(mediaSrc)}"></video>
</body>
</html>
''';
      final dataUrl =
          Uri.dataFromString(html, mimeType: 'text/html', encoding: utf8)
              .toString();
      return _buildWebEmbed(dataUrl);
    }

    return _buildGeneralDocumentViewer(
      isDark,
      cardBg,
      titleColor,
      customSubtitle:
          'Video siap diputar menggunakan pemutar media di perangkat Anda.',
      customOpenLabel:
          kIsWeb ? 'Unduh / Putar Video' : 'Putar dengan Aplikasi Pemutar',
    );
  }

  Widget _buildAudioViewer(bool isDark, Color cardBg, Color titleColor) {
    final String? mediaSrc = _externalUrl ??
        (kIsWeb && _bytes != null && _bytes!.length <= _maxInlineWebMediaBytes
            ? 'data:${mimeTypeForFile(widget.title)};base64,${base64Encode(_bytes!)}'
            : null);

    if (mediaSrc != null && _supportsWebView) {
      final html = '''
<!DOCTYPE html>
<html>
<head><meta name="viewport" content="width=device-width, initial-scale=1.0"></head>
<body style="margin:0;background:${isDark ? '#131720' : '#f1f5f9'};color:${isDark ? '#fff' : '#0f172a'};font-family:sans-serif;display:flex;flex-direction:column;align-items:center;justify-content:center;height:100vh;padding:24px;box-sizing:border-box;">
  <div style="font-size:15px;font-weight:700;margin-bottom:16px;text-align:center;word-break:break-word;">${_htmlEscapeText(widget.title)}</div>
  <audio controls autoplay preload="metadata" style="width:100%;max-width:460px;" src="${_htmlEscapeAttr(mediaSrc)}"></audio>
</body>
</html>
''';
      final dataUrl =
          Uri.dataFromString(html, mimeType: 'text/html', encoding: utf8)
              .toString();
      return _buildWebEmbed(dataUrl);
    }

    return _buildGeneralDocumentViewer(
      isDark,
      cardBg,
      titleColor,
      customSubtitle:
          'Rekaman audio siap diputar menggunakan pemutar musik di perangkat Anda.',
      customOpenLabel:
          kIsWeb ? 'Unduh / Putar Audio' : 'Putar dengan Aplikasi Pemutar',
    );
  }

  /// Office (PPT/DOC/XLS): WebView Office Online / Google Docs untuk URL publik,
  /// atau kartu pratinjau + buka aplikasi perangkat untuk berkas lokal.
  Widget _buildOfficeViewer(bool isDark, Color cardBg, Color titleColor) {
    final url = _embedUrl;
    if (url != null && _supportsWebView) {
      return _buildWebEmbed(
        url,
        extraActions: [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF2563EB),
              side: const BorderSide(color: Color(0xFF2563EB)),
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              setState(() {
                _useGoogleOfficeFallback = !_useGoogleOfficeFallback;
              });
            },
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: Text(
              _useGoogleOfficeFallback ? 'Office Viewer' : 'Google Viewer',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      );
    }
    return _buildGeneralDocumentViewer(
      isDark,
      cardBg,
      titleColor,
      customSubtitle:
          'Dokumen presentasi / Office siap dibuka menggunakan aplikasi perangkat (PowerPoint, WPS Office, Google Slides, atau Docs).',
      customOpenLabel: kIsWeb
          ? 'Unduh / Buka Berkas'
          : 'Buka dengan Aplikasi Perangkat',
    );
  }

  /// PDF: pdfx jika bytes berhasil diunduh, kalau gagal jatuh ke WebView / kartu umum.
  Widget _buildPdfDocumentViewer(bool isDark, Color cardBg, Color titleColor) {
    if (_bytes == null) {
      final url = _embedUrl;
      if (url != null && _supportsWebView) return _buildWebEmbed(url);
      return _buildGeneralDocumentViewer(isDark, cardBg, titleColor);
    }

    _pdfController ??= PdfControllerPinch(
      document: PdfDocument.openData(_bytes!),
    );

    return PdfViewPinch(
      controller: _pdfController!,
      onDocumentError: (e) => debugPrint('PDF error: $e'),
      builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
        options: const DefaultBuilderOptions(),
        documentLoaderBuilder: (_) =>
            const Center(child: CircularProgressIndicator()),
        pageLoaderBuilder: (_) =>
            const Center(child: CircularProgressIndicator()),
        errorBuilder: (_, error) => _buildGeneralDocumentViewer(
          isDark,
          cardBg,
          titleColor,
          customSubtitle: 'Pratinjau PDF tidak tersedia ($error).',
        ),
      ),
    );
  }

  IconData _iconForCategory() {
    switch (_category) {
      case ViewerFileCategory.image:
      case ViewerFileCategory.svg:
        return Icons.image_rounded;
      case ViewerFileCategory.pdf:
        return Icons.picture_as_pdf_rounded;
      case ViewerFileCategory.office:
        final ext = _extOf(widget.title);
        if (ext == 'ppt' || ext == 'pptx' || ext == 'odp') {
          return Icons.slideshow_rounded;
        }
        if (ext == 'xls' || ext == 'xlsx' || ext == 'ods') {
          return Icons.table_chart_rounded;
        }
        return Icons.description_rounded;
      case ViewerFileCategory.video:
        return Icons.videocam_rounded;
      case ViewerFileCategory.audio:
        return Icons.audiotrack_rounded;
      case ViewerFileCategory.archive:
        return Icons.folder_zip_rounded;
      case ViewerFileCategory.text:
        return Icons.code_rounded;
      case ViewerFileCategory.other:
        return Icons.file_present_rounded;
    }
  }

  Color _colorForCategory() {
    switch (_category) {
      case ViewerFileCategory.image:
      case ViewerFileCategory.svg:
        return const Color(0xFF14B8A6);
      case ViewerFileCategory.pdf:
        return const Color(0xFFEF4444);
      case ViewerFileCategory.office:
        final ext = _extOf(widget.title);
        if (ext == 'ppt' || ext == 'pptx' || ext == 'odp') {
          return const Color(0xFFF59E0B);
        }
        if (ext == 'xls' || ext == 'xlsx' || ext == 'ods') {
          return const Color(0xFF10B981);
        }
        return const Color(0xFF2563EB);
      case ViewerFileCategory.video:
        return const Color(0xFF9333EA);
      case ViewerFileCategory.audio:
        return const Color(0xFF6366F1);
      case ViewerFileCategory.archive:
        return const Color(0xFF64748B);
      case ViewerFileCategory.text:
      case ViewerFileCategory.other:
        return const Color(0xFF2563EB);
    }
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }

  /// Kartu info + aksi buka eksternal, tampil bila berkas dibuka via aplikasi luar atau gagal dimuat.
  Widget _buildGeneralDocumentViewer(
    bool isDark,
    Color cardBg,
    Color titleColor, {
    String? customSubtitle,
    String? customOpenLabel,
  }) {
    final sizeBytes = _bytes?.length ?? _localFileSizeBytes;
    final loaded = sizeBytes != null || _hasLocalPath;
    final canOpen = loaded || _externalUrl != null;
    final subColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final panelBg = isDark ? const Color(0xFF171C26) : const Color(0xFFF8FAFC);
    final accentColor = _colorForCategory();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color:
                    isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(_iconForCategory(), size: 48, color: accentColor),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  loaded
                      ? (sizeBytes != null
                          ? 'Ukuran Berkas: ${_formatSize(sizeBytes)}'
                          : 'Berkas lokal siap dibuka.')
                      : (_externalUrl != null
                          ? 'Berkas siap dibuka atau diunduh.'
                          : 'Berkas tidak berhasil dimuat dari server.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: subColor),
                ),
                if (customSubtitle != null && canOpen) ...[
                  const SizedBox(height: 8),
                  Text(
                    customSubtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: subColor,
                    ),
                  ),
                ],
                if (!loaded && _externalUrl == null && _attempts.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: panelBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SelectableText(
                      'Detail:\n${_attempts.join('\n')}',
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: subColor,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (canOpen)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _isOpeningExternal
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.open_in_new_rounded, size: 18),
              label: Text(
                customOpenLabel ??
                    (kIsWeb ? 'Unduh Berkas' : 'Buka dengan aplikasi HP'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onPressed: _isOpeningExternal ? null : _openExternally,
            ),
          if (!loaded) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF2563EB),
                side: const BorderSide(color: Color(0xFF2563EB)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text(
                'Coba lagi',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              onPressed: _loadFile,
            ),
          ],
          const SizedBox(height: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              foregroundColor: isDark ? Colors.white : const Color(0xFF1E293B),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(vertical: 14),
              elevation: 0,
            ),
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const Text(
              'Tutup & Kembali ke Detail Tugas',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}
