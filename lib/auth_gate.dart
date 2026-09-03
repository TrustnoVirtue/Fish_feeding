import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:thesis_app_fish/login_page.dart';
import 'package:thesis_app_fish/main.dart';
import 'package:thesis_app_fish/services/auth_service.dart';

/// Routes to [FishTankPage] when signed in, else [LoginPage].
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: AuthService().authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasData) {
          return const FishTankPage();
        }
        return const LoginPage();
      },
    );
  }
}
