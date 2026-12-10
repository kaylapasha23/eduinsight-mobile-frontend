import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../theme_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/academic_provider.dart';
import '../../services/academic_api_service.dart';
import '../academic/academic.dart';
import '../academic/kelas/kelas_provider.dart';
import '../common_widgets.dart';
import '../academic/kelas/detail_tugas_screen.dart';
import '../academic/kelas/kelas_screen.dart';

// ---------- Model data ----------
class ClassScheduleItem {
  final String title;
  final String time;
  final String room;
  final String countdown;
  final String lecturer;
  final bool isOngoing;

  const ClassScheduleItem({
    required this.title,
    required this.time,
    required this.room,
    required this.countdown,
    this.lecturer = 'Dosen Pengampu',
    this.isOngoing = false,
  });
}

class UpcomingTaskItem {
  final String title;
  final String course;
  final String deadline;
  final String tag;
  final String taskKey; // "className|taskTitle" untuk navigasi ke detail

  const UpcomingTaskItem({
    required this.title,
    required this.course,
    required this.deadline,
    this.tag = 'Segera',
    this.taskKey = '',
  });
}

const List<ClassScheduleItem> daftarKelasTerdekat = [
  ClassScheduleItem(
    title: 'Kecerdasan Buatan',
    time: '14.00 - 15.20 WIB',
    room: 'Lantai 7, Ruangan 701',
    countdown: 'Dalam 1 Jam',
    lecturer: 'Dr. Ahmad Sahroni, M.Kom.',
  ),
  ClassScheduleItem(
    title: 'Pemrograman Web',
    time: '16.00 - 17.20 WIB',
    room: 'Lantai 5, Ruang 502',
    countdown: 'Dalam 3 jam',
    lecturer: 'Ir. Tri Astuti, M.T.',
  ),
];

const List<UpcomingTaskItem> daftarTugasMendatang = [
  UpcomingTaskItem(
    title: 'Tugas 1 - Quiziz',
    course: 'Kewirausahaan',
    deadline: 'Hari ini, 23.59',
    tag: 'Tenggat Dekat',
    taskKey: 'Kewirausahaan|Tugas 1 - Quiziz',
  ),
  UpcomingTaskItem(
    title: 'Tugas 1 - Analisa Aplikasi',
    course: 'UI/UX Design',
    deadline: 'Hari ini, 23.59',
    tag: 'Tenggat Dekat',
    taskKey: 'UI/UX Design|Tugas 1 - Analisa Aplikasi',
  ),
  UpcomingTaskItem(
    title: 'Pertemuan Pertama',
    course: 'Internet of Things (IoT)',
    deadline: 'Rabu, 23.59',
    tag: '2 Hari Lagi',
    taskKey: 'Internet of Things (IoT)|Pertemuan Pertama',
  ),
];

/// Menghitung titik grafik Perkembangan Nilai (skala 0-100) untuk Smt 1-4
/// berdasarkan rata-rata keseluruhan skor mata kuliah (bukan IPK 0-4.00).
/// Jika Smt 1 belum memiliki nilai mata kuliah, memakai rata-rata nilai tugas yang sudah dinilai.
List<FlSpot> computeOverallScoreChartSpots({
  required List<Map<String, dynamic>> nilaiSemester,
  List<TaskItem> dynamicTasks = const [],
}) {
  final List<FlSpot> spots = [];
  for (int i = 0; i < 4; i++) {
    double avgScore = 0.0;
    if (i < nilaiSemester.length) {
      final matkulList = nilaiSemester[i]['matkul'];
      if (matkulList is List) {
        double sum = 0.0;
        int count = 0;
        for (final item in matkulList) {
          if (item is Map) {
            final raw = item['score'];
            final num? rawScore = raw is num
                ? raw
                : (raw != null ? num.tryParse(raw.toString()) : null);
            final String grade = item['grade']?.toString().trim() ?? '-';
            if (rawScore != null && (rawScore > 0 || grade != '-')) {
              sum += rawScore.toDouble().clamp(0.0, 100.0);
              count++;
            }
          }
        }
        if (count > 0) {
          avgScore = (sum / count).clamp(0.0, 100.0).toDouble();
        }
      }
    }

    if (i == 0 && avgScore == 0.0 && dynamicTasks.isNotEmpty) {
      double taskSum = 0.0;
      int taskCount = 0;
      for (final t in dynamicTasks) {
        if (t.isGraded && t.score != null) {
          taskSum += t.score!.toDouble().clamp(0.0, 100.0);
          taskCount++;
        }
      }
      if (taskCount > 0) {
        avgScore = (taskSum / taskCount).clamp(0.0, 100.0).toDouble();
      }
    }

    spots.add(FlSpot((i + 1).toDouble(), avgScore));
  }
  return spots;
}

/// Menghitung jadwal kelas mendatang untuk hari ini atau besok (tidak digabung):
/// - Urut paling dekat di atas (termasuk yang sedang berlangsung).
/// - Kelas hari ini yang jam selesainya sudah lewat langsung hilang.
/// - Selama masih ada kelas hari ini yang belum selesai, hanya kelas hari ini yang ditampilkan.
/// - Jika semua kelas hari ini sudah selesai (atau hari ini kosong), barulah kelas besok ditampilkan.
List<ClassScheduleItem> getUpcomingClassesForTodayAndTomorrow({
  required DateTime now,
  required List<JadwalKelasSemester> schedules,
  int? maxItems,
}) {
  const dayNames = {
    1: 'Senin',
    2: 'Selasa',
    3: 'Rabu',
    4: 'Kamis',
    5: 'Jumat',
    6: 'Sabtu',
    7: 'Minggu',
  };

  final List<({DateTime startTime, ClassScheduleItem item})> candidates = [];
  final todayBase = DateTime(now.year, now.month, now.day);

  for (int dayOffset = 0; dayOffset <= 1; dayOffset++) {
    final targetDate = todayBase.add(Duration(days: dayOffset));
    final targetDayName = dayNames[targetDate.weekday] ?? '';

    final daySchedules = schedules
        .where((j) => j.hari.toLowerCase() == targetDayName.toLowerCase())
        .toList();

    for (final sched in daySchedules) {
      final parts = sched.jam.replaceAll('WIB', '').trim().split('-');
      if (parts.length < 2) continue;

      final startSplit = parts[0].trim().replaceAll('.', ':').split(':');
      final endSplit = parts[1].trim().replaceAll('.', ':').split(':');
      if (startSplit.length < 2 || endSplit.length < 2) continue;

      final startHour = int.tryParse(startSplit[0]) ?? 0;
      final startMinute = int.tryParse(startSplit[1]) ?? 0;
      final endHour = int.tryParse(endSplit[0]) ?? 0;
      final endMinute = int.tryParse(endSplit[1]) ?? 0;

      final startTime = DateTime(
        targetDate.year,
        targetDate.month,
        targetDate.day,
        startHour,
        startMinute,
      );
      final endTime = DateTime(
        targetDate.year,
        targetDate.month,
        targetDate.day,
        endHour,
        endMinute,
      );

      // Hari ini: jika jam selesai sudah lewat, langsung hilangkan
      if (dayOffset == 0 && now.isAfter(endTime)) {
        continue;
      }

      String countdownText;
      bool isOngoing = false;

      if (dayOffset == 0) {
        if (!now.isBefore(startTime)) {
          isOngoing = true;
          countdownText = 'Sedang Berlangsung';
        } else {
          final diff = startTime.difference(now);
          final totalMinutes = diff.inMinutes;
          if (totalMinutes < 1) {
            countdownText = 'Segera dimulai';
          } else if (totalMinutes < 60) {
            countdownText = 'Dalam $totalMinutes Menit';
          } else {
            final hours = diff.inHours;
            final remainingMinutes = totalMinutes % 60;
            countdownText = remainingMinutes == 0
                ? 'Dalam $hours Jam'
                : 'Dalam $hours Jam $remainingMinutes Menit';
          }
        }
      } else {
        countdownText = 'Besok • $targetDayName';
      }

      candidates.add((
        startTime: startTime,
        item: ClassScheduleItem(
          title: sched.nama,
          time: sched.jam,
          room: sched.ruang,
          countdown: countdownText,
          lecturer: sched.dosen,
          isOngoing: isOngoing,
        ),
      ));
    }

    // Jika hari ini masih ada jadwal (sedang berlangsung / mendatang), jangan gabungkan dengan besok
    if (dayOffset == 0 && candidates.isNotEmpty) {
      break;
    }
  }

  candidates.sort((a, b) => a.startTime.compareTo(b.startTime));
  final limited = maxItems != null ? candidates.take(maxItems) : candidates;
  return limited.map((e) => e.item).toList();
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Timer? _timer;
  DateTime _now = DateTime.now();
  bool _isHandlingSessionExpired = false;

  @override
  void initState() {
    super.initState();
    _ensureValidSessionAndLoad();
    // Update ringan setiap 30 detik agar jadwal bergulir & metrik selalu segar tanpa bikin lemot
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        setState(() {
          _now = DateTime.now();
        });
        Provider.of<AcademicProvider>(context, listen: false).syncAll(force: true);
        Provider.of<KelasProvider>(context, listen: false).syncWithBackend(isSilent: true);
      }
    });
  }

  Future<void> _ensureValidSessionAndLoad() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final academic = Provider.of<AcademicProvider>(context, listen: false);
    final kelas = Provider.of<KelasProvider>(context, listen: false);

    if (!auth.isLoggedIn || auth.user == null) {
      await auth.init();
    }
    if (!mounted) return;
    if (!auth.isLoggedIn) {
      Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
      return;
    }
    AcademicApiService.onSessionExpired = () {
      if (!mounted || _isHandlingSessionExpired) return;
      _isHandlingSessionExpired = true;
      final nav = Navigator.of(context);
      academic.clear();
      kelas.resetForUser(resync: false);
      auth.logout().then((_) {
        if (mounted) {
          nav.pushNamedAndRemoveUntil('/login', (route) => false);
        }
      });
    };
    // Sinkronisasi senyap di background tanpa pernah mengosongkan/kedip data di memori
    academic.syncAll();
    kelas.syncWithBackend(isSilent: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    AcademicApiService.onSessionExpired = null;
    super.dispose();
  }

  String _greeting() {
    final hour = _now.hour;
    if (hour < 11) return 'Selamat Pagi 🌤️';
    if (hour < 15) return 'Selamat Siang ☀️';
    if (hour < 18) return 'Selamat Sore 🌆';
    return 'Selamat Malam 🌙';
  }

  /// Menghitung jadwal kelas mendatang hanya untuk hari ini dan besok.
  List<ClassScheduleItem> _getUpcomingRollingClasses({int? maxItems}) {
    return getUpcomingClassesForTodayAndTomorrow(
      now: _now,
      schedules: daftarJadwalSemester,
      maxItems: maxItems,
    );
  }

  /// Menentukan label badge tenggat waktu untuk kartu Tugas Mendatang
  String _taskDeadlineTag(TaskItem t) {
    final dl = KelasProvider.parseTaskDeadline(t);
    if (dl != null) {
      final today = DateTime(_now.year, _now.month, _now.day);
      final target = DateTime(dl.year, dl.month, dl.day);
      final diffDays = target.difference(today).inDays;
      if (diffDays <= 0) {
        final diffMins = dl.difference(_now).inMinutes;
        if (diffMins < 60) return 'Segera (< 1 Jam)';
        return 'Hari Ini';
      }
      if (diffDays == 1) return 'Besok';
      return '$diffDays Hari Lagi';
    }
    final lower = '${t.status} ${t.rawDeadline ?? ''}'.toLowerCase();
    if (lower.contains('hari ini') || lower.contains('today')) return 'Hari Ini';
    if (lower.contains('besok') || lower.contains('tomorrow')) return 'Besok';
    return 'Segera';
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final authProvider = Provider.of<AuthProvider>(context);
    final academicProvider = Provider.of<AcademicProvider>(context);
    final kelasProvider = Provider.of<KelasProvider>(context);
    final isDark = themeProvider.isDarkMode;

    final double kehadiranPersen = academicProvider.attendanceRate;
    final double nilaiPerkembangan = academicProvider.ips;
    final List<FlSpot> chartSpots = computeOverallScoreChartSpots(
      nilaiSemester: academicProvider.nilaiSemester,
      dynamicTasks: kelasProvider.dynamicTasks,
    );

    final backgroundColor =
        isDark ? const Color(0xFF1E222A) : const Color(0xFFF7F9FC);
    final titleColor = isDark ? Colors.white : const Color(0xFF1A2238);
    final subtitleColor = isDark ? const Color(0xFF9AA4B8) : const Color(0xFF6B7280);
    final cardBg = isDark ? const Color(0xFF282D37) : Colors.white;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Column(
        children: [
          HeaderBar(
            title: 'EduInsight',
            trailing: IconButton(
              onPressed: () {
                themeProvider.toggleTheme();
              },
              icon: Icon(
                isDark
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
                size: 26,
                color: titleColor,
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Greeting & Student Name Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _greeting(),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: subtitleColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            authProvider.userName,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF323B4C) : const Color(0xFFE8EEFB),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Semester ${authProvider.userSemester}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Container IPK dan Kehadiran Modern Metric Cards (ukuran & tinggi sama persis)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _buildModernIpkCard(
                            nilaiPerkembangan,
                            isDark,
                            cardBg,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: _buildModernKehadiranCard(
                            kehadiranPersen,
                            isDark,
                            cardBg,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // ================= SECTION 1: JADWAL KELAS MENDATANG (HARI INI & BESOK) =================
                  () {
                    final upcomingClasses = _getUpcomingRollingClasses();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildSectionHeader(
                          title: 'Jadwal Kelas Mendatang',
                          badgeText: upcomingClasses.isEmpty
                              ? 'Kosong'
                              : '${upcomingClasses.length} Terdekat',
                          badgeColor: upcomingClasses.isEmpty
                              ? const Color(0xFF10B981)
                              : const Color(0xFF2563EB),
                          titleColor: titleColor,
                          isDark: isDark,
                        ),
                        const SizedBox(height: 12),
                        if (upcomingClasses.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.event_available_rounded,
                                  size: 38,
                                  color: isDark ? const Color(0xFF34D399) : const Color(0xFF10B981),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Tidak Ada Jadwal Kelas',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: titleColor,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Tidak ada jadwal perkuliahan untuk hari ini dan besok.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: subtitleColor,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Column(
                            children: upcomingClasses
                                .map((item) => _buildClassScheduleCard(item, isDark, cardBg))
                                .toList(),
                          ),
                      ],
                    );
                  }(),

                  const SizedBox(height: 22),

                  // ================= SECTION 2: TUGAS MENDATANG (TERDEKAT DI ATAS) =================
                  Consumer<KelasProvider>(
                    builder: (context, kelasProvider, _) {
                      // Ambil semua tugas mendatang (sudah otomatis filter selesai & terlambat + urut deadline terdekat di atas)
                      final segeraAll = kelasProvider.tasksByStatus(TaskStatus.segera);
                      // Tampilkan 3 tugas paling dekat di Beranda
                      final displayedTasks = segeraAll.take(3).toList();

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildSectionHeader(
                            title: 'Tugas Mendatang',
                            badgeText: '${segeraAll.length} Tugas',
                            badgeColor: const Color(0xFFE11D48),
                            titleColor: titleColor,
                            isDark: isDark,
                          ),
                          const SizedBox(height: 12),
                          if (displayedTasks.isEmpty)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                              margin: const EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.task_alt_rounded,
                                    size: 36,
                                    color: isDark ? const Color(0xFF34D399) : const Color(0xFF10B981),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Tidak Ada Tugas Mendatang',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: titleColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Semua tugas saat ini telah dikumpulkan atau belum ada tenggat baru.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: subtitleColor,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Column(
                              children: displayedTasks.map((t) {
                                final item = UpcomingTaskItem(
                                  title: t.title,
                                  course: t.className,
                                  deadline: t.status,
                                  tag: _taskDeadlineTag(t),
                                  taskKey: '${t.className}|${t.title}',
                                );
                                return _buildUpcomingTaskCard(item, isDark, cardBg);
                              }).toList(),
                            ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 24),

                  // ================= SECTION 3: GRAFIK Perkembangan Nilai =================
                  _buildSectionHeader(
                    title: 'Perkembangan Nilai',
                    badgeText: 'Stabil',
                    badgeColor: const Color(0xFF059669),
                    titleColor: titleColor,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 12),
                  _buildModernChartCard(chartSpots, isDark, cardBg),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: const BottomBar(currentIndex: 0),
    );
  }

  // Header Tiap Section dengan Pill Badge
  Widget _buildSectionHeader({
    required String title,
    required String badgeText,
    required Color badgeColor,
    required Color titleColor,
    required bool isDark,
  }) {
    // Di dark mode, gunakan tone yang lebih cerah dan glowing
    final Color effectiveColor = isDark
        ? (badgeColor == const Color(0xFF2563EB)
            ? const Color(0xFF60A5FA)
            : (badgeColor == const Color(0xFFE11D48)
                ? const Color(0xFFFB7185)
                : (badgeColor == const Color(0xFF059669)
                    ? const Color(0xFF34D399)
                    : badgeColor)))
        : badgeColor;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: titleColor,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
              decoration: BoxDecoration(
                color: isDark ? effectiveColor.withValues(alpha: 0.25) : effectiveColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: isDark ? Border.all(color: effectiveColor.withValues(alpha: 0.7), width: 1.2) : null,
              ),
              child: Text(
                badgeText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: effectiveColor,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // Modern Perkembangan IPK Sementara
  Widget _buildModernIpkCard(double nilaiPerkembangan, bool isDark, Color cardBg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? Colors.white10 : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'IPK Sementara',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white70 : const Color(0xFF64748B),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.all(4.5),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF3B82F6).withValues(alpha: 0.25) : const Color(0xFF2563EB).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                  border: isDark ? Border.all(color: const Color(0xFF60A5FA).withValues(alpha: 0.7), width: 1.2) : null,
                ),
                child: Icon(
                  Icons.trending_up_rounded,
                  size: 14,
                  color: isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                nilaiPerkembangan.toStringAsFixed(2).replaceAll('.', ','),
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '/ 4.00',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Semester 1 Berjalan',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB),
            ),
          ),
        ],
      ),
    );
  }

  // Modern Kehadiran Card
  Widget _buildModernKehadiranCard(double kehadiranPersen, bool isDark, Color cardBg) {
    // Logika warna, ikon, dan status kehadiran:
    // >= 80%: Hijau, ikon centang, target terpenuhi
    // 50% - <80%: Oranye/Kuning peringatan, ikon peringatan, waspada
    // < 50%: Merah, ikon silang/bahaya, tidak aman
    final Color statusColor;
    final Color badgeBg;
    final IconData statusIcon;
    final String statusText;

    if (kehadiranPersen >= 80.0) {
      statusColor = isDark ? const Color(0xFF34D399) : const Color(0xFF10B981);
      badgeBg = statusColor.withValues(alpha: isDark ? 0.25 : 0.12);
      statusIcon = Icons.check_circle_outline_rounded;
      statusText = 'Target min. 80% terpenuhi';
    } else if (kehadiranPersen >= 60.0) {
      statusColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B);
      badgeBg = statusColor.withValues(alpha: isDark ? 0.25 : 0.12);
      statusIcon = Icons.warning_amber_rounded;
      statusText = 'Target min. 80% masih perlu ditingkatkan';
    } else {
      statusColor = isDark ? const Color(0xFFF87171) : const Color(0xFFEF4444);
      badgeBg = statusColor.withValues(alpha: isDark ? 0.25 : 0.12);
      statusIcon = Icons.cancel_outlined;
      statusText = 'Target min. 80% perlu ditingkatkan';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? Colors.white10 : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 14,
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
              Text(
                'Kehadiran',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white70 : const Color(0xFF64748B),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                  border: isDark ? Border.all(color: statusColor.withValues(alpha: 0.7), width: 1.2) : null,
                ),
                child: Icon(
                  statusIcon,
                  size: 16,
                  color: statusColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${kehadiranPersen.toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              SizedBox(
                width: 32,
                height: 32,
                child: CircularProgressIndicator(
                  value: (kehadiranPersen / 100.0).clamp(0.0, 1.0),
                  strokeWidth: 4,
                  strokeCap: StrokeCap.round,
                  backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  color: statusColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            statusText,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: statusColor,
            ),
          ),
        ],
      ),
    );
  }

  // Card Kelas Terdekat (Modern Education Tile)
  Widget _buildClassScheduleCard(ClassScheduleItem item, bool isDark, Color cardBg) {
    final bool isOngoing = item.isOngoing;
    final Color badgeBg = isOngoing
        ? (isDark ? const Color(0xFF10B981).withValues(alpha: 0.25) : const Color(0xFF10B981).withValues(alpha: 0.12))
        : (isDark ? const Color(0xFF60A5FA).withValues(alpha: 0.25) : const Color(0xFF3B82F6).withValues(alpha: 0.12));
    final Color badgeText = isOngoing
        ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
        : (isDark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB));
    final Color iconGradStart = isOngoing ? const Color(0xFF10B981) : const Color(0xFF3B82F6);
    final Color iconGradEnd = isOngoing ? const Color(0xFF047857) : const Color(0xFF1D4ED8);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isOngoing
              ? (isDark ? const Color(0xFF059669).withValues(alpha: 0.5) : const Color(0xFF34D399).withValues(alpha: 0.7))
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: isOngoing ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [iconGradStart, iconGradEnd],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              isOngoing ? Icons.play_circle_fill_rounded : Icons.menu_book_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(8),
                        border: isDark ? Border.all(color: badgeText.withValues(alpha: 0.6), width: 1) : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isOngoing) ...[
                            Container(
                              width: 6,
                              height: 6,
                              margin: const EdgeInsets.only(right: 5),
                              decoration: const BoxDecoration(
                                color: Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          Text(
                            item.countdown,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: badgeText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: isDark ? Colors.white60 : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      item.time,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white70 : const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Icon(
                      Icons.meeting_room_outlined,
                      size: 13,
                      color: isDark ? Colors.white60 : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        item.room,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white70 : const Color(0xFF475569),
                        ),
                        overflow: TextOverflow.ellipsis,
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
  }

  // Card Tugas Mendatang
  Widget _buildUpcomingTaskCard(UpcomingTaskItem task, bool isDark, Color cardBg) {
    return GestureDetector(
      onTap: task.taskKey.isNotEmpty
          ? () {
              final parts = task.taskKey.split('|');
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => DetailTugasScreen(
                    taskTitle: parts.length > 1 ? parts[1] : task.title,
                    className: parts[0],
                  ),
                ),
              );
            }
          : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.assignment_turned_in_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : const Color(0xFF1E293B),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    task.course,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.white60 : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFFF87171).withValues(alpha: 0.25) : const Color(0xFFEF4444).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: isDark ? Border.all(color: const Color(0xFFF87171).withValues(alpha: 0.6), width: 1) : null,
                  ),
                  child: Text(
                    task.tag,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  task.deadline,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: isDark ? Colors.white54 : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Modern Chart Card dengan sumbu semester 1-4 & tooltip kontras tinggi
  Widget _buildModernChartCard(List<FlSpot> chartSpots, bool isDark, Color cardBg) {
    // Warna angka dan label yang sangat kontras (terbaca di light maupun dark mode)
    final Color axisTextColor = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final Color gridLineColor = isDark ? Colors.white12 : const Color(0xFFE2E8F0);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 20, 18, 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: SizedBox(
        height: 190,
        child: LineChart(
          LineChartData(
            minX: 0.75,
            maxX: 4.25,
            minY: 0.0,
            maxY: 100.0,
            lineTouchData: LineTouchData(
              handleBuiltInTouches: true,
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (touchedSpot) => isDark ? const Color(0xFF1E293B) : Colors.white,
                tooltipBorder: BorderSide(
                  color: isDark ? const Color(0xFF3B82F6) : const Color(0xFFCBD5E1),
                  width: 1.5,
                ),
                tooltipPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                getTooltipItems: (List<LineBarSpot> touchedBarSpots) {
                  return touchedBarSpots.map((barSpot) {
                    final smt = barSpot.x.toInt();
                    final scoreLabel = barSpot.y % 1 == 0
                        ? barSpot.y.toInt().toString()
                        : barSpot.y.toStringAsFixed(1);
                    return LineTooltipItem(
                      'Smt $smt\n',
                      TextStyle(
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                      children: [
                        TextSpan(
                          text: scoreLabel,
                          style: TextStyle(
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    );
                  }).toList();
                },
              ),
            ),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: 20.0,
              getDrawingHorizontalLine: (val) {
                return FlLine(
                  color: gridLineColor,
                  strokeWidth: 1,
                );
              },
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 40,
                  interval: 20.0,
                  getTitlesWidget: (val, meta) {
                    if (val < 0.0 || val > 100.0) return const SizedBox.shrink();
                    final intVal = val.round();
                    if (intVal % 20 != 0 || (val - intVal).abs() > 0.01) {
                      return const SizedBox.shrink();
                    }
                    return Text(
                      '$intVal',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: axisTextColor,
                      ),
                    );
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 32,
                  interval: 1,
                  getTitlesWidget: (val, meta) {
                    if (val == 1.0 || val == 2.0 || val == 3.0 || val == 4.0) {
                      final int index = val.toInt();
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Smt $index',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: axisTextColor,
                          ),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
            borderData: FlBorderData(show: false),
            lineBarsData: [
              LineChartBarData(
                spots: chartSpots,
                isCurved: true,
                curveSmoothness: 0.35,
                color: const Color(0xFF2563EB),
                barWidth: 3.5,
                isStrokeCapRound: true,
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    colors: [
                      const Color(0xFF2563EB).withValues(alpha: 0.28),
                      const Color(0xFF2563EB).withValues(alpha: 0.0),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                dotData: FlDotData(
                  show: true,
                  getDotPainter: (spot, percent, barData, index) {
                    return FlDotCirclePainter(
                      radius: 5,
                      color: isDark ? const Color(0xFF2563EB) : Colors.white,
                      strokeColor: isDark ? Colors.white : const Color(0xFF2563EB),
                      strokeWidth: 2.5,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}