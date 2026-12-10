import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_frontend/screens/academic/academic.dart';
import 'package:mobile_frontend/screens/beranda/home_screen.dart';

void main() {
  group('getUpcomingClassesForTodayAndTomorrow', () {
    test('selama masih ada kelas hari ini, hanya menampilkan sisa kelas hari ini (tidak dobel dengan besok)', () {
      // Senin 07 Des 2026 jam 11:00 -> Kewirausahaan (08.00-09.40) sudah lewat,
      // Pemrograman Framework (10.20-13.00) sedang berlangsung,
      // Kecerdasan Buatan (14.00-15.20) hari ini nanti.
      // Kelas Selasa tidak boleh ikut muncul dulu.
      final now = DateTime(2026, 12, 7, 11, 0);
      final result = getUpcomingClassesForTodayAndTomorrow(
        now: now,
        schedules: daftarJadwalSemester,
      );

      expect(result.map((e) => e.title).toList(), [
        'Pemrograman Framework',
        'Kecerdasan Buatan',
      ]);
      expect(result[0].isOngoing, isTrue);
      expect(result[0].countdown, 'Sedang Berlangsung');
      expect(result[1].isOngoing, isFalse);
      expect(result[1].countdown, 'Dalam 3 Jam');
    });

    test('ketika seluruh jadwal hari ini sudah selesai, barulah menampilkan jadwal besok', () {
      // Senin 07 Des 2026 jam 15:25 -> semua kelas Senin selesai (terakhir 15.20),
      // sehingga jadwal Selasa muncul.
      final now = DateTime(2026, 12, 7, 15, 25);
      final result = getUpcomingClassesForTodayAndTomorrow(
        now: now,
        schedules: daftarJadwalSemester,
      );

      expect(result.map((e) => e.title).toList(), [
        'Pemrograman Web',
        'UI/UX Design',
      ]);
      expect(result.every((e) => e.countdown == 'Besok • Selasa'), isTrue);
    });

    test('kosong jika hari ini sudah selesai semua dan besok tidak ada jadwal', () {
      // Jumat 11 Des 2026 jam 16:00 -> kelas Jumat sudah selesai, Sabtu libur
      final now = DateTime(2026, 12, 11, 16, 0);
      final result = getUpcomingClassesForTodayAndTomorrow(
        now: now,
        schedules: daftarJadwalSemester,
      );

      expect(result, isEmpty);
    });

    test('hari Minggu menampilkan jadwal besok (Senin) karena hari ini kosong', () {
      // Minggu 13 Des 2026 jam 10:00 -> hari ini kosong, besok Senin (3 kelas)
      final now = DateTime(2026, 12, 13, 10, 0);
      final result = getUpcomingClassesForTodayAndTomorrow(
        now: now,
        schedules: daftarJadwalSemester,
      );

      expect(result.map((e) => e.title).toList(), [
        'Kewirausahaan',
        'Pemrograman Framework',
        'Kecerdasan Buatan',
      ]);
      expect(result.every((e) => e.countdown == 'Besok • Senin'), isTrue);
    });
  });
}
