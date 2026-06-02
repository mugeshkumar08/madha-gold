// lib/screens/home_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../utils/amount_format.dart';
import 'dashboard_screen.dart';
import 'sales_screen.dart';
import 'expense_screen.dart';
import 'customers_screen.dart';
import 'history_screen.dart';
import 'login_screen.dart';
import 'reports_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  final _storage = StorageService();

  /// Stable tab roots — do not rebuild these on every [Consumer] notification
  /// (that was recreating [DashboardScreen] and churning all tabs each frame).
  late final List<Widget> _tabRoots;

  final List<String> _titles    = ['Dashboard', 'Sales', 'Customers', 'Add Expense', 'History', 'Reports'];
  final List<String> _emojis    = ['🏠', '🛍️', '👥', '📤', '📊', '📈'];
  final List<String> _navLabels = ['Home', 'Sales', 'Customers', 'Expense', 'History', 'Reports'];

  @override
  void initState() {
    super.initState();
    _tabRoots = [
      DashboardScreen(onNavigate: _navigate),
      const SalesScreen(),
      const CustomersScreen(),
      const ExpenseScreen(),
      const HistoryScreen(),
      const ReportsScreen(),
    ];
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ));
  }

  void _navigate(int index) {
    final p = context.read<AppProvider>();
    p.setTab(index);
    p.refreshForTab(index);
  }

  Future<void> _logout() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: isDark ? const Color(0xFF141420) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🚪', style: TextStyle(fontSize: 36)),
              const SizedBox(height: 12),
              Text('Sign Out',
                  style: TextStyle(
                      color: isDark ? AppColors.textPrimary : AppColors.lTextPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 18)),
              const SizedBox(height: 8),
              Text('Are you sure you want to sign out?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: isDark ? AppColors.textSecondary : AppColors.lTextSecondary,
                      fontSize: 13)),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.borderGlass),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.red.withOpacity(0.15),
                        foregroundColor: AppColors.red,
                        elevation: 0,
                        side: BorderSide(color: AppColors.red.withOpacity(0.4)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: const Text('Sign Out'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await _storage.logout();
      if (context.mounted) {
        context.read<AppProvider>().clearSessionFlag();
      }
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          pageBuilder: (_, a, __) => const LoginScreen(),
          transitionsBuilder: (_, a, __, child) =>
              FadeTransition(opacity: a, child: child),
          transitionDuration: const Duration(milliseconds: 400),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(builder: (context, p, _) {
      final isDark = Theme.of(context).brightness == Brightness.dark;

      final navBg   = isDark ? const Color(0xEA090910) : Colors.white;
      final navBorder = isDark ? AppColors.borderGold : AppColors.lBorderGold;
      final appBarBg  = isDark ? const Color(0xEA090910) : Colors.white;
      final titleColor = isDark ? AppColors.gold300 : AppColors.gold600;
      final subColor   = isDark ? AppColors.textMuted : AppColors.lTextMuted;
      final balanceTextColor = isDark ? AppColors.gold200 : AppColors.gold600;

      return Scaffold(
        backgroundColor:
            isDark ? AppColors.bgBase : AppColors.lBgBase,
        appBar: AppBar(
          backgroundColor: appBarBg,
          elevation: 0,
          shadowColor: AppColors.gold400.withOpacity(0.2),
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
          title: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [AppColors.gold200, AppColors.gold500],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.gold400.withOpacity(0.4),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: Center(
                    child: Image.asset('assets/logo/logo.png', width: 28, height: 28, fit: BoxFit.contain)),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _titles[p.currentTab],
                    style: GoogleFonts.playfairDisplay(
                        color: titleColor,
                        fontSize: 15,
                        fontWeight: FontWeight.w700),
                  ),
                  Text('Madha Jewellers',
                      style: TextStyle(
                          color: subColor,
                          fontSize: 10,
                          letterSpacing: 1.5)),
                ],
              ),
            ],
          ),
          actions: [
            // Balance chip
            Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.gold400.withOpacity(isDark ? 0.15 : 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: isDark ? AppColors.borderGold : AppColors.lBorderGold),
              ),
              child: Text(
                '₹${formatRupeeFull(p.openingBalance)}',
                style: TextStyle(
                    color: balanceTextColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 4),

            // Theme toggle
            IconButton(
              tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: Icon(
                  isDark
                      ? Icons.light_mode_rounded
                      : Icons.dark_mode_rounded,
                  key: ValueKey(isDark),
                  color: isDark ? AppColors.gold300 : AppColors.gold500,
                  size: 22,
                ),
              ),
              onPressed: () => p.toggleTheme(),
            ),

            // Logout
            IconButton(
              icon: const Icon(Icons.logout_rounded, size: 20),
              color: isDark ? AppColors.textMuted : AppColors.lTextMuted,
              onPressed: _logout,
              tooltip: 'Sign Out',
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    isDark ? AppColors.borderGold : AppColors.lBorderGold,
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),

        // IndexedStack (Flutter 3.38) wraps children in Visibility with
        // maintainInteractivity: true, so hidden tabs still steal pointer
        // events — the topmost hidden tab blocks the visible one (e.g. Dashboard).
        body: Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < _tabRoots.length; i++)
              Offstage(
                offstage: i != p.currentTab,
                child: IgnorePointer(
                  ignoring: i != p.currentTab,
                  child: TickerMode(
                    enabled: i == p.currentTab,
                    child: _tabRoots[i],
                  ),
                ),
              ),
          ],
        ),

        // Bottom Nav
        bottomNavigationBar: _buildNavBar(context, p, isDark, navBg, navBorder),
      );
    });
  }

  Widget _buildNavBar(BuildContext context, AppProvider p, bool isDark,
      Color navBg, Color navBorder) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.25);
    final navHeight = 62.0 + ((textScale - 1.0) * 10.0);
    return Container(
      decoration: BoxDecoration(
        color: navBg,
        border: Border(top: BorderSide(color: navBorder, width: 1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.4 : 0.1),
            blurRadius: 20,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        child: SizedBox(
          height: navHeight,
          child: Row(
            children: List.generate(_navLabels.length, (i) {
              final selected = p.currentTab == i;
              final selColor  = isDark ? AppColors.gold300 : AppColors.gold600;
              final idleColor = isDark ? AppColors.textMuted : AppColors.lTextMuted;
              return Expanded(
                child: GestureDetector(
                  onTap: () => _navigate(i),
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        width: selected ? 36 : 0,
                        height: 3,
                        margin: const EdgeInsets.only(bottom: 3),
                        decoration: BoxDecoration(
                          gradient: selected
                              ? const LinearGradient(
                                  colors: [AppColors.gold200, AppColors.gold400])
                              : null,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      AnimatedScale(
                        scale: selected ? 1.18 : 1.0,
                        duration: const Duration(milliseconds: 200),
                        child: Text(_emojis[i],
                            style: TextStyle(fontSize: selected ? 21 : 18)),
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _navLabels[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected ? selColor : idleColor,
                            fontSize: 9.2,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

}
