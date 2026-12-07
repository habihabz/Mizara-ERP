import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class NavigationService {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static BuildContext? get currentContext => navigatorKey.currentContext;

  static bool _isRedirecting = false;

  /// Redirects the user to the login screen when session expires.
  /// Debounced to avoid duplicate transitions if multiple calls fail with 401 at the same time.
  static void navigateToLogin({
    String reason = 'Your session has timed out. Please sign in again.',
  }) {
    if (_isRedirecting) return;
    _isRedirecting = true;

    // Reset lock after navigation settles
    Future.delayed(const Duration(seconds: 3), () {
      _isRedirecting = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = navigatorKey.currentState;
      if (state == null) return;

      // Navigate to /login and clear entire backstack
      state.pushNamedAndRemoveUntil(
        '/login',
        (route) => false,
      );

      // Display floating notification on the login screen
      final context = navigatorKey.currentContext;
      if (context != null) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(
                  Icons.timer_off_outlined,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    reason,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            backgroundColor: AppTheme.danger,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    });
  }
}
