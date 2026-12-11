import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/app_database.dart';
import '../services/academic_api_service.dart';

/// Provider global in-memory + snapshot cepat SharedPreferences untuk data akademik:
/// - Persentase & riwayat kehadiran per mata kuliah
/// - Nilai IPS & KHS semester
/// - Evaluasi AI
///
/// Menyimpan snapshot lokal agar saat aplikasi baru dibuka di HP (cold start)
/// seluruh data Beranda, Kehadiran, KHS, & AI langsung tampil INSTAN (< 20ms)
/// sambil menyegarkan data live dari Vercel diam-diam di background.
class AcademicProvider extends ChangeNotifier {
  static const _prefKhd = 'academic_cache_kehadiran_v1';
  static const _prefNilai = 'academic_cache_nilai_v1';
  static const _prefEval = 'academic_cache_evaluasi_v1';

  double _attendanceRate = 0.0;
  double _ips = 0.0;
  List<Map<String, dynamic>> _kehadiranCourses = [];
  List<Map<String, dynamic>> _nilaiSemester = [];
  List<Map<String, dynamic>> _evaluations = [];

  bool _isSyncing = false;
  bool _hasLoadedOnce = false;
  DateTime? _lastSyncAt;

  double get attendanceRate => _attendanceRate;
  double get ips => _ips;
  List<Map<String, dynamic>> get kehadiranCourses => _kehadiranCourses;
  List<Map<String, dynamic>> get nilaiSemester => _nilaiSemester;
  List<Map<String, dynamic>> get evaluations => _evaluations;
  bool get isSyncing => _isSyncing;
  bool get hasLoadedOnce => _hasLoadedOnce;
  bool get hasCachedData =>
      _kehadiranCourses.isNotEmpty || _nilaiSemester.isNotEmpty || _evaluations.isNotEmpty;

  /// Reset seluruh data di memori + hapus snapshot lokal saat logout / ganti akun
  void clear() {
    _attendanceRate = 0.0;
    _ips = 0.0;
    _kehadiranCourses = [];
    _nilaiSemester = [];
    _evaluations = [];
    _isSyncing = false;
    _hasLoadedOnce = false;
    _lastSyncAt = null;
    notifyListeners();
    _clearPrefs();
  }

  Future<void> _clearPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefKhd);
      await prefs.remove(_prefNilai);
      await prefs.remove(_prefEval);
    } catch (_) {}
  }

  Future<void> _saveToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKhd, jsonEncode(_kehadiranCourses));
      await prefs.setString(_prefNilai, jsonEncode(_nilaiSemester));
      await prefs.setString(_prefEval, jsonEncode(_evaluations));
    } catch (_) {}
  }

  /// Hitung persentase kehadiran keseluruhan dari daftar matkul
  double _computeAttendanceRate(List<Map<String, dynamic>> courses) {
    int hadir = 0;
    int total = 0;
    for (final c in courses) {
      final riwayat = c['riwayat'] as List? ?? [];
      for (final p in riwayat) {
        total++;
        if (p['status']?.toString().toLowerCase() == 'hadir') {
          hadir++;
        }
      }
    }
    return total > 0 ? (hadir / total) * 100.0 : 0.0;
  }

  /// Muat instan (< 20ms) dari snapshot SharedPreferences (lalu Drift bila kosong)
  /// sebelum halaman Beranda ditampilkan saat cold-start.
  Future<void> hydrateLocalCache() async {
    bool changed = false;
    try {
      final prefs = await SharedPreferences.getInstance();

      if (_kehadiranCourses.isEmpty) {
        final rawKhd = prefs.getString(_prefKhd);
        if (rawKhd != null && rawKhd.isNotEmpty) {
          final decoded = jsonDecode(rawKhd);
          if (decoded is List && decoded.isNotEmpty) {
            _kehadiranCourses =
                decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            _attendanceRate = _computeAttendanceRate(_kehadiranCourses);
            changed = true;
          }
        }
      }

      if (_nilaiSemester.isEmpty) {
        final rawNilai = prefs.getString(_prefNilai);
        if (rawNilai != null && rawNilai.isNotEmpty) {
          final decoded = jsonDecode(rawNilai);
          if (decoded is List && decoded.isNotEmpty) {
            _nilaiSemester =
                decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            _ips = (_nilaiSemester.first['ips'] as num?)?.toDouble() ?? 0.0;
            changed = true;
          }
        }
      }

      if (_evaluations.isEmpty) {
        final rawEval = prefs.getString(_prefEval);
        if (rawEval != null && rawEval.isNotEmpty) {
          final decoded = jsonDecode(rawEval);
          if (decoded is List && decoded.isNotEmpty) {
            _evaluations =
                decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            changed = true;
          }
        }
      }
    } catch (_) {}

    if (_kehadiranCourses.isEmpty || _nilaiSemester.isEmpty) {
      await _hydrateFromDriftIfEmpty();
    }

    if (hasCachedData) {
      _hasLoadedOnce = true;
    }
    if (changed) notifyListeners();
  }

  /// Muat cepat dari SQLite Drift jika memori masih kosong (offline/startup instant)
  Future<void> _hydrateFromDriftIfEmpty() async {
    if (_kehadiranCourses.isNotEmpty && _nilaiSemester.isNotEmpty) return;
    try {
      final results = await Future.wait([
        AppDb.instance.getKehadiranFromDrift(),
        AppDb.instance.getNilaiFromDrift(),
      ]);
      final cachedKhd = results[0];
      final cachedNilai = results[1];
      bool changed = false;

      if (cachedKhd.isNotEmpty && _kehadiranCourses.isEmpty) {
        _kehadiranCourses = cachedKhd;
        _attendanceRate = _computeAttendanceRate(cachedKhd);
        changed = true;
      }
      if (cachedNilai.isNotEmpty && _nilaiSemester.isEmpty) {
        _nilaiSemester = cachedNilai;
        _ips = (cachedNilai.first['ips'] as num?)?.toDouble() ?? 0.0;
        changed = true;
      }
      if (changed) notifyListeners();
    } catch (_) {}
  }

  /// Sinkronisasi seluruh metrik (Kehadiran, KHS/IPK, Evaluasi AI) secara paralel dari backend.
  /// Jika data sudah ada di memori, tidak pernah mereset ke 0 saat refresh berjalan.
  Future<void> syncAll({bool force = false}) async {
    // Hindari spam request bila baru saja sinkron < 8 detik lalu (kecuali force=true)
    if (!force &&
        _hasLoadedOnce &&
        _lastSyncAt != null &&
        DateTime.now().difference(_lastSyncAt!).inSeconds < 8) {
      return;
    }
    if (_isSyncing) return;

    _isSyncing = true;
    if (!hasCachedData) {
      await hydrateLocalCache();
    }

    try {
      final results = await Future.wait([
        AcademicApiService.fetchKehadiranCourses(),
        AcademicApiService.fetchNilaiSemester(),
        AcademicApiService.fetchEvaluasi(),
      ]);

      final liveKhd = results[0];
      final liveNilai = results[1];
      final liveEval = results[2];

      if (liveKhd != null) {
        _kehadiranCourses = liveKhd;
        _attendanceRate = _computeAttendanceRate(liveKhd);
      }
      if (liveNilai != null) {
        _nilaiSemester = liveNilai;
        _ips = liveNilai.isNotEmpty
            ? ((liveNilai.first['ips'] as num?)?.toDouble() ?? 0.0)
            : 0.0;
      }
      if (liveEval != null) {
        _evaluations = liveEval;
      }

      if (liveKhd != null || liveNilai != null || liveEval != null) {
        _hasLoadedOnce = true;
        _lastSyncAt = DateTime.now();
        await _saveToPrefs();
      }
    } catch (_) {
      // Tetap pertahankan data yang sudah ada di memori / cache lokal
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }
}
