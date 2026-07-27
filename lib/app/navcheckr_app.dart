import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/auth_gate.dart';
import '../services/admin_service.dart';
import '../services/auth_service.dart';
import '../services/experience_service.dart';
import '../services/places_service.dart';
import '../services/report_service.dart';
import '../services/route_service.dart';
import '../state/app_route_observer.dart';
import '../state/map_focus.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';

/// Root widget: wires providers (services + session) and the MaterialApp.
class NavCheckrApp extends StatefulWidget {
  const NavCheckrApp({super.key});

  @override
  State<NavCheckrApp> createState() => _NavCheckrAppState();
}

class _NavCheckrAppState extends State<NavCheckrApp> {
  // Single stable instance shared between MaterialApp.navigatorObservers and
  // the provider so MainShell can react to pushed-route depth.
  final AppRouteObserver _routeObserver = AppRouteObserver();

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AuthService>(create: (_) => AuthService()),
        Provider<ReportService>(create: (_) => ReportService()),
        Provider<ExperienceService>(create: (_) => ExperienceService()),
        Provider<AdminService>(create: (_) => AdminService()),
        Provider<PlacesService>(create: (_) => PlacesService()),
        Provider<RouteService>(create: (_) => RouteService()),
        ChangeNotifierProvider<SessionProvider>(
          create: (_) => SessionProvider(),
        ),
        ChangeNotifierProvider<MapFocusController>(
          create: (_) => MapFocusController(),
        ),
        ChangeNotifierProvider<AppRouteObserver>.value(value: _routeObserver),
      ],
      child: MaterialApp(
        title: 'NavCheckr',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        navigatorObservers: [_routeObserver],
        home: const AuthGate(),
      ),
    );
  }
}
