// lib/main.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'providers/app_provider.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'services/storage_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = StorageService();
  final isLoggedIn = await storage.checkLogin();
  final appProvider = AppProvider();
  await appProvider.init();
  runApp(
    ChangeNotifierProvider<AppProvider>.value(
      value: appProvider,
      child: GoldExpenseApp(startLoggedIn: isLoggedIn),
    ),
  );
}

class GoldExpenseApp extends StatelessWidget {
  final bool startLoggedIn;
  const GoldExpenseApp({super.key, required this.startLoggedIn});

  @override
  Widget build(BuildContext context) {
    // Watch AppProvider to react to theme changes
    return Consumer<AppProvider>(
      builder: (context, provider, _) {
        return MaterialApp(
          title: 'Madha Jewellers — Gold Jewellery Finance',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: provider.themeMode,
          home: startLoggedIn ? const HomeScreen() : const LoginScreen(),
        );
      },
    );
  }
}
