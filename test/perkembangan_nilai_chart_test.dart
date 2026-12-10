import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_frontend/screens/academic/kelas/kelas_screen.dart';
import 'package:mobile_frontend/screens/beranda/home_screen.dart';

void main() {
  group('computeOverallScoreChartSpots', () {
    test('menghitung rata-rata nilai keseluruhan skala 0-100 per semester (bukan dari IPK)', () {
      final spots = computeOverallScoreChartSpots(
        nilaiSemester: [
          {
            'judul': 'Semester Satu',
            'ips': 3.75,
            'matkul': [
              {'nama': 'Kecerdasan Buatan', 'grade': 'A', 'score': 92},
              {'nama': 'Pemrograman Web', 'grade': '-', 'score': 0},
              {'nama': 'Keamanan Siber', 'grade': 'A-', 'score': 88},
            ],
          },
          {
            'judul': 'Semester Dua',
            'ips': 3.50,
            'matkul': [
              {'nama': 'Basis Data', 'grade': 'B+', 'score': 78},
              {'nama': 'RPL', 'grade': 'A', 'score': 86},
            ],
          },
        ],
      );

      expect(spots.length, 4);
      expect(spots[0], const FlSpot(1, 90.0));
      expect(spots[1], const FlSpot(2, 82.0));
      expect(spots[2], const FlSpot(3, 0.0));
      expect(spots[3], const FlSpot(4, 0.0));
    });

    test('fallback ke rata-rata nilai tugas yang dinilai jika matkul Smt 1 belum bernilai', () {
      final spots = computeOverallScoreChartSpots(
        nilaiSemester: [
          {
            'judul': 'Semester Satu',
            'ips': 0.0,
            'matkul': [
              {'nama': 'Kecerdasan Buatan', 'grade': '-', 'score': 0},
            ],
          },
        ],
        dynamicTasks: const [
          TaskItem('Tugas 1', 'AI', 'Selesai', 'AI', isGraded: true, score: 85),
          TaskItem('Tugas 2', 'Web', 'Selesai', 'Web', isGraded: true, score: 95),
          TaskItem('Tugas 3', 'IoT', 'Segera', 'IoT', isGraded: false),
        ],
      );

      expect(spots[0], const FlSpot(1, 90.0));
      expect(spots[1], const FlSpot(2, 0.0));
    });

    test('mengembalikan 0 untuk seluruh semester jika belum ada nilai sama sekali', () {
      final spots = computeOverallScoreChartSpots(nilaiSemester: const []);
      expect(spots, const [
        FlSpot(1, 0.0),
        FlSpot(2, 0.0),
        FlSpot(3, 0.0),
        FlSpot(4, 0.0),
      ]);
    });
  });
}
