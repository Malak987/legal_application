import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_brand_config.dart';
import '../../services/user_cache_service.dart';
import '../../state/session_controller.dart';
import '../../state/session_scope.dart';
import '../home/homescreen.dart';
import '../onboarding/onboarding.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.maxInitialWait = const Duration(seconds: 12),
  });

  /// Bounded wait before offering Retry / Sign out actions while a session or
  /// its profile is still unresolved. Navigation never abandons an
  /// authenticated session to Onboarding: if a slow profile load completes
  /// after this wait, the session listener still routes straight to Home.
  final Duration maxInitialWait;

  @override
  SplashScreenState createState() => SplashScreenState();
}

class SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  SessionController? _session;
  Timer? _waitTimer;
  bool _routeScheduled = false;
  bool _didNavigate = false;
  bool _autoRetried = false;
  bool _offerRecoveryActions = false;
  bool _retrying = false;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _scaleAnimation = Tween<double>(
      begin: 0.96,
      end: 1.04,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    _controller.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_session != null) return;
    final session = SessionScope.read(context);
    _session = session;
    session.addListener(_onSessionChanged);
    _waitTimer = Timer(widget.maxInitialWait, () {
      if (!mounted || _didNavigate) return;
      setState(() => _offerRecoveryActions = true);
    });
    // Idempotent when bootstrapApp/MyApp already started the controller.
    // Deferred past mount/build because start() or an immediate
    // refreshProfile() can synchronously notify the SessionScope above us.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _didNavigate || !identical(_session, session)) return;
      session.start();
      _maybeAutoRetry(session);
    });
    _scheduleRouteCheck();
  }

  void _onSessionChanged() {
    if (!mounted || _didNavigate) return;
    final session = _session!;
    _maybeAutoRetry(session);
    _scheduleRouteCheck();
    setState(() {});
  }

  /// Preserves the single bounded profile-recovery attempt for an existing
  /// Auth session whose first profile read failed transiently. Unlike the old
  /// `.timeout(6s)` wrapper, the future is never abandoned: whenever it
  /// completes, [_onSessionChanged] observes `signedIn` and routes to Home.
  void _maybeAutoRetry(SessionController session) {
    if (_autoRetried ||
        session.isResolving ||
        session.isBusy ||
        session.isSignedIn ||
        session.isAuthCallbackFlow) {
      return;
    }
    if (session.user != null &&
        session.status == SessionStatus.profileUnavailable) {
      _autoRetried = true;
      unawaited(session.refreshProfile());
    }
  }

  void _scheduleRouteCheck() {
    if (_routeScheduled || _didNavigate || !mounted) return;
    _routeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _routeScheduled = false;
      _routeIfDecided();
    });
  }

  void _routeIfDecided() {
    if (!mounted || _didNavigate) return;
    final session = _session!;
    // MyApp owns password-recovery / invalid-recovery routing and replaces the
    // stack with ResetPasswordScreen.
    if (session.isAuthCallbackFlow) return;

    final Widget destination;
    if (session.isSignedIn) {
      destination = HomePage();
    } else if (!session.isResolving &&
        session.user == null &&
        session.status == SessionStatus.signedOut) {
      destination = const OnboardingScreen();
    } else {
      // Still restoring, OR an authenticated session whose profile is not yet
      // resolved: never strand this user on Onboarding/Login. Stay on Splash
      // (with bounded recovery actions) until signedIn or explicit sign-out.
      return;
    }

    _didNavigate = true;
    _waitTimer?.cancel();
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute<void>(builder: (_) => destination));
  }

  Future<void> _retryProfile() async {
    final session = _session!;
    // While initial token restoration is still running, currentUser may not be
    // installed yet; calling refreshProfile() then would misread it as signed
    // out. Wait for resolution or let the user explicitly sign out instead.
    if (_retrying || _signingOut || session.isResolving) return;
    setState(() => _retrying = true);
    try {
      await session.refreshProfile();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _signOut() async {
    if (_signingOut || _didNavigate) return;
    setState(() => _signingOut = true);
    final session = _session!;
    try {
      await session.signOut();
    } finally {
      if (mounted) {
        setState(() => _signingOut = false);
        _scheduleRouteCheck();
      }
    }
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    _session?.removeListener(_onSessionChanged);
    _controller.dispose();
    super.dispose();
  }

  /// Renders display-only cached labels with an explicit unverified warning.
  /// Never exposes role and never unlocks navigation or protected actions.
  Widget _buildUnverifiedPreview(
    BuildContext context,
    CachedProfilePreview preview,
  ) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final local = preview.cachedAt.toLocal();
    final date =
        '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    return Container(
      key: const ValueKey('unverified-profile-preview'),
      constraints: const BoxConstraints(maxWidth: 420),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.amber.withAlpha(24),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade300),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_off, color: Colors.amber.shade200, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isArabic
                  ? 'بيانات غير مؤكدة على الجهاز: ${preview.displayName} '
                      '(آخر تأكيد من الخادم: $date). لم يتم منح الوصول — '
                      'أعد المحاولة للتحقق من الخادم.'
                  : 'Unverified on-device info: ${preview.displayName} '
                      '(last server-confirmed $date). Access is not '
                      'verified — retry to confirm with the server.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final busy =
        _retrying ||
        _signingOut ||
        (session?.isResolving ?? true) ||
        (session?.isBusy ?? false);
    final showRecovery = _offerRecoveryActions && !_didNavigate;
    final canRetry =
        session != null &&
        !session.isResolving &&
        session.user != null &&
        !_retrying &&
        !_signingOut;

    return Scaffold(
      backgroundColor: AppBrandConfig.navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ScaleTransition(
                  scale: _scaleAnimation,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: [
                        BoxShadow(
                          color: AppBrandConfig.gold.withAlpha(55),
                          blurRadius: 28,
                          spreadRadius: 4,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Image.asset(
                        'assets/brand/logo.png',
                        width: 124,
                        height: 124,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  AppBrandConfig.appNameEn,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  AppBrandConfig.legalEntityAr,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.5,
                    color: AppBrandConfig.gold,
                  ),
                ),
                const SizedBox(height: 32),
                if (busy || !showRecovery)
                  const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppBrandConfig.gold,
                    ),
                  ),
                if (showRecovery) ...[
                  if (busy) const SizedBox(height: 18),
                  if (session?.status == SessionStatus.profileUnavailable &&
                      session?.unverifiedProfilePreview != null) ...[
                    _buildUnverifiedPreview(
                      context,
                      session!.unverifiedProfilePreview!,
                    ),
                    const SizedBox(height: 14),
                  ],
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Text(
                      session?.isResolving ?? false
                          ? 'Verifying your session is taking longer than '
                              'usual. You can keep waiting or sign out.'
                          : (session?.error?.trim().isNotEmpty ?? false)
                          ? session!.error!
                          : 'We could not load your profile yet. '
                              'Check your connection and retry.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        height: 1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed: canRetry ? _retryProfile : null,
                        child: Text(_retrying ? 'Retrying…' : 'Retry'),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white70),
                        ),
                        onPressed: _signingOut ? null : _signOut,
                        child: Text(_signingOut ? 'Signing out…' : 'Sign out'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
