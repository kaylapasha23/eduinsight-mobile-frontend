import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'theme_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/academic_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/login/login_screen.dart';
import 'screens/login/forgot_password_screen.dart';
import 'screens/beranda/home_screen.dart';
import 'package:google_fonts/google_fonts.dart';
import 'screens/academic/academic.dart';
import 'screens/profil/profile_screen.dart';
import 'screens/ai_evaluation/ai_evalution_card.dart';
import 'screens/academic/ipk.dart';
import 'screens/academic/kehadiran.dart';
import 'screens/academic/nilai.dart';
import 'screens/notifications/notification_screen.dart';
import 'services/notification_service.dart';
import 'screens/academic/kelas/kelas_provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (context) => ThemeProvider()),
        ChangeNotifierProvider(create: (context) => KelasProvider()),
        ChangeNotifierProvider(create: (context) => AuthProvider()),
        ChangeNotifierProvider(create: (context) => AcademicProvider()),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return MaterialApp(
          title: 'EduInsight',
          debugShowCheckedModeBanner: false,
          theme: themeProvider.currentTheme.copyWith(
            textTheme: GoogleFonts.interTextTheme(
              themeProvider.currentTheme.textTheme,
            ),
          ),
          initialRoute: '/',
          onGenerateInitialRoutes: (initialRoute) => [
            MaterialPageRoute(builder: (context) => const SplashScreen()),
          ],
          routes: {
            '/': (context) => const SplashScreen(),
            '/login': (context) => const LoginScreen(),
            '/forgot-password': (context) => const ForgotPasswordScreen(),
            '/home': (context) => const HomeScreen(),
            '/academic': (context) => const AcademicScreen(),
            '/profile': (context) => const ProfileScreen(),
            '/ai': (context) => const AiEvalutionScreen(),
            '/ipk': (context) => const IpkScreen(),
            '/kehadiran': (context) => const KehadiranScreen(),
            '/nilai': (context) => const NilaiScreen(),
            '/notifications': (context) => const NotificationScreen(),
          },
        );
      },
    );
  }
}
