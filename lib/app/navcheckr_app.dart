import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/auth_gate.dart';
import '../services/auth_service.dart';
import '../services/report_service.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';

/// Root widget: wires providers (services + session) and the MaterialApp.
class NavCheckrApp extends StatelessWidget {
  const NavCheckrApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AuthService>(create: (_) => AuthService()),
        Provider<ReportService>(create: (_) => ReportService()),
        ChangeNotifierProvider<SessionProvider>(
          create: (_) => SessionProvider(),
        ),
      ],
      child: MaterialApp(
        title: 'NavCheckr',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const AuthGate(),
      ),
    );
  }
}
