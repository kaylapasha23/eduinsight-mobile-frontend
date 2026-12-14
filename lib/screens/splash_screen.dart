import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/academic_provider.dart';
import '../services/auth_service.dart';
import 'academic/kelas/kelas_provider.dart';
import '../services/notification_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    );

    _scaleAnimation = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutBack,
      ),
    );

    _controller.forward();
    _handleNavigation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Precache logo agar render instan tanpa lag/delay di Chrome
    precacheImage(const AssetImage('assets/images/logo.png'), context);
  }

  void _handleNavigation() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final kelasProvider = Provider.of<KelasProvider>(context, listen: false);
    final academicProvider = Provider.of<AcademicProvider>(context, listen: false);

    // Animasi splash singkat 1.2 detik agar pembukaan aplikasi terasa cepat & responsif
    final minDelay = Future.delayed(const Duration(milliseconds: 1200));

    // Bangunkan server Vercel di background sedini mungkin agar login pertama langsung mulus
    AuthService.warmUpBackend();

    await authProvider.init();
    if (authProvider.isLoggedIn) {
      // 1. Hydrate instan (< 30ms) dari snapshot lokal agar Beranda & semua tab langsung terisi penuh
      await Future.wait([
        academicProvider.hydrateLocalCache(),
        kelasProvider.hydrateLocalCache(),
      ]);

      // 2. Jalankan refresh live dari Vercel di background secara paralel
      final liveRefresh = Future.wait([
        academicProvider.syncAll(force: true),
        kelasProvider.syncWithBackend(isSilent: true),
      ]);

      if (academicProvider.hasCachedData || kelasProvider.dynamicTasks.isNotEmpty) {
        // Cache sudah siap -> cukup tunggu animasi splash 1.2s, langsung masuk Beranda (0ms kosong!)
        await minDelay;
        // Biarkan liveRefresh lanjut di background tanpa menahan layar
        liveRefresh.catchError((_) => <void>[]);
      } else {
        // Pertama kali buka tanpa cache -> tunggu liveRefresh (tahan cold-start Vercel hingga 7 detik)
        try {
          await Future.wait([minDelay, liveRefresh])
              .timeout(const Duration(seconds: 7));
        } catch (_) {}
      }

      NotificationService.syncFcmTokenForCurrentUser();
      NotificationService.fetchNotificationsFromBackend();
    } else {
      await minDelay;
    }

    if (mounted) {
      Navigator.pushReplacementNamed(
        context,
        authProvider.isLoggedIn ? '/home' : '/login',
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121418) : const Color(0xFFFDFDFD),
      body: Center(
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: ScaleTransition(
            scale: _scaleAnimation,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 120,
                  height: 120,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E2B52).withValues(alpha: 0.16),
                        blurRadius: 28,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: const LogoWidget(),
                ),
                const SizedBox(height: 28),
                Text(
                  'EduInsight',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0D1B40),
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Sistem Informasi Akademik & AI',
                  style: TextStyle(
                    fontSize: 14,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.white70 : const Color(0xFF5C6B8A),
                  ),
                ),
                const SizedBox(height: 36),
                // Indikator loading halus agar tidak terasa nge-freeze
                SizedBox(
                  width: 48,
                  height: 3,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: const LinearProgressIndicator(
                      backgroundColor: Color(0xFFDDE8FF),
                      valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF3A6BBF)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LogoWidget extends StatelessWidget {
  final double? width;
  final double? height;

  const LogoWidget({super.key, this.width, this.height});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/logo.png',
      width: width,
      height: height,
      fit: BoxFit.contain,
    );
  }
}
