// DOCS: docs/development-standards.md
// DOCS: docs/shared/router.md — update that file when you edit this one.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fsi_courier_app/core/auth/auth_provider.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';
import 'package:fsi_courier_app/features/permissions/providers/location_provider.dart';
import 'package:fsi_courier_app/features/permissions/providers/permissions_provider.dart';
import 'package:fsi_courier_app/features/permissions/permissions_gate.dart';
import 'package:fsi_courier_app/features/permissions/permissions_required_screen.dart';
import 'package:fsi_courier_app/features/auth/login_screen.dart';
import 'package:fsi_courier_app/features/auth/reset_password_screen.dart';
import 'package:fsi_courier_app/splash_screen.dart';
import 'package:fsi_courier_app/features/dashboard/dashboard_screen.dart';
import 'package:fsi_courier_app/features/delivery/delivery_status_list_screen.dart';
import 'package:fsi_courier_app/features/delivery/delivery_update_screen.dart';
import 'package:fsi_courier_app/features/dispatch/dispatch_eligibility_screen.dart';
import 'package:fsi_courier_app/features/dispatch/dispatch_list_screen.dart';
import 'package:fsi_courier_app/features/profile/profile_screen.dart';
import 'package:fsi_courier_app/features/profile/profile_edit_screen.dart';
import 'package:fsi_courier_app/features/profile/update_screen.dart';
import 'package:fsi_courier_app/features/scan/scan_screen.dart';
import 'package:fsi_courier_app/features/wallet/payout_detail_screen.dart';
import 'package:fsi_courier_app/features/wallet/payout_request_screen.dart';
import 'package:fsi_courier_app/features/sync/sync_screen.dart';
import 'package:fsi_courier_app/features/wallet/wallet_screen.dart';
import 'package:fsi_courier_app/features/initial_sync/initial_sync_screen.dart';
import 'package:fsi_courier_app/features/bagsakan/bagsakan_screen.dart';
import 'package:fsi_courier_app/features/bagsakan/bagsakan_form_screen.dart';
import 'package:fsi_courier_app/features/bagsakan/bagsakan_group_items_screen.dart';
import 'package:fsi_courier_app/features/error_logs/error_logs_screen.dart';
import 'package:fsi_courier_app/features/notifications/notifications_screen.dart';
import 'package:fsi_courier_app/features/legal/terms_screen.dart';
import 'package:fsi_courier_app/features/legal/privacy_screen.dart';
import 'package:fsi_courier_app/features/legal/user_guide_screen.dart';
import 'package:fsi_courier_app/features/report/report_issue_screen.dart';
import 'package:fsi_courier_app/shared/helpers/api_payload_helper.dart';
import 'package:fsi_courier_app/core/config.dart';
import 'package:fsi_courier_app/core/settings/debug_ui_provider.dart';
import 'package:fsi_courier_app/shared/router/router_keys.dart';
import 'package:fsi_courier_app/shared/widgets/bottom_nav_bar.dart';

final initialLocationProvider = Provider<String>((ref) => '/splash');

class _RouterNotifier extends ChangeNotifier {
  _RouterNotifier(Ref ref) {
    ref.listen<AuthState>(authProvider, (_, _) => notifyListeners());
    ref.listen<LocationState>(locationProvider, (_, _) => notifyListeners());
    ref.listen<ExtraPermissionsState>(
      extraPermissionsProvider,
      (_, _) => notifyListeners(),
    );
  }
}

// ── Transition helpers ───────────────────────────────────────────────────────

/// Builds a [CustomTransitionPage] with a smooth fade + full horizontal slide.
/// Designed specifically for bottom-nav transitions.
Page<T> _tabTransitionPage<T>({required LocalKey key, required Widget child}) {
  return CustomTransitionPage<T>(
    key: key,
    child: child,
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 320),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final slide = Tween<Offset>(
        begin: const Offset(1.0, 0.0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutQuart));

      return SlideTransition(
        position: slide,
        child: FadeTransition(opacity: animation, child: child),
      );
    },
  );
}

/// Builds a [CustomTransitionPage] for secondary screens (pushed routes).
/// Uses a prominent horizontal slide from the right.
Page<T> _page<T>({
  required LocalKey key,
  required Widget child,
  Object? extra,
}) {
  return CustomTransitionPage<T>(
    key: key,
    child: child,
    transitionDuration: const Duration(milliseconds: 320),
    reverseTransitionDuration: const Duration(milliseconds: 280),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      // If the route was navigated with an extra indicating a swipe direction,
      // perform a horizontal slide that matches the swipe (left/right).
      String? swipeDir;
      if (extra is Map) {
        final val = extra['_swipe'];
        if (val is String) swipeDir = val;
      }

      final Offset begin;
      if (swipeDir == 'right') {
        begin = const Offset(-1.0, 0.0); // coming from the left
      } else {
        begin = const Offset(1.0, 0.0); // default: slide in from the right
      }

      final slide = Tween<Offset>(
        begin: begin,
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutQuart));
      final fade = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(
          parent: animation,
          curve: const Interval(0.0, 0.6, curve: Curves.easeOut),
        ),
      );
      return FadeTransition(
        opacity: fade,
        child: SlideTransition(position: slide, child: child),
      );
    },
  );
}

// ── Persistent Layout Wrapper ───────────────────────────────────────────────

class ScaffoldWithNavBar extends StatefulWidget {
  const ScaffoldWithNavBar({required this.navigationShell, super.key});
  final StatefulNavigationShell navigationShell;

  @override
  State<ScaffoldWithNavBar> createState() => _ScaffoldWithNavBarState();
}

class _ScaffoldWithNavBarState extends State<ScaffoldWithNavBar> {
  @override
  Widget build(BuildContext context) {
    final currentIndex = widget.navigationShell.currentIndex;

    // CENTRAL: one [DsBrandBackdrop.shell] for Home / Bagsakan / Wallet / Profile.
    // Change preset in [DsBrandBackdropConfig.shell] — not per-screen.
    //
    // Nav is a Stack overlay (not Scaffold.bottomNavigationBar) so
    // [BackdropFilter] in DSGlassChrome actually samples tab content — the
    // scaffold bottom slot often composites as a solid slab on Android.
    // DsShellSystemUi keeps system nav bar on-brand (not pure black under glass).
    return DsShellSystemUi.wrap(
      context,
      child: Scaffold(
        extendBody: true,
        backgroundColor: DSColors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const DsBrandBackdrop(variant: DsBackdrop.shell),
            KeyedSubtree(
              key: ValueKey<int>(currentIndex),
              child: widget.navigationShell,
            ),
            // Floating glass nav — paints above content for real frost blur.
            AppBottomNavBar(navigationShell: widget.navigationShell),
          ],
        ),
      ),
    );
  }
}

// ── Router ────────────────────────────────────────────────────────────────────

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = _RouterNotifier(ref);
  ref.onDispose(notifier.dispose);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: ref.read(initialLocationProvider),
    refreshListenable: notifier,
    redirect: (context, state) async {
      final auth = ref.read(authProvider);
      final locationState = ref.read(locationProvider);
      final permsState = ref.read(extraPermissionsProvider);

      final path = state.uri.path;
      final isAuthRoute =
          path == '/login' || path == '/reset-password' || path == '/splash';
      final isUpdateRoute = path == '/update';
      final isLegalRoute = path == '/terms' || path == '/privacy';
      // Dev shortcuts (DEBUG chip): allow hard-to-reach onboarding / gate
      // screens while tools are on (terms, permissions, splash, etc.).
      final debugTools = ref.read(debugToolsProvider);
      final isDevPreviewRoute =
          debugTools &&
          (path == '/splash' ||
              path == '/login' ||
              path == '/terms' ||
              path == '/privacy' ||
              path == '/permissions-required' ||
              path == '/initial-sync' ||
              path == '/update' ||
              path == '/profile/edit');

      // Allow unauthenticated users to access auth routes
      if (!auth.isAuthenticated) {
        // DEBUG previews (terms, permissions, …) stay open without sign-in.
        if (isDevPreviewRoute) return null;
        if (!isAuthRoute && !isUpdateRoute) {
          return '/login';
        }
        return null;
      }

      // ── TERMS & CONDITIONS GATE ──
      // After auth, before anything else: ensure the courier has accepted T&C.
      // Dev preview routes skip so shortcuts stay usable mid-session.
      if (!isLegalRoute && !isAuthRoute && !isDevPreviewRoute) {
        final acceptedLastUpdated = await readAcceptedTermsLastUpdated();
        final currentLastUpdated = await currentTermsLastUpdated();
        if (acceptedLastUpdated != currentLastUpdated) {
          return '/terms';
        }
      }

      // ── GLOBAL PERMISSIONS GUARD (location → camera → notifications) ──
      // REGRESSION: do NOT wrap this in `!isDevPreviewRoute`. Preview may skip
      // *forcing* other routes onto the gate, but once the user is ON the gate
      // and all grants succeed, we always leave (see permissions_gate.dart).
      final allPermsReady = locationState.isReady && permsState.isReady;
      if (path == '/permissions-required') {
        final next = nextRouteAfterPermissions(
          locationReady: locationState.isReady,
          permissionsReady: permsState.isReady,
          initialSyncCompleted: auth.initialSyncCompleted,
        );
        if (next != null) return next;
        // Not ready yet — stay on the gate.
        return null;
      }
      if (shouldForcePermissionsGate(
        allReady: allPermsReady,
        isDevPreviewRoute: isDevPreviewRoute,
        path: path,
      )) {
        return '/permissions-required';
      }

      // Authenticated users leave auth routes — except DEBUG previews
      // (splash / login) so the onboarding chrome can be reviewed in-app.
      if (auth.isAuthenticated && isAuthRoute && !isDevPreviewRoute) {
        return '/dashboard';
      }

      // ── INITIAL SYNC GUARD ──
      if (!auth.initialSyncCompleted &&
          path != '/initial-sync' &&
          !isLegalRoute &&
          !isDevPreviewRoute) {
        return '/initial-sync';
      }
      // Allow re-open via DEBUG shortcut even after sync completed.
      if (auth.initialSyncCompleted && path == '/initial-sync' && !debugTools) {
        return '/dashboard';
      }

      // Profile edit is always available for authenticated couriers
      // ([kEnableProfileEdit] is permanently on).

      if (path == '/') return '/dashboard';
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const SplashScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/initial-sync',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const InitialSyncScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/permissions-required',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const PermissionsRequiredScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const LoginScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/reset-password',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const ResetPasswordScreen(authenticatedMode: false),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/update',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const UpdateScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/change-password',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const ResetPasswordScreen(authenticatedMode: true),
          extra: state.extra,
        ),
      ),
      // ── Main Shell (Persistent Tabs) ───────────────────────────────────────
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return ScaffoldWithNavBar(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                pageBuilder: (_, state) => _tabTransitionPage(
                  key: state.pageKey,
                  child: const DashboardScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/bagsakan',
                pageBuilder: (_, state) => _tabTransitionPage(
                  key: state.pageKey,
                  child: const BagsakanScreen(),
                ),
                routes: [
                  GoRoute(
                    path: 'create',
                    parentNavigatorKey: rootNavigatorKey,
                    pageBuilder: (_, state) => _page(
                      key: state.pageKey,
                      child: const BagsakanFormScreen(),
                      extra: state.extra,
                    ),
                  ),
                  GoRoute(
                    path: 'edit/:groupId',
                    parentNavigatorKey: rootNavigatorKey,
                    pageBuilder: (_, state) {
                      final id = int.tryParse(
                        state.pathParameters['groupId'] ?? '',
                      );
                      return _page(
                        key: state.pageKey,
                        child: BagsakanFormScreen(groupId: id),
                        extra: state.extra,
                      );
                    },
                  ),
                  GoRoute(
                    path: 'group/:groupId',
                    parentNavigatorKey: rootNavigatorKey,
                    pageBuilder: (_, state) {
                      final id =
                          int.tryParse(state.pathParameters['groupId'] ?? '') ??
                          0;
                      return _page(
                        key: state.pageKey,
                        child: BagsakanGroupItemsScreen(groupId: id),
                        extra: state.extra,
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/wallet',
                pageBuilder: (_, state) => _tabTransitionPage(
                  key: state.pageKey,
                  child: const WalletScreen(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                pageBuilder: (_, state) => _tabTransitionPage(
                  key: state.pageKey,
                  child: const ProfileScreen(),
                ),
              ),
            ],
          ),
        ],
      ),

      // ── Unified scan ──────────────────────────────────────────────────────
      GoRoute(
        path: '/scan',
        pageBuilder: (_, state) {
          final extra = state.extra as Map<String, dynamic>? ?? {};
          final ScanMode mode;
          if (extra['mode'] == 'dispatch') {
            mode = ScanMode.dispatch;
          } else if (extra['mode'] == 'bagsakan') {
            mode = ScanMode.bagsakan;
          } else {
            mode = ScanMode.pod;
          }
          return _page(
            key: state.pageKey,
            child: ScanScreen(mode: mode),
            extra: state.extra,
          );
        },
      ),

      GoRoute(
        path: '/dispatches',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const DispatchListScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/dispatches/eligibility',
        pageBuilder: (_, state) {
          final extra = asStringDynamicMap(state.extra);
          // eligibility_response is fetched before navigation in notifications_screen
          final response = extra.containsKey('eligibility_response')
              ? asStringDynamicMap(extra['eligibility_response'])
              : <String, dynamic>{};
          return _page(
            key: state.pageKey,
            child: DispatchEligibilityScreen(
              dispatchCode:
                  (extra['dispatch_code'] ??
                          state.uri.queryParameters['dispatch_code'] ??
                          '')
                      .toString(),
              eligibilityResponse: response,
              autoAccept: extra['auto_accept'] == true,
              skipPinDialog: extra['skip_accept_modal'] == true,
              showFullCode: extra['show_full_code'] == true,
            ),
            extra: state.extra,
          );
        },
      ),
      GoRoute(
        path: '/deliveries',
        pageBuilder: (_, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final initialSearch = extra?['initialSearch'] as String?;
          return _page(
            key: state.pageKey,
            child: DeliveryStatusListScreen(
              status: 'FOR_DELIVERY',
              title: 'Deliveries',
              initialSearch: initialSearch,
            ),
            extra: state.extra,
          );
        },
      ),
      GoRoute(
        path: '/deliveries/:barcode/update',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: DeliveryUpdateScreen(
            barcode: state.pathParameters['barcode']!,
          ),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/delivered',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const DeliveryStatusListScreen(
            status: 'delivered',
            title: 'Delivered',
          ),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/failed-deliveries',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const DeliveryStatusListScreen(
            status: 'FAILED_DELIVERY',
            title: 'Failed Deliveries',
          ),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/misrouted',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const DeliveryStatusListScreen(
            status: kStatusMisrouted,
            title: 'Misrouted',
          ),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/sync',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const SyncScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/notifications',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const NotificationsScreen(),
          extra: state.extra,
        ),
      ),

      GoRoute(
        path: '/wallet/request',
        pageBuilder: (_, state) {
          final extra = state.extra;
          return _page(
            key: state.pageKey,
            child: PayoutRequestScreen(
              isConsolidation: extra is Map && extra['consolidate'] == true,
            ),
            extra: state.extra,
          );
        },
      ),
      GoRoute(
        path: '/wallet/:reference',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: PayoutDetailScreen(
            reference: state.pathParameters['reference'] ?? '',
          ),
          extra: state.extra,
        ),
      ),

      GoRoute(
        path: '/profile/edit',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const ProfileEditScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/error-logs',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const ErrorLogsScreen(),
          extra: state.extra,
        ),
      ),

      // ── Legal ──────────────────────────────────────────────────────────
      GoRoute(
        path: '/terms',
        pageBuilder: (_, state) {
          final viewOnly = state.uri.queryParameters['mode'] == 'view';
          return _page(
            key: state.pageKey,
            child: TermsScreen(viewOnly: viewOnly),
            extra: state.extra,
          );
        },
      ),
      GoRoute(
        path: '/privacy',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const PrivacyScreen(),
          extra: state.extra,
        ),
      ),
      GoRoute(
        path: '/user-guide',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const UserGuideScreen(),
          extra: state.extra,
        ),
      ),

      // ── Report ─────────────────────────────────────────────────────────
      GoRoute(
        path: '/report',
        pageBuilder: (_, state) => _page(
          key: state.pageKey,
          child: const ReportIssueScreen(),
          extra: state.extra,
        ),
      ),
    ],
  );
});
