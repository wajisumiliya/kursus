import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
import 'neon_preview.dart';
import 'screens/admin_dashboard.dart';
import 'screens/administration_portal.dart';
import 'screens/branch_dashboard.dart';
import 'screens/employee_portal.dart';
import 'screens/login_screen.dart';
import 'screens/request_admin_dashboard.dart';
import 'screens/supabase_service.dart';
import 'services/app_service.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep portal routes in the URL fragment so browser refreshes load index.html.
  // Independent Neon preview: never initialize the legacy Supabase client.
  if (const bool.fromEnvironment('NEON_PREVIEW', defaultValue: false)) {
    runApp(const NeonPreviewApp());
    return;
  }
  await SupabaseService.initialize();
  if (const bool.fromEnvironment('ENABLE_FIREBASE', defaultValue: false)) {
    await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform);
  }
  await AppService.instance.restore();
  await NotificationService.initialize(
    employeeId: AppService.instance.currentEmployeeId,
    branchId: AppService.instance.currentBranchId,
  );
  runApp(const AlBaikPayrollApp());
}

class AlBaikPayrollApp extends StatelessWidget {
  const AlBaikPayrollApp({super.key});

  Widget _homePage() {
    final user = AppService.instance.currentUser;
    if (user?.isSuperAdmin == true) return const AdministrationPortal();
    if (user?.isAdmin == true && user?.staffScope == 'requests') {
      return const RequestAdminDashboard();
    }
    if (user?.isAdmin == true && user?.adminAccess != null) {
      return ScopedAdministrationPortal(access: user!.adminAccess!);
    }
    if (user?.isAdmin == true) return const AdminDashboard();
    if (user?.isBranch == true) return const BranchPortal();
    if (user?.isEmployee == true) return const EmployeePortal();
    return const LoginScreen();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hasani Management & Consultancy Sdn. Bhd.',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF24569B),
          brightness: Brightness.light,
        ).copyWith(
          primary: const Color(0xFF24569B),
          onPrimary: Colors.white,
          primaryContainer: const Color(0xFFEAF0FA),
          secondary: const Color(0xFF102C54),
          onSecondary: Colors.white,
          secondaryContainer: const Color(0xFFEAF0FA),
          tertiary: const Color(0xFF24569B),
          surface: const Color(0xFFF9FBFE),
          onSurface: const Color(0xFF12213A),
          outline: const Color(0xFFA8B5C7),
        ),
        scaffoldBackgroundColor: const Color(0xFFF8F9FC),
        textTheme: const TextTheme(
          bodyLarge: TextStyle(color: Color(0xFF263750), height: 1.45),
          bodyMedium: TextStyle(color: Color(0xFF5C6D83), height: 1.4),
          titleLarge: TextStyle(
            color: Color(0xFF24569B),
            fontWeight: FontWeight.w800,
          ),
          titleMedium: TextStyle(
            color: Color(0xFF24569B),
            fontWeight: FontWeight.w700,
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF24569B),
          foregroundColor: Colors.white,
          elevation: 5,
          shadowColor: Color(0x5524569B),
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          elevation: 7,
          shadowColor: const Color(0x3324569B),
          color: const Color(0xFFF9FBFE),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFFD7E0EC)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFFCFDFF),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFD7E0EC)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFD7E0EC)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(
              color: Color(0xFF102C54),
              width: 2,
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF24569B),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFF102C54)),
            ),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF24569B),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFF102C54)),
            ),
          ),
        ),
      ),
      onGenerateRoute: (_) {
        final path = AppService.instance.currentUser?.portalPath ?? '/';
        return MaterialPageRoute<void>(
          settings: RouteSettings(name: path),
          builder: (_) => _homePage(),
        );
      },
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute<void>(
          settings: RouteSettings(name: AppService.instance.currentUser?.portalPath ?? '/'),
          builder: (_) => _homePage(),
        ),
      ],
    );
  }
}
