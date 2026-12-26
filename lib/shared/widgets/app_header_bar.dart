// DOCS: docs/development-standards.md
// DOCS: docs/shared/widgets.md — update that file when you edit this one.

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fsi_courier_app/core/auth/auth_provider.dart';
import 'package:fsi_courier_app/core/providers/app_config_provider.dart';
import 'package:fsi_courier_app/core/database/database_providers.dart';
import 'package:fsi_courier_app/core/providers/notifications_provider.dart';
import 'package:fsi_courier_app/core/providers/update_provider.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';
import 'package:fsi_courier_app/shared/widgets/scan_mode_sheet.dart';
import 'package:fsi_courier_app/utils/formatters.dart';
import 'package:flutter_animate/flutter_animate.dart';

class AppHeaderBar extends ConsumerWidget implements PreferredSizeWidget {
  const AppHeaderBar({
    super.key,
    this.title,
    this.titleWidget,
    this.pageIcon,
    this.leading,
    this.actions,
    this.trailingActions,
    this.bottom,
    this.backgroundColor,
    this.centerTitle = false,
    this.showNotificationBell = true,
    this.heroTag,
    this.showProfileAvatar = false,
    this.isPersonalized = false,
    this.leadingWidth,
    this.showBottomBorder = true,
  });

  final String? title;
  final Widget? titleWidget;
  final IconData? pageIcon;
  final Widget? leading;
  final double? leadingWidth;
  final List<Widget>? actions;
  final List<Widget>? trailingActions;
  final PreferredSizeWidget? bottom;

  /// Override fill. **`null` = default green glass** ([DSGlassTone.chrome]).
  /// Only pass a color to opt out of glass (rare non-brand screens).
  final Color? backgroundColor;
  final bool centerTitle;
  final bool showNotificationBell;
  final String? heroTag;
  final bool showProfileAvatar;
  final bool isPersonalized;

  /// When **false**, continuous chrome with [DsIntegratedSubHeader]:
  /// solid brand AppBar (status bar + toolbar) — **never** transparent /
  /// [AppBar.forceMaterialTransparency] (Android black window regression).
  /// Always pair with [DsIntegratedSubHeader]. See docs/design-system.md.
  final bool showBottomBorder;

  @override
  Size get preferredSize => Size.fromHeight(
    DSGlass.chromeHeight + (bottom?.preferredSize.height ?? 0),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadCount = ref.watch(notificationsUnreadCountProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Default = solid brand green (not glass frost — avoids dark corner spots).
    final themePrimary = Theme.of(context).primaryColor;
    final isBrandColor =
        backgroundColor == null ||
        backgroundColor == DSColors.primary ||
        backgroundColor == DSColors.primaryDark ||
        backgroundColor == themePrimary;
    final brandSolid = isDark ? DSColors.primaryDark : DSColors.primary;
    final materialColor = isBrandColor
        ? brandSolid
        : (backgroundColor ?? brandSolid);

    // White glyphs on brand chrome.
    final onFg = DSGlass.onChrome(context);
    final onFgMuted = DSGlass.onChromeMuted(context);
    final courier = ref.watch(authProvider.select((s) => s.courier)) ?? {};
    final profileUrlStr = courier['profile_picture_url']?.toString();
    final profileUrl = (profileUrlStr == null || profileUrlStr == 'null')
        ? null
        : profileUrlStr;

    // Brand headers = solid FSI green, square bottom (no bottom L/R radius).
    // [showBottomBorder: false] still marks continuous pair with
    // [DsIntegratedSubHeader] (strip owns bottom rounding if any).
    // Floating bottom nav still uses [DSGlassChrome] glass.
    final overlayStyle = isBrandColor
        ? DsShellSystemUi.shell(context).copyWith(statusBarColor: brandSolid)
        : (isDark ? DsShellSystemUi.darkSurface : DsShellSystemUi.lightSurface);

    final appBar = AppBar(
      scrolledUnderElevation: 0,
      elevation: 0,
      // Solid brand, square edges — no bottom radius, no shadow.
      backgroundColor: isBrandColor ? brandSolid : materialColor,
      surfaceTintColor: DSColors.transparent,
      shadowColor: DSColors.transparent,
      forceMaterialTransparency: false,
      shape: null,
      systemOverlayStyle: overlayStyle,
      titleSpacing: (leading == null && !context.canPop()) ? DSSpacing.md : 0,
      centerTitle: centerTitle,
      flexibleSpace: null,
      leading:
          leading ??
          (context.canPop()
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  iconSize: DSIconSize.lg,
                  color: onFg,
                  onPressed: () {
                    if (context.canPop()) {
                      HapticFeedback.lightImpact();
                      context.pop();
                    }
                  },
                ).animate().fadeIn(duration: DSAnimations.dFast)
              : null),
      leadingWidth: leadingWidth ?? DSIconSize.heroSm + DSSpacing.sm,
      title:
          titleWidget ??
          (isPersonalized
              ? _PersonalizedTitle(
                  title: title ?? '',
                  name: _formatName(courier),
                  titleColor: onFgMuted,
                  nameColor: onFg,
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (pageIcon != null) ...[
                      Icon(pageIcon, size: DSIconSize.md, color: onFg),
                      DSSpacing.wSm,
                    ],
                    Flexible(
                      child: Text(
                        title ?? '',
                        overflow: TextOverflow.ellipsis,
                        style: DSTypography.heading(
                          color: onFg,
                        ).copyWith(letterSpacing: DSTypography.lsSlightlyTight),
                      ),
                    ),
                  ],
                ).animate().fadeIn(duration: DSAnimations.dFast)),
      toolbarHeight: DSGlass.chromeHeight,
      bottom: bottom,
      actions: [
        ...(actions ?? []),
        if (showNotificationBell)
          NotificationBell(
            unreadCount: unreadCount,
            onTap: () => context.push('/notifications'),
            iconColor: onFg,
          ),
        if (showProfileAvatar && !isPersonalized) ...[
          DSSpacing.wSm,
          _HeaderProfileAvatar(profileUrl: profileUrl),
        ],
        ...(trailingActions ?? []),
        DSSpacing.wMd,
      ],
    );

    if (heroTag != null) {
      return Hero(
        tag: heroTag!,
        child: Material(color: DSColors.transparent, child: appBar),
      );
    }
    return appBar;
  }

  String _formatName(Map<String, dynamic> courier) {
    final firstName = courier['first_name']?.toString();
    final lastName = courier['last_name']?.toString();
    final nameStr = [
      if (firstName != null && firstName != 'null') firstName,
      if (lastName != null && lastName != 'null') lastName,
    ].join(' ').trim();

    return nameStr.isEmpty ? 'dashboard.profile.default_name'.tr() : nameStr;
  }
}

class NotificationBell extends StatelessWidget {
  const NotificationBell({
    super.key,
    required this.unreadCount,
    required this.onTap,
    this.iconColor,
  });

  final int unreadCount;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final hasUnread = unreadCount > 0;
    final label = unreadCount > 99 ? '99+' : unreadCount.toString();

    return Semantics(
      label: 'nav.notifications'.tr(),
      value: hasUnread
          ? 'notifications.unread_count'.tr(namedArgs: {'count': label})
          : 'notifications.none'.tr(),
      button: true,
      child: HeaderIconButton(
        icon: hasUnread
            ? Icons.notifications_rounded
            : Icons.notifications_outlined,
        onTap: onTap,
        iconColor: iconColor ?? DSGlass.onChrome(context),
        badge: hasUnread ? label : null,
        isFlat: true,
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final isSingle = label.length == 1;

    return Container(
      height: DSIconSize.sm,
      constraints: const BoxConstraints(minWidth: DSIconSize.sm),
      padding: EdgeInsets.symmetric(horizontal: isSingle ? 0 : DSSpacing.xs),
      decoration: BoxDecoration(
        color: DSColors.error,
        borderRadius: BorderRadius.circular(DSStyles.radiusSM),
        boxShadow: [
          BoxShadow(
            color: DSColors.error.withValues(alpha: DSStyles.alphaMuted),
            blurRadius: DSStyles.radiusXS,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: DSTypography.label(color: DSColors.white).copyWith(
          fontSize: DSTypography.sizeXs - 1,
          fontWeight: FontWeight.w800,
          height: 1.1,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}

// ─── Dashboard Home Header ────────────────────────────────────────────────────
// Personalised header for the dashboard: avatar + name + role on the left,
// search icon + notification bell on the right.
//
// Tapping the search icon expands the header into an inline search bar. The
// camera button in expanded mode calls [showScanModeSheet] so the courier can
// choose dispatch or POD mode exactly like the dedicated scan screen.
// Submitting text performs a local barcode lookup; an exact match navigates
// directly to the delivery detail, otherwise the delivery list opens with the
// query pre-populated.

class DashboardHeaderBar extends ConsumerStatefulWidget
    implements PreferredSizeWidget {
  const DashboardHeaderBar({super.key});

  @override
  Size get preferredSize => const Size.fromHeight(DSGlass.chromeHeight);

  @override
  ConsumerState<DashboardHeaderBar> createState() => _DashboardHeaderBarState();
}

class _DashboardHeaderBarState extends ConsumerState<DashboardHeaderBar> {
  bool _expanded = false;
  final _searchController = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Collapse the search bar whenever the text field loses focus (e.g. the
  /// user taps blank space on the dashboard body).
  void _onFocusChanged() {
    if (_expanded && !_focusNode.hasFocus) {
      _collapse();
    }
  }

  void _expand() {
    setState(() => _expanded = true);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _focusNode.requestFocus(),
    );
  }

  void _collapse() {
    if (!_expanded) return;
    _focusNode.unfocus();
    setState(() {
      _expanded = false;
      _searchController.clear();
    });
  }

  Future<void> _onSubmit(String value) async {
    final query = value.trim();
    if (query.isEmpty) return;
    _collapse();

    // Exact barcode lookup in local SQLite first.
    final matches = await ref
        .read(localDeliveryDaoProvider)
        .searchVisibleByQuery(query.toUpperCase());
    if (!mounted) return;

    if (matches.length == 1 &&
        matches.first.barcode.toUpperCase() == query.toUpperCase()) {
      // Exact barcode match → go directly to delivery detail.
      context.push('/deliveries/${matches.first.barcode}/update');
    } else {
      // Generic (account name / partial) → open delivery list with search.
      context.push('/deliveries', extra: {'initialSearch': query});
    }
  }

  @override
  Widget build(BuildContext context) {
    final courier = ref.watch(authProvider.select((s) => s.courier)) ?? {};
    final onFg = DSGlass.onChrome(context);

    final profileUrlStr = courier['profile_picture_url']?.toString();
    final profileUrl = (profileUrlStr == null || profileUrlStr == 'null')
        ? null
        : profileUrlStr;
    final hasUpdate = ref.watch(updateProvider.select((s) => s.hasUpdate));

    if (_expanded) {
      // No backgroundColor → primary glass chrome (default).
      return AppHeaderBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          iconSize: DSIconSize.xl,
          color: onFg,
          onPressed: _collapse,
        ),
        titleWidget: _SearchField(
          controller: _searchController,
          focusNode: _focusNode,
          onSubmit: _onSubmit,
        ),
        trailingActions: [
          HeaderIconButton(
            icon: Icons.camera_alt_rounded,
            onTap: () {
              HapticFeedback.lightImpact();
              showScanModeSheet(context);
            },
            iconColor: onFg,
            isFlat: true,
          ),
        ],
      );
    }

    return AppHeaderBar(
      leading: Padding(
        padding: const EdgeInsets.only(left: DSSpacing.md),
        child: Center(
          child: _HeaderAvatar(profileUrl: profileUrl, hasUpdate: hasUpdate),
        ),
      ),
      leadingWidth: DSIconSize.heroSm + DSSpacing.md * 2, // avatar + side pad
      isPersonalized: true,
      title: AppFormatters.greeting(),
      actions: [
        if (ref.watch(appConfigProvider.select((c) => c.enableGlobalSearch)))
          HeaderIconButton(
            icon: Icons.search_rounded,
            onTap: _expand,
            iconColor: onFg,
            isFlat: true,
          ),
      ],
      showNotificationBell: true,
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmit;

  @override
  Widget build(BuildContext context) {
    // Field sits on primary glass — light frosted field + dark text.
    final fieldFill = DSColors.white.withValues(alpha: DSStyles.alphaOpaque);
    final fieldText = DSColors.labelPrimary;
    final fieldHint = DSColors.labelSecondary.withValues(
      alpha: DSStyles.alphaDisabled,
    );

    return SizedBox(
      height: DSIconSize.heroSm,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        textInputAction: TextInputAction.search,
        onSubmitted: onSubmit,
        style: DSTypography.body(
          color: fieldText,
        ).copyWith(fontSize: DSTypography.sizeMd),
        decoration: InputDecoration(
          hintText: 'dashboard.search.placeholder'.tr(),
          hintStyle: DSTypography.body(
            color: fieldHint,
          ).copyWith(fontSize: DSTypography.sizeMd),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(
            horizontal: DSSpacing.md,
            vertical: DSSpacing.md,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DSStyles.radiusMD),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DSStyles.radiusMD),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(DSStyles.radiusMD),
            borderSide: BorderSide(
              color: DSColors.white.withValues(alpha: DSStyles.alphaMuted),
            ),
          ),
          filled: true,
          fillColor: fieldFill,
        ),
      ),
    );
  }
}

class _HeaderProfileAvatar extends ConsumerWidget {
  const _HeaderProfileAvatar({required this.profileUrl});

  final String? profileUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasUpdate = ref.watch(updateProvider.select((s) => s.hasUpdate));

    return GestureDetector(
      onTap: () => context.go('/profile'),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: DSIconSize.xl,
            height: DSIconSize.xl,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(context).brightness == Brightness.dark
                  ? DSColors.secondarySurfaceDark
                  : DSColors.secondarySurfaceLight,
              border: Border.all(
                color: DSColors.white.withValues(alpha: DSStyles.alphaMuted),
                width: 1.0,
              ),
            ),
            child: ClipOval(
              child: profileUrl != null && profileUrl!.isNotEmpty
                  ? Image.network(
                      profileUrl!,
                      width: DSIconSize.xl,
                      height: DSIconSize.xl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.person_rounded,
                        size: DSIconSize.lg,
                        color: DSColors.white,
                      ),
                    )
                  : const Icon(
                      Icons.person_rounded,
                      size: DSIconSize.lg,
                      color: DSColors.white,
                    ),
            ),
          ),
          if (hasUpdate)
            Positioned(
              top: -1,
              right: -1,
              child:
                  Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: DSColors.error,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? DSColors.cardDark
                                : DSColors.white,
                            width: 1.5,
                          ),
                        ),
                      )
                      .animate(onPlay: (c) => c.repeat(reverse: true))
                      .scale(
                        begin: const Offset(1, 1),
                        end: const Offset(1.2, 1.2),
                        duration: const Duration(milliseconds: 1200),
                        curve: Curves.easeInOut,
                      ),
            ),
        ],
      ),
    ).animate().fadeIn(duration: DSAnimations.dFast);
  }
}

class HeaderIconButton extends StatelessWidget {
  const HeaderIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.iconColor,
    this.badge,
    this.isFlat = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;
  final String? badge;
  final bool isFlat;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: DSIconSize.heroSm,
        height: DSIconSize.heroSm,
        decoration: isFlat
            ? null
            : BoxDecoration(
                color: isDark ? DSColors.cardElevatedDark : DSColors.cardLight,
                borderRadius: BorderRadius.circular(DSStyles.radiusMD),
                boxShadow: DSStyles.shadowXS(context),
              ),
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Center(
              child: Icon(
                icon,
                size: DSIconSize.lg,
                color: iconColor ?? DSGlass.onChrome(context),
              ),
            ),
            if (badge != null)
              Positioned(
                top: isFlat ? 4 : 2,
                right: isFlat ? 4 : 2,
                child: _Badge(label: badge!)
                    .animate(onPlay: (c) => c.repeat())
                    .scale(
                      begin: const Offset(1, 1),
                      end: const Offset(1.12, 1.12),
                      duration: 1000.ms,
                      curve: Curves.easeInOut,
                    )
                    .then()
                    .scale(
                      begin: const Offset(1.12, 1.12),
                      end: const Offset(1, 1),
                      duration: 1000.ms,
                      curve: Curves.easeInOut,
                    ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HeaderAvatar extends StatelessWidget {
  const _HeaderAvatar({required this.profileUrl, this.hasUpdate = false});

  final String? profileUrl;
  final bool hasUpdate;

  @override
  Widget build(BuildContext context) {
    final ring = DSGlass.border(context, tone: DSGlassTone.chrome);
    final iconColor = DSGlass.onChrome(context);

    return GestureDetector(
      onTap: () => context.go('/profile'),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: DSIconSize.heroSm,
            height: DSIconSize.heroSm,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DSColors.white.withValues(alpha: DSStyles.alphaSubtle),
              border: Border.all(color: ring, width: DSStyles.strokeWidth),
              boxShadow: DSStyles.shadowXS(context),
            ),
            child: ClipOval(
              child: profileUrl != null && profileUrl!.isNotEmpty
                  ? Image.network(
                      profileUrl!,
                      width: DSIconSize.heroSm,
                      height: DSIconSize.heroSm,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.person_rounded,
                        size: DSIconSize.xl,
                        color: iconColor,
                      ),
                    )
                  : Icon(
                      Icons.person_rounded,
                      size: DSIconSize.xl,
                      color: iconColor,
                    ),
            ),
          ),
          if (hasUpdate)
            Positioned(
              top: 0,
              right: 0,
              child:
                  Container(
                        width: DSSpacing.md - DSSpacing.xs,
                        height: DSSpacing.md - DSSpacing.xs,
                        decoration: BoxDecoration(
                          color: DSColors.error,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: DSColors.white,
                            width: DSStyles.strokeWidth,
                          ),
                        ),
                      )
                      .animate(onPlay: (c) => c.repeat(reverse: true))
                      .scale(
                        begin: const Offset(1, 1),
                        end: const Offset(1.2, 1.2),
                        duration: DSAnimations.dHero,
                        curve: Curves.easeInOut,
                      ),
            ),
        ],
      ),
    );
  }
}

class _PersonalizedTitle extends StatelessWidget {
  const _PersonalizedTitle({
    required this.title,
    required this.name,
    required this.titleColor,
    required this.nameColor,
  });

  final String title;
  final String name;
  final Color titleColor;
  final Color nameColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: DSTypography.caption(color: titleColor).copyWith(
            fontWeight: FontWeight.w900,
            fontSize: DSTypography.sizeXs,
            letterSpacing: DSTypography.lsLoose,
          ),
        ).animate().fadeIn(duration: DSAnimations.dFast),
        DSSpacing.hXs,
        Text(
          name,
          style: DSTypography.heading(
            color: nameColor,
          ).copyWith(height: DSStyles.heightTight, fontWeight: FontWeight.w900),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ).animate().fadeIn(duration: DSAnimations.dFast, delay: 50.ms),
      ],
    );
  }
}
