import 'package:bensnexus/commun/authentification/auth_gate.dart';
import 'package:bensnexus/commun/authentification/screen/auth_screen.dart';
import 'package:bensnexus/commun/authentification/screen/onboarding_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR', null);
  await Firebase.initializeApp();
  // En production, remplacer androidProvider par AndroidProvider.playIntegrity
  // et appleProvider par AppleProvider.deviceCheck.
  await FirebaseAppCheck.instance.activate(
    androidProvider: kDebugMode ? AndroidProvider.debug : AndroidProvider.playIntegrity,
    appleProvider: kDebugMode ? AppleProvider.debug : AppleProvider.deviceCheck,
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Bens Nexus',
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFFD32F2F), // Rouge BGA
                primary: const Color(0xFFD32F2F),
              ),
              useMaterial3: true,
            ),
            routes: {
              '/onboarding': (context) => const OnboardingScreen(),
              '/auth': (context) => const AuthScreen(),
              // Les routes '/admin' et '/driver' sont gérées dynamiquement par AuthGate.
            },
      home: const AuthGate(), // Ce widget choisit la page à afficher (connecté ou non)
    );
  }
}