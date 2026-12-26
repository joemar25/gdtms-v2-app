// DOCS: docs/development-standards.md
import 'package:flutter/material.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';

// ── Bouncing card wrapper ──────────────────────────────────────────────────────
class BouncingCardWrapper extends StatefulWidget {
  const BouncingCardWrapper({
    super.key,
    required this.child,
    required this.onTap,
  });
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<BouncingCardWrapper> createState() => _BouncingCardWrapperState();
}

class _BouncingCardWrapperState extends State<BouncingCardWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );
    _scale = Tween<double>(
      begin: 1.0,
      end: 0.98,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(_) {
    if (widget.onTap != null) _controller.forward();
  }

  void _onTapUp(_) {
    if (widget.onTap != null) _controller.reverse();
  }

  void _onTapCancel(_) {
    if (widget.onTap != null) _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return Listener(
      onPointerDown: _onTapDown,
      onPointerUp: _onTapUp,
      onPointerCancel: _onTapCancel,
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
  }
}

// ── Status badge ───────────────────────────────────────────────────────────────
class DeliveryStatusBadge extends StatelessWidget {
  const DeliveryStatusBadge({
    super.key,
    required this.label,
    required this.color,
    required this.icon,
  });

  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    // Determine the optimal background and foreground colors from our design
    // system tokens to ensure maximum readability and contrast.
    Color bg = color.withValues(alpha: DSStyles.alphaSubtle);
    Color fg = color;

    if (color == DSColors.success) {
      bg = DSColors.successSurface;
      fg = DSColors.successText;
    } else if (color == DSColors.error) {
      bg = DSColors.errorSurface;
      fg = DSColors.errorText;
    } else if (color == DSColors.warning) {
      bg = DSColors.warningSurface;
      fg = DSColors.warningText;
    } else if (color == DSColors.pending) {
      bg = DSColors.pendingSurface;
      fg = DSColors.pendingText;
    } else if (color == DSColors.accent) {
      bg = DSColors.accentSurface;
      fg = DSColors.accent;
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: DSSpacing.sm,
        vertical: DSSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: DSStyles.pillRadius,
        border: Border.all(
          color: fg.withValues(alpha: DSStyles.alphaMuted),
          width: DSStyles.borderWidth,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: DSIconSize.xs, color: fg),
          DSSpacing.wXs,
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DSTypography.label(color: fg).copyWith(
                fontSize: DSTypography.sizeXs,
                letterSpacing: DSTypography.lsExtraLoose,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Mini pill ──────────────────────────────────────────────────────────────────
class DeliveryMiniPill extends StatelessWidget {
  const DeliveryMiniPill({
    super.key,
    required this.label,
    required this.icon,
    required this.bg,
    required this.border,
    required this.fg,
  });

  final String label;
  final IconData icon;
  final Color bg;
  final Color border;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: DSSpacing.sm,
        vertical: DSSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: DSStyles.pillRadius,
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: DSIconSize.xs, color: fg),
          DSSpacing.wXs,
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DSTypography.label(color: fg).copyWith(
                fontSize: DSTypography.sizeXs,
                letterSpacing: DSTypography.lsLoose,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Tiny pill ──────────────────────────────────────────────────────────────────
class DeliveryTinyPill extends StatelessWidget {
  const DeliveryTinyPill({super.key, required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(left: DSSpacing.xs),
      padding: EdgeInsets.symmetric(horizontal: DSSpacing.xs + 1, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: DSStyles.alphaSubtle),
        borderRadius: DSStyles.pillRadius,
        border: Border.all(color: color.withValues(alpha: DSStyles.alphaMuted)),
      ),
      child: Text(
        label,
        style: DSTypography.label(color: color).copyWith(
          fontSize: DSTypography.sizeXs,
          letterSpacing: DSTypography.lsLoose,
        ),
      ),
    );
  }
}

// ── Detail cell ────────────────────────────────────────────────────────────────
class DeliveryDetailCell extends StatelessWidget {
  const DeliveryDetailCell({
    super.key,
    required this.label,
    required this.value,
    required this.isDark,
    required this.subtextColor,
    this.valueColor,
    this.isItalic = false,
  });

  final String label;
  final String value;
  final bool isDark;
  final Color subtextColor;
  final Color? valueColor;
  final bool isItalic;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: DSTypography.label(color: subtextColor).copyWith(
            fontSize: DSTypography.sizeXs,
            letterSpacing: DSTypography.lsExtraLoose,
          ),
        ),
        DSSpacing.hXs,
        Text(
          value,
          style:
              DSTypography.body(
                color:
                    valueColor ??
                    (isDark
                        ? DSColors.labelPrimaryDark
                        : DSColors.labelPrimary),
              ).copyWith(
                fontSize: DSTypography.sizeSm,
                fontWeight: FontWeight.w800,
                fontStyle: isItalic ? FontStyle.italic : FontStyle.normal,
              ),
        ),
      ],
    );
  }
}

// ── Info chip ──────────────────────────────────────────────────────────────────
class InfoChip extends StatelessWidget {
  const InfoChip({
    super.key,
    required this.icon,
    required this.label,
    this.isDark = false,
  });

  final IconData icon;
  final String label;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final color = isDark
        ? DSColors.labelSecondaryDark
        : DSColors.labelSecondary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: DSIconSize.xs, color: color),
        DSSpacing.wXs,
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: DSTypography.caption(
              color: color,
            ).copyWith(fontSize: DSTypography.sizeSm),
          ),
        ),
      ],
    );
  }
}
