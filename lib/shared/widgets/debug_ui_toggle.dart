// DOCS: docs/development-standards.md
// DOCS: docs/core/settings.md — update that file when you edit this one.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fsi_courier_app/core/auth/auth_provider.dart';
import 'package:fsi_courier_app/core/providers/connectivity_provider.dart';
import 'package:fsi_courier_app/core/services/app_version_service.dart';
import 'package:fsi_courier_app/core/services/runtime_environment_service.dart';
import 'package:fsi_courier_app/core/settings/app_settings.dart';
import 'package:fsi_courier_app/core/settings/dashboard_feel_provider.dart';
import 'package:fsi_courier_app/core/settings/debug_ui_provider.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';
import 'package:fsi_courier_app/shared/router/router_keys.dart';

/// Floating chip: opens develop shortcuts. Mounted from [MaterialApp.builder].
///
/// Visibility follows [debugToolsProvider] (not [showDebugUiProvider]) so the
/// chip still appears when chrome is off — including release + developer mode
/// with a previously hidden preference.
///
/// High-contrast solid pill (not glass) so it reads clearly above any screen.
/// Fixed footprint so DEBUG / UI labels never reflow the hit target. Drag to
/// park it anywhere on screen (clamped to safe area); tap opens shortcuts.
///
/// **Navigator note:** this widget is a *sibling* of the router `child` inside
/// `MaterialApp.builder`, so it has no Navigator ancestor. Sheets and route
/// jumps must use [rootNavigatorKey] (not the chip's own context).
class DebugUiToggle extends ConsumerStatefulWidget {
  const DebugUiToggle({super.key});

  /// Icon + "DEBUG" label; same size when label is "UI".
  static const double chipWidth = DSSpacing.huge + DSSpacing.lg; // 88

  /// Comfortable 40dp tap target that still reads as a compact badge.
  static const double chipHeight = DSSpacing.xl + DSSpacing.sm; // 40

  @override
  ConsumerState<DebugUiToggle> createState() => _DebugUiToggleState();
}

class _DebugUiToggleState extends ConsumerState<DebugUiToggle> {
  /// Top-left of chip in the full-screen [Stack]. Null until first drag or
  /// first layout uses the default corner.
  Offset? _pos;
  bool _dragging = false;

  Offset _defaultPos(MediaQueryData mq) =>
      Offset(DSSpacing.sm + mq.padding.left, mq.padding.top + DSSpacing.sm);

  Offset _clamp(Offset pos, Size size, EdgeInsets padding) {
    final minX = padding.left;
    final minY = padding.top;
    final maxX = size.width - DebugUiToggle.chipWidth - padding.right;
    final maxY = size.height - DebugUiToggle.chipHeight - padding.bottom;
    return Offset(
      pos.dx.clamp(minX, maxX < minX ? minX : maxX),
      pos.dy.clamp(minY, maxY < minY ? minY : maxY),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tools = ref.watch(debugToolsProvider);
    if (!tools) return const SizedBox.shrink();

    final chromeOn = ref.watch(debugUiProvider);
    final label = chromeOn ? 'DEBUG' : 'UI';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Solid high-contrast fill — deliberately not glass so it never blends
    // into frosted headers / maps / brand surfaces underneath.
    final Color fill;
    final Color border;
    final Color foreground;
    final Color glow;
    if (chromeOn) {
      fill = DSColors.warning;
      border = DSColors.warningText.withValues(alpha: isDark ? 0.35 : 0.28);
      foreground = DSColors.warningText;
      glow = DSColors.warning;
    } else {
      fill = isDark ? DSColors.cardElevatedDark : DSColors.white;
      border = isDark
          ? DSColors.white.withValues(alpha: 0.22)
          : DSColors.black.withValues(alpha: 0.12);
      foreground = isDark ? DSColors.labelPrimaryDark : DSColors.labelPrimary;
      glow = isDark ? DSColors.white : DSColors.black;
    }

    final mq = MediaQuery.of(context);
    final pos = _clamp(_pos ?? _defaultPos(mq), mq.size, mq.padding);

    return Positioned(
      left: pos.dx,
      top: pos.dy,
      child: GestureDetector(
        onPanStart: (_) {
          HapticFeedback.selectionClick();
          setState(() {
            _dragging = true;
            // Seed from rendered pos so first delta is relative to default.
            _pos ??= pos;
          });
        },
        onPanUpdate: (details) {
          setState(() {
            final next = (_pos ?? pos) + details.delta;
            _pos = _clamp(next, mq.size, mq.padding);
          });
        },
        onPanEnd: (_) => setState(() => _dragging = false),
        onPanCancel: () => setState(() => _dragging = false),
        onTap: () {
          HapticFeedback.selectionClick();
          _openDevShortcuts(ref);
        },
        child: AnimatedScale(
          duration: DSAnimations.dFast,
          scale: _dragging ? 1.06 : 1,
          child: AnimatedOpacity(
            duration: DSAnimations.dFast,
            opacity: _dragging ? 0.96 : 1,
            child: Container(
              width: DebugUiToggle.chipWidth,
              height: DebugUiToggle.chipHeight,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: DSStyles.fullRadius,
                border: Border.all(color: border, width: DSStyles.strokeWidth),
                boxShadow: [
                  // Colored glow so the pill "lifts" off any background.
                  BoxShadow(
                    color: glow.withValues(
                      alpha: chromeOn
                          ? (isDark ? 0.55 : 0.42)
                          : (isDark ? 0.28 : 0.16),
                    ),
                    blurRadius: DSSpacing.lg,
                    spreadRadius: 0.5,
                    offset: const Offset(0, DSSpacing.sm),
                  ),
                  // Soft depth under the glow.
                  BoxShadow(
                    color: DSColors.black.withValues(
                      alpha: isDark ? 0.45 : 0.18,
                    ),
                    blurRadius: DSSpacing.md,
                    offset: const Offset(0, DSSpacing.xs + 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    chromeOn
                        ? Icons.bug_report_rounded
                        : Icons.visibility_off_rounded,
                    size: DSIconSize.sm,
                    color: foreground,
                  ),
                  const SizedBox(width: DSSpacing.xs),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    // Floating chrome (MaterialApp.builder Stack) can inherit a
                    // DefaultTextStyle decoration → yellow double underline under
                    // the label. Force none (same fix as profile overlay toast).
                    style: DSTypography.label(color: foreground).copyWith(
                      fontSize: DSTypography.sizeSm,
                      fontWeight: FontWeight.w800,
                      letterSpacing: DSTypography.lsWide,
                      height: DSStyles.heightTight,
                      decoration: TextDecoration.none,
                      decorationColor: DSColors.transparent,
                      decorationThickness: 0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Context *under* the app [Navigator] (overlay), not the Navigator itself.
///
/// [GlobalKey.currentContext] on a Navigator key is the Navigator widget's
/// own element. [Navigator.of] only walks *ancestors*, so that context cannot
/// push/pop. Overlay is a descendant — sheets and [GoRouter] work from there.
BuildContext? _navHostContext() {
  final nav = rootNavigatorKey.currentState;
  if (nav == null) return null;
  // Prefer overlay (child of Navigator); fall back to any mounted nav context
  // that already has an ancestor Navigator (e.g. unit-test hosts).
  final overlayCtx = nav.overlay?.context;
  if (overlayCtx != null && overlayCtx.mounted) return overlayCtx;
  final ctx = rootNavigatorKey.currentContext;
  if (ctx != null && ctx.mounted && Navigator.maybeOf(ctx) != null) {
    return ctx;
  }
  return null;
}

void _go(String location) {
  final ctx = _navHostContext();
  if (ctx == null) return;
  GoRouter.of(ctx).go(location);
}

/// Chip sits *above* the navigator in [MaterialApp.builder], so it stays
/// tappable while a modal is open. Guard so sheets never stack; second tap
/// closes the open sheet instead.
bool _devSheetOpen = false;

/// Test helper — module flag survives widget tree dispose across tests.
@visibleForTesting
void debugResetDevShortcutsSheetGate() {
  _devSheetOpen = false;
}

void _openDevShortcuts(WidgetRef ref) {
  final sheetHost = _navHostContext();
  if (sheetHost == null) {
    // Navigator / overlay not ready yet (very early boot).
    debugPrint('[DebugUiToggle] no Navigator host context for sheet');
    return;
  }

  final nav = Navigator.of(sheetHost, rootNavigator: true);

  // Already open → pop (toggle). Do not push another sheet.
  if (_devSheetOpen) {
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    // Stale flag (e.g. route disposed without whenComplete) — recover.
    _devSheetOpen = false;
  }

  _devSheetOpen = true;
  showModalBottomSheet<void>(
    context: sheetHost,
    useRootNavigator: true,
    backgroundColor: DSColors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) => const _DevShortcutsSheet(),
  ).whenComplete(() {
    _devSheetOpen = false;
  });
}

/// Live sheet body — watches theme / chrome / feel so toggles update in place.
class _DevShortcutsSheet extends ConsumerWidget {
  const _DevShortcutsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chromeOn = ref.watch(debugUiProvider);
    final newFeel = ref.watch(dashboardFeelProvider);
    final authed = ref.watch(authProvider.select((s) => s.isAuthenticated));
    final themeMode = ref.watch(authProvider.select((s) => s.themeMode));
    final connection = ref.watch(connectionStatusProvider);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? DSColors.cardElevatedDark : DSColors.cardLight;
    final label = isDark ? DSColors.labelPrimaryDark : DSColors.labelPrimary;
    final muted = isDark
        ? DSColors.labelSecondaryDark
        : DSColors.labelSecondary;
    final dividerColor = isDark
        ? DSColors.separatorDark
        : DSColors.separatorLight;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          DSSpacing.md,
          DSSpacing.sm,
          DSSpacing.md,
          DSSpacing.md,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(DSStyles.radiusSheet),
            border: Border.all(
              color: isDark
                  ? DSColors.white.withValues(alpha: 0.08)
                  : DSColors.separatorLight,
              width: DSStyles.borderWidth,
            ),
          ),
          // Content grows (env panel + toggles + routes) — scroll on short screens.
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.88,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DSSpacing.md,
                      DSSpacing.md,
                      DSSpacing.md,
                      DSSpacing.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'DEV SHORTCUTS',
                          style: DSTypography.label(color: muted).copyWith(
                            fontSize: DSTypography.sizeXs,
                            fontWeight: FontWeight.w800,
                            letterSpacing: DSTypography.lsNone,
                          ),
                        ),
                        DSSpacing.hXs,
                        Text(
                          'Environment, layout toggles, hard-to-reach screens',
                          style: DSTypography.caption(
                            color: muted,
                          ).copyWith(fontSize: DSTypography.sizeSm),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: DSStyles.borderWidth,
                    thickness: DSStyles.borderWidth,
                    color: dividerColor,
                  ),
                  _DevEnvPanel(
                    isDark: isDark,
                    label: label,
                    muted: muted,
                    connection: connection,
                  ),
                  Divider(
                    height: DSStyles.borderWidth,
                    thickness: DSStyles.borderWidth,
                    color: dividerColor,
                  ),
                  // Same New Feel control as Profile — live layout switch.
                  _DevToggleRow(
                    icon: Icons.auto_awesome_rounded,
                    iconColor: DSColors.gold,
                    title: 'New Feel dashboard',
                    subtitle: newFeel
                        ? 'Premium layout · on'
                        : 'Classic layout · off',
                    value: newFeel,
                    labelColor: label,
                    mutedColor: muted,
                    onChanged: (v) async {
                      HapticFeedback.selectionClick();
                      ref.read(dashboardFeelProvider.notifier).setValue(v);
                      await ref.read(appSettingsProvider).setDashboardFeel(v);
                    },
                  ),
                  Divider(
                    height: DSStyles.borderWidth,
                    thickness: DSStyles.borderWidth,
                    color: dividerColor,
                  ),
                  // Same Light / System / Dark control as Profile.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DSSpacing.md,
                      DSSpacing.sm,
                      DSSpacing.md,
                      DSSpacing.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.palette_outlined,
                              size: DSIconSize.md,
                              color: DSColors.pending,
                            ),
                            DSSpacing.wSm,
                            Text(
                              'Theme',
                              style: DSTypography.body(color: label).copyWith(
                                fontWeight: FontWeight.w600,
                                fontSize: DSTypography.sizeMd,
                              ),
                            ),
                          ],
                        ),
                        DSSpacing.hXs,
                        Text(
                          'Light, dark, or system default',
                          style: DSTypography.caption(
                            color: muted,
                          ).copyWith(fontSize: DSTypography.sizeSm),
                        ),
                        DSSpacing.hSm,
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<ThemeMode>(
                            showSelectedIcon: false,
                            // Same segments as Profile — labels only, no icons.
                            segments: const [
                              ButtonSegment(
                                value: ThemeMode.light,
                                label: Text('Light'),
                              ),
                              ButtonSegment(
                                value: ThemeMode.system,
                                label: Text('System'),
                              ),
                              ButtonSegment(
                                value: ThemeMode.dark,
                                label: Text('Dark'),
                              ),
                            ],
                            selected: {themeMode},
                            style: ButtonStyle(
                              textStyle: WidgetStateProperty.all(
                                DSTypography.button().copyWith(
                                  fontWeight: FontWeight.w600,
                                  fontSize: DSTypography.sizeSm,
                                  letterSpacing: DSTypography.lsNone,
                                ),
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            onSelectionChanged: (modes) {
                              if (modes.isEmpty) return;
                              HapticFeedback.selectionClick();
                              ref
                                  .read(authProvider.notifier)
                                  .setThemeMode(modes.first);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: DSStyles.borderWidth,
                    thickness: DSStyles.borderWidth,
                    color: dividerColor,
                  ),
                  _DevShortcutTile(
                    icon: chromeOn
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    label: chromeOn ? 'Hide debug chrome' : 'Show debug chrome',
                    subtitle: 'Toggle labels / API panels on screens',
                    enabled: true,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () async {
                      Navigator.of(context).pop();
                      await ref.read(debugUiProvider.notifier).toggle();
                    },
                  ),
                  Divider(
                    height: DSStyles.borderWidth,
                    thickness: DSStyles.borderWidth,
                    color: dividerColor,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DSSpacing.md,
                      DSSpacing.sm,
                      DSSpacing.md,
                      DSSpacing.xs,
                    ),
                    child: Text(
                      'ONBOARDING / GATES',
                      style: DSTypography.label(color: muted).copyWith(
                        fontSize: DSTypography.sizeXs,
                        fontWeight: FontWeight.w800,
                        letterSpacing: DSTypography.lsWide,
                      ),
                    ),
                  ),
                  _DevShortcutTile(
                    icon: Icons.auto_awesome_motion_rounded,
                    label: 'Splash screen',
                    subtitle: 'Cold start / brand gate',
                    enabled: true,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () {
                      Navigator.of(context).pop();
                      _go('/splash');
                    },
                  ),
                  _DevShortcutTile(
                    icon: Icons.login_rounded,
                    label: 'Login',
                    subtitle: 'Sign-in screen (preview)',
                    enabled: true,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () {
                      Navigator.of(context).pop();
                      _go('/login');
                    },
                  ),
                  _DevShortcutTile(
                    icon: Icons.gavel_rounded,
                    label: 'Terms & conditions',
                    subtitle: 'Acceptance gate after sign-in',
                    enabled: true,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () {
                      Navigator.of(context).pop();
                      _go('/terms');
                    },
                  ),
                  _DevShortcutTile(
                    icon: Icons.privacy_tip_outlined,
                    label: 'Privacy policy',
                    subtitle: 'Legal document screen',
                    enabled: true,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () {
                      Navigator.of(context).pop();
                      _go('/privacy');
                    },
                  ),
                  _DevShortcutTile(
                    icon: Icons.shield_moon_rounded,
                    label: 'Permissions',
                    subtitle: 'Location, camera, notifications gate',
                    enabled: true,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () {
                      Navigator.of(context).pop();
                      _go('/permissions-required');
                    },
                  ),
                  _DevShortcutTile(
                    icon: Icons.sync_rounded,
                    label: 'Initial sync',
                    subtitle: authed
                        ? 'Post-login bootstrap gate'
                        : 'Sign in required',
                    enabled: authed,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () {
                      Navigator.of(context).pop();
                      _go('/initial-sync');
                    },
                  ),
                  _DevShortcutTile(
                    icon: Icons.system_update_rounded,
                    label: 'App update',
                    subtitle: 'Force / optional update screen',
                    enabled: true,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () {
                      Navigator.of(context).pop();
                      _go('/update');
                    },
                  ),
                  Divider(
                    height: DSStyles.borderWidth,
                    thickness: DSStyles.borderWidth,
                    color: dividerColor,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      DSSpacing.md,
                      DSSpacing.sm,
                      DSSpacing.md,
                      DSSpacing.xs,
                    ),
                    child: Text(
                      'OTHER',
                      style: DSTypography.label(color: muted).copyWith(
                        fontSize: DSTypography.sizeXs,
                        fontWeight: FontWeight.w800,
                        letterSpacing: DSTypography.lsWide,
                      ),
                    ),
                  ),
                  _DevShortcutTile(
                    icon: Icons.manage_accounts_rounded,
                    label: 'Edit profile',
                    subtitle: authed ? 'Profile edit form' : 'Sign in required',
                    enabled: authed,
                    labelColor: label,
                    mutedColor: muted,
                    onTap: () {
                      Navigator.of(context).pop();
                      _go('/profile/edit');
                    },
                  ),
                  DSSpacing.hSm,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clear environment snapshot — only facts you need while debugging.
///
/// Shows **where requests go**, **whether the server answers**, **app version**,
/// and a plain-English build/mode line. No package-id / flag jargon.
class _DevEnvPanel extends StatelessWidget {
  const _DevEnvPanel({
    required this.isDark,
    required this.label,
    required this.muted,
    required this.connection,
  });

  final bool isDark;
  final Color label;
  final Color muted;
  final ConnectionStatus connection;

  @override
  Widget build(BuildContext context) {
    final runtime = RuntimeEnvironmentService.instance;
    final apiUrl = runtime.activeApiBaseUrl;
    final uri = Uri.tryParse(apiUrl);
    final host = (uri != null && uri.host.isNotEmpty) ? uri.host : apiUrl;
    final path = uri?.path ?? '';
    final scheme = uri?.scheme ?? '';
    final port = uri != null && uri.hasPort ? ':${uri.port}' : '';

    final isDevMode = runtime.isDeveloperMode;
    // Plain English — not cryptic chips that look like domains or flags.
    final buildWord = kReleaseMode
        ? 'Release build'
        : kProfileMode
        ? 'Profile build'
        : 'Debug build';
    final modeWord = isDevMode ? 'Developer mode' : 'Production mode';

    final (connLabel, connColor, connIcon) = switch (connection) {
      ConnectionStatus.online => (
        'Reachable',
        DSColors.success,
        Icons.cloud_done_rounded,
      ),
      ConnectionStatus.networkOffline => (
        'No network',
        DSColors.error,
        Icons.wifi_off_rounded,
      ),
      ConnectionStatus.apiUnreachable => (
        'Unreachable',
        DSColors.warning,
        Icons.cloud_off_rounded,
      ),
    };

    final panelBg = isDark
        ? DSColors.white.withValues(alpha: 0.05)
        : DSColors.primary.withValues(alpha: 0.05);
    final panelBorder = isDark
        ? DSColors.white.withValues(alpha: 0.10)
        : DSColors.primary.withValues(alpha: 0.10);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DSSpacing.md,
        DSSpacing.sm,
        DSSpacing.md,
        DSSpacing.sm,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(DSSpacing.md),
        decoration: BoxDecoration(
          color: panelBg,
          borderRadius: DSStyles.cardRadius,
          border: Border.all(color: panelBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'WHERE THIS BUILD TALKS TO',
              style: DSTypography.label(color: muted).copyWith(
                fontSize: DSTypography.sizeXs,
                fontWeight: FontWeight.w800,
                letterSpacing: DSTypography.lsWide,
              ),
            ),
            DSSpacing.hXs,
            Text(
              '$buildWord · $modeWord',
              style: DSTypography.caption(color: label).copyWith(
                fontSize: DSTypography.sizeSm,
                fontWeight: FontWeight.w600,
              ),
            ),
            DSSpacing.hSm,
            // API — the main thing people need; tap copies full base URL.
            Material(
              color: DSColors.transparent,
              child: InkWell(
                borderRadius: DSStyles.pillRadius,
                onTap: () async {
                  HapticFeedback.selectionClick();
                  await Clipboard.setData(ClipboardData(text: apiUrl));
                  if (!context.mounted) return;
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Text(
                        'API URL copied',
                        style: DSTypography.body(
                          color: DSColors.white,
                        ).copyWith(fontSize: DSTypography.sizeSm),
                      ),
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: DSSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.cloud_outlined,
                        size: DSIconSize.md,
                        color: isDark ? DSColors.primaryDark : DSColors.primary,
                      ),
                      DSSpacing.wSm,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'API server',
                              style: DSTypography.caption(
                                color: muted,
                              ).copyWith(fontSize: DSTypography.sizeXs),
                            ),
                            Text(
                              '$scheme://$host$port',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: DSTypography.body(color: label).copyWith(
                                fontWeight: FontWeight.w700,
                                fontSize: DSTypography.sizeSm,
                                fontFamily: 'ui-monospace',
                              ),
                            ),
                            if (path.isNotEmpty && path != '/')
                              Text(
                                path,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DSTypography.caption(color: muted)
                                    .copyWith(
                                      fontSize: DSTypography.sizeXs,
                                      fontFamily: 'ui-monospace',
                                    ),
                              ),
                            Text(
                              'Tap to copy full URL',
                              style: DSTypography.caption(
                                color: muted.withValues(alpha: 0.85),
                              ).copyWith(fontSize: DSTypography.sizeXs),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.copy_rounded,
                        size: DSIconSize.sm,
                        color: muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            DSSpacing.hSm,
            // Two labeled facts only — connection + version.
            _DevEnvFact(
              icon: connIcon,
              iconColor: connColor,
              name: 'Server status',
              value: connLabel,
              label: label,
              muted: muted,
            ),
            DSSpacing.hXs,
            _DevEnvFact(
              icon: Icons.info_outline_rounded,
              iconColor: isDark ? DSColors.primaryDark : DSColors.primary,
              name: 'App version',
              value: AppVersionService.displayVersion,
              label: label,
              muted: muted,
            ),
          ],
        ),
      ),
    );
  }
}

/// One labeled fact: name on the left, value on the right.
class _DevEnvFact extends StatelessWidget {
  const _DevEnvFact({
    required this.icon,
    required this.iconColor,
    required this.name,
    required this.value,
    required this.label,
    required this.muted,
  });

  final IconData icon;
  final Color iconColor;
  final String name;
  final String value;
  final Color label;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: DSIconSize.sm, color: iconColor),
        DSSpacing.wSm,
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DSTypography.caption(
              color: muted,
            ).copyWith(fontSize: DSTypography.sizeSm),
          ),
        ),
        Text(
          value,
          style: DSTypography.caption(color: label).copyWith(
            fontSize: DSTypography.sizeSm,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _DevToggleRow extends StatelessWidget {
  const _DevToggleRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.labelColor,
    required this.mutedColor,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool value;
  final Color labelColor;
  final Color mutedColor;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: DSSpacing.md,
        vertical: DSSpacing.sm,
      ),
      child: Row(
        children: [
          Container(
            width: DSIconSize.heroSm,
            height: DSIconSize.heroSm,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: DSStyles.alphaSubtle),
              borderRadius: DSStyles.cardRadius,
            ),
            child: Icon(icon, size: DSIconSize.md, color: iconColor),
          ),
          DSSpacing.wMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: DSTypography.body(color: labelColor).copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: DSTypography.sizeMd,
                  ),
                ),
                Text(
                  subtitle,
                  style: DSTypography.caption(
                    color: mutedColor,
                  ).copyWith(fontSize: DSTypography.sizeSm),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: DSColors.primary,
            activeThumbColor: DSColors.white,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _DevShortcutTile extends StatelessWidget {
  const _DevShortcutTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.enabled,
    required this.labelColor,
    required this.mutedColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final bool enabled;
  final Color labelColor;
  final Color mutedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = enabled
        ? (Theme.of(context).brightness == Brightness.dark
              ? DSColors.primaryDark
              : DSColors.primary)
        : mutedColor;

    return Material(
      color: DSColors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Opacity(
          opacity: enabled ? 1 : DSStyles.alphaDisabled,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: DSSpacing.md,
              vertical: DSSpacing.sm + 2,
            ),
            child: Row(
              children: [
                Container(
                  width: DSIconSize.heroSm,
                  height: DSIconSize.heroSm,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: DSStyles.alphaSubtle),
                    borderRadius: DSStyles.cardRadius,
                  ),
                  child: Icon(icon, size: DSIconSize.md, color: accent),
                ),
                DSSpacing.wMd,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: DSTypography.body(color: labelColor).copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: DSTypography.sizeMd,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: DSTypography.caption(
                          color: mutedColor,
                        ).copyWith(fontSize: DSTypography.sizeSm),
                      ),
                    ],
                  ),
                ),
                if (enabled)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: DSIconSize.md,
                    color: mutedColor,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
