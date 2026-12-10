import 'package:flutter/foundation.dart';
import '../database/app_database.dart';
import '../services/academic_api_service.dart';

/// Provider global in-memory untuk data akademik mahasiswa yang sedang login:
/// - Persentase & riwayat kehadiran per mata kuliah
/// - Nilai IPS & KHS semester
/// - Evaluasi AI
///
/// Menyimpan data di memori selama sesi aktif sehingga perpindahan antar halaman
/// (Beranda <-> Kehadiran <-> KHS <-> AI <-> Profil) tampil INSTAN tanpa kedip/delay 0%.
class AcademicProvider extends ChangeNotifier {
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

  /// Reset seluruh data di memori saat logout / sebelum login akun lain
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

  /// Muat cepat dari SQLite Drift jika memori masih kosong (offline/startup instant)
  Future<void> _hydrateFromDriftIfEmpty() async {
    if (_kehadiranCourses.isNotEmpty || _nilaiSemester.isNotEmpty) return;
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
    if (!_hasLoadedOnce) {
      await _hydrateFromDriftIfEmpty();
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

      _hasLoadedOnce = true;
      _lastSyncAt = DateTime.now();
    } catch (_) {
      // Tetap pertahankan data yang sudah ada di memori / Drift
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }
}
