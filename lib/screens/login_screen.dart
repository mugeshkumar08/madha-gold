// lib/screens/login_screen.dart

import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../core/app_config.dart';
import '../providers/app_provider.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/gold_button.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  late AnimationController _orbCtrl;
  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  final _storage = StorageService();

  Uri _buildUri(String path) {
    final base = AppConfig.baseUrl.endsWith('/')
        ? AppConfig.baseUrl.substring(0, AppConfig.baseUrl.length - 1)
        : AppConfig.baseUrl;
    final p = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$base$p');
  }

  Map<String, dynamic> _safeJsonMap(String raw) {
    if (raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return const {};
    } catch (_) {
      return const {};
    }
  }

  String? _extractTokenFromMap(Map<String, dynamic> m) {
    final direct = (m['token'] ??
        m['accessToken'] ??
        m['access_token'] ??
        m['authToken'] ??
        m['auth_token'] ??
        m['sessionToken'] ??
        m['session_token'] ??
        m['jwt'] ??
        m['jwtToken'] ??
        m['bearerToken']);
    if (direct != null && direct.toString().trim().isNotEmpty) {
      return direct.toString().trim();
    }
    for (final v in m.values) {
      if (v is Map<String, dynamic>) {
        final nested = _extractTokenFromMap(v);
        if (nested != null && nested.isNotEmpty) return nested;
      } else if (v is List) {
        for (final item in v) {
          if (item is Map<String, dynamic>) {
            final nested = _extractTokenFromMap(item);
            if (nested != null && nested.isNotEmpty) return nested;
          }
        }
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _orbCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat(reverse: true);

    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();

    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _orbCtrl.dispose();
    _fadeCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final user = _userCtrl.text.trim();
    final pass = _passCtrl.text;
    if (user.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Please enter email and password.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      http.Response? res;
      Map<String, dynamic> body = const {};
      String? lastError;
      for (final path in AppConfig.loginPaths) {
        final tryRes = await http.post(
          _buildUri(path),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'email': user,
            'password': pass,
          }),
        );
        final tryBody = _safeJsonMap(tryRes.body);
        if (tryRes.statusCode >= 200 && tryRes.statusCode < 300) {
          res = tryRes;
          body = tryBody;
          break;
        }
        final msg = (tryBody['message'] ?? tryBody['error'] ?? '').toString();
        lastError = msg.isEmpty ? null : msg;
        // Continue only when route is missing; for other errors stop immediately.
        final routeMissing = tryRes.statusCode == 404 &&
            (msg.toLowerCase().contains('route') ||
                msg.toLowerCase().contains('not found'));
        if (!routeMissing) {
          res = tryRes;
          body = tryBody;
          break;
        }
      }

      if (res == null) {
        if (mounted) {
          setState(() => _error = lastError ?? 'Login endpoint not found.');
        }
        return;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final msg = (body['message'] ?? body['error'] ?? 'Login failed')
            .toString();
        if (mounted) setState(() => _error = msg);
        return;
      }

      final data = body['data'];
      final dataMap = data is Map<String, dynamic> ? data : const <String, dynamic>{};
      final admin = dataMap['admin'];
      final adminMap = admin is Map<String, dynamic> ? admin : const <String, dynamic>{};
      // Prefer a human name for the home greeting — never fall back to email here.
      final serverName = (adminMap['name'] ??
              dataMap['name'] ??
              body['name'] ??
              body['user']?['name'])
          ?.toString()
          .trim();
      final displayName = (serverName != null &&
              serverName.isNotEmpty &&
              !serverName.contains('@'))
          ? serverName
          : 'Admin';
      String? token = _extractTokenFromMap(body);
      if (token == null || token.isEmpty) {
        final authHeader =
            res.headers['authorization'] ?? res.headers['Authorization'];
        if (authHeader != null && authHeader.trim().isNotEmpty) {
          token = authHeader.toLowerCase().startsWith('bearer ')
              ? authHeader.substring(7).trim()
              : authHeader.trim();
        }
      }

      await _storage.saveLogin(displayName);
      if (token != null && token.trim().isNotEmpty) {
        await _storage.saveAuthToken(token.trim());
      } else {
        if (mounted) {
          setState(() => _error = 'Login succeeded but token missing in response.');
        }
        return;
      }
      if (!mounted) return;
      context.read<AppProvider>().setUser(displayName);
      await context.read<AppProvider>().init();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          pageBuilder: (_, a, __) => const HomeScreen(),
          transitionsBuilder: (_, a, __, child) =>
              FadeTransition(opacity: a, child: child),
          transitionDuration: const Duration(milliseconds: 500),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to login. Please check internet/API.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgBase,
      body: Stack(
        children: [
          // Animated orbs
          _AnimatedOrb(ctrl: _orbCtrl, color: AppColors.gold400, size: 400,
              top: -120, left: -120, dx: 30, dy: 30),
          _AnimatedOrb(ctrl: _orbCtrl, color: const Color(0xFF6040CC), size: 280,
              bottom: -80, right: -80, dx: -20, dy: -20),
          _AnimatedOrb(ctrl: _orbCtrl, color: AppColors.gold600, size: 200,
              top: 200, right: 40, dx: 15, dy: -15),

          // Main content
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: FadeTransition(
                    opacity: _fadeAnim,
                    child: SlideTransition(
                      position: _slideAnim,
                      child: Column(
                        children: [
                          _buildLogo(),
                          const SizedBox(height: 36),
                          _buildCard(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLogo() {
    return Column(
      children: [
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [AppColors.gold200, AppColors.gold400, AppColors.gold600],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.gold400.withOpacity(0.5),
                blurRadius: 24,
                spreadRadius: -4,
              ),
            ],
          ),
          child: Center(
            child: Image.asset('assets/logo/logo.png', width: 68, height: 68, fit: BoxFit.contain),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Madha Jewellers',
          style: GoogleFonts.playfairDisplay(
            fontSize: 30,
            fontWeight: FontWeight.w700,
            foreground: Paint()
              ..shader = const LinearGradient(
                colors: [AppColors.gold200, AppColors.gold400, AppColors.gold600],
              ).createShader(const Rect.fromLTWH(0, 0, 300, 40)),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'GOLD JEWELLERY FINANCE',
          style: TextStyle(
            color: AppColors.textMuted,
            fontSize: 11,
            letterSpacing: 3,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildCard() {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.borderGold, width: 1),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold400.withOpacity(0.1),
            blurRadius: 40,
            spreadRadius: -8,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Welcome Back',
              style: GoogleFonts.playfairDisplay(
                fontSize: 24,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              )),
          const SizedBox(height: 4),
          const Text('Sign in to manage your shop finances',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
          const SizedBox(height: 24),

          // Error
          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.red.withOpacity(0.35)),
              ),
              child: Row(
                children: [
                  const Text('⚠️'),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_error!,
                        style: const TextStyle(
                            color: AppColors.red, fontSize: 13)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          _buildField(
            label: 'EMAIL',
            controller: _userCtrl,
            hint: 'Enter your email',
            icon: Icons.email_outlined,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 16),

          // Password
          _buildField(
            label: 'PASSWORD',
            controller: _passCtrl,
            hint: 'Enter password',
            icon: Icons.lock_outline_rounded,
            obscure: _obscure,
            suffix: IconButton(
              icon: Icon(
                _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                color: AppColors.textMuted, size: 20,
              ),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
          const SizedBox(height: 24),

          GoldButton(
            label: 'Sign In',
            icon: Icons.login_rounded,
            isLoading: _loading,
            onTap: _loading ? null : _login,
          ),

        ],
      ),
    );
  }

  Widget _buildField({
    required String label,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboardType,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2)),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboardType,
          autocorrect: false,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
          onSubmitted: (_) => _login(),
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: Icon(icon, size: 19),
            suffixIcon: suffix,
          ),
        ),
      ],
    );
  }
}

class _AnimatedOrb extends StatelessWidget {
  final AnimationController ctrl;
  final Color color;
  final double size;
  final double? top, left, bottom, right;
  final double dx, dy;

  const _AnimatedOrb({
    required this.ctrl,
    required this.color,
    required this.size,
    this.top, this.left, this.bottom, this.right,
    this.dx = 0, this.dy = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top, left: left, bottom: bottom, right: right,
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (_, __) => Transform.translate(
          offset: Offset(dx * ctrl.value, dy * ctrl.value),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [color.withOpacity(0.2), Colors.transparent],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
