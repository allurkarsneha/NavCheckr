import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../state/session.dart';
import 'login_screen.dart';
import 'main_shell.dart';

/// Decides whether to show login or the main shell.
/// Signed-in users OR guests reach the shell; everyone else sees login.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthService>();
    final session = context.watch<SessionProvider>();

    return StreamBuilder<User?>(
      stream: auth.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final signedIn = snapshot.data != null;
        if (signedIn || session.isGuest) {
          return const MainShell();
        }
        return const LoginScreen();
      },
    );
  }
}
