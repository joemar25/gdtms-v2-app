// DOCS: docs/development-standards.md
// DOCS: docs/features/wallet.md

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fsi_courier_app/core/settings/debug_ui_provider.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';
import 'package:fsi_courier_app/utils/formatters.dart';

/// A card with a vertical colored strip used for grouping rundown items.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Card(
      elevation: DSStyles.elevationNone,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: DSStyles.cardRadius,
        side: BorderSide(
          color: isDark ? DSColors.separatorDark : DSColors.separatorLight,
          width: DSStyles.borderWidth,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(DSSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: DSTypography.label(
                color: Theme.of(context).brightness == Brightness.dark
                    ? DSColors.labelSecondaryDark
                    : DSColors.labelSecondary,
              ),
            ),
            DSSpacing.hSm,
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A lightweight badge for showing payout status with high-contrast text.
class StatusBadgeLight extends StatelessWidget {
  const StatusBadgeLight(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status.toUpperCase()) {
      'PAID' => (
        DSColors.white.withValues(alpha: DSStyles.alphaMuted),
        DSColors.white,
      ),
      'REJECTED' => (
        DSColors.error.withValues(alpha: DSStyles.alphaMuted),
        DSColors.white,
      ),
      'PROCESSING' => (
        DSColors.warning.withValues(alpha: DSStyles.alphaMuted),
        DSColors.white,
      ),
      _ => (
        DSColors.white.withValues(alpha: DSStyles.alphaSubtle),
        DSColors.white.withValues(alpha: DSStyles.alphaDisabled),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: DSSpacing.md,
        vertical: 5,
      ),
      decoration: BoxDecoration(color: bg, borderRadius: DSStyles.cardRadius),
      child: Text(
        status.isEmpty ? '—' : status.replaceAll('_', ' ').toUpperCase(),
        style: DSTypography.label(color: fg, fontSize: DSTypography.sizeSm),
      ),
    );
  }
}

/// A premium hero card for Payout Details that supports a flip animation to reveal breakdown.
class PayoutHeroFlipCard extends ConsumerStatefulWidget {
  const PayoutHeroFlipCard({
    super.key,
    required this.amount,
    required this.status,
    required this.reference,
    required this.periodLabel,
    this.requestedAt,
    this.totalItems,
    required this.breakdown,
  });

  final double amount;
  final String status;
  final String reference;
  final String periodLabel;
  final String? requestedAt;
  final int? totalItems;
  final Map<String, dynamic> breakdown;

  @override
  ConsumerState<PayoutHeroFlipCard> createState() => _PayoutHeroFlipCardState();
}

class _PayoutHeroFlipCardState extends ConsumerState<PayoutHeroFlipCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool _isFront = true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: DSAnimations.dSlow,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _flip() {
    if (_isFront) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
    _isFront = !_isFront;
  }

  String _formatKey(String key) {
    return key
        .replaceAll('_', ' ')
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  Widget _buildHeroDetail(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: DSTypography.label(
            color: DSColors.white.withValues(alpha: DSStyles.alphaDisabled),
          ),
        ),
        DSSpacing.hXs,
        Text(
          value,
          style: DSTypography.subTitle(
            color: DSColors.white,
            fontSize: DSTypography.sizeMd,
          ),
        ),
      ],
    );
  }

  Widget _buildFront() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [DSColors.primary, DSColors.success],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: DSStyles.cardRadius,
        border: Border.all(
          color: isDark
              ? DSColors.separatorDark
              : DSColors.white.withValues(alpha: 0.2),
          width: 0.5,
        ),
        boxShadow: [
          BoxShadow(
            color: DSColors.primary.withValues(alpha: DSStyles.alphaMuted),
            blurRadius: DSStyles.radiusMD,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(DSSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'wallet.detail.payout_amount'.tr().toUpperCase(),
                  style: DSTypography.label().copyWith(
                    fontSize: DSTypography.sizeXs,
                    fontWeight: FontWeight.w800,
                    letterSpacing: DSTypography.lsExtraLoose,
                    color: DSColors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              StatusBadgeLight(widget.status),
            ],
          ),
          DSSpacing.hXs,
          Text(
            AppFormatters.currency(widget.amount),
            style: DSTypography.display(color: DSColors.white).copyWith(
              fontSize: DSIconSize.xl,
              fontWeight: FontWeight.w900,
              letterSpacing: DSTypography.lsTight,
            ),
          ),
          if (widget.requestedAt != null) ...[
            DSSpacing.hXs,
            Text(
              '${'wallet.detail.requested_at'.tr()}: ${widget.requestedAt}',
              style:
                  DSTypography.caption(
                    color: DSColors.white.withValues(
                      alpha: DSStyles.alphaDisabled,
                    ),
                  ).copyWith(
                    fontSize: DSTypography.sizeXs,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ],
          DSSpacing.hMd,
          Divider(
            color: DSColors.white.withValues(alpha: DSStyles.alphaMuted),
            height: DSStyles.borderWidth,
          ),
          DSSpacing.hMd,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.totalItems != null)
                Expanded(
                  flex: 2,
                  child: _buildHeroDetail(
                    'wallet.detail.items'.tr(),
                    '${widget.totalItems}',
                  ),
                ),
              Expanded(
                flex: 3,
                child: _buildHeroDetail(
                  'wallet.detail.reference'.tr(),
                  widget.reference,
                ),
              ),
              Expanded(
                flex: 4,
                child: _buildHeroDetail(
                  'wallet.detail.period'.tr(),
                  widget.periodLabel,
                ),
              ),
            ],
          ),
          if (widget.breakdown.isNotEmpty) ...[
            DSSpacing.hMd,
            Center(
              child: Text(
                'wallet.detail.tap_to_reveal'.tr(),
                style:
                    DSTypography.caption(
                      color: DSColors.white.withValues(
                        alpha: DSStyles.alphaDisabled,
                      ),
                    ).copyWith(
                      fontSize: DSTypography.sizeSm,
                      letterSpacing: DSTypography.lsLoose,
                    ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBack(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        gradient: isDark ? null : DSColors.primaryGradient,
        color: isDark ? DSColors.cardDark : null,
        borderRadius: DSStyles.cardRadius,
        border: Border.all(
          color: isDark
              ? DSColors.separatorDark
              : DSColors.white.withValues(alpha: 0.2),
          width: 0.5,
        ),
        boxShadow: DSStyles.shadowLG(context),
      ),
      padding: const EdgeInsets.all(DSSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'wallet.detail.breakdown_details'.tr().toUpperCase(),
                  style: DSTypography.label().copyWith(
                    fontSize: DSTypography.sizeXs,
                    fontWeight: FontWeight.w800,
                    letterSpacing: DSTypography.lsExtraLoose,
                    color: DSColors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              StatusBadgeLight(widget.status),
            ],
          ),
          DSSpacing.hMd,
          ...widget.breakdown.entries
              .where((e) {
                if (e.key == 'coordinator_incentive') {
                  return ref.watch(showDebugUiProvider);
                }
                return true;
              })
              .map((e) {
                final val = double.tryParse('${e.value}') ?? 0.0;
                final isDeduction = val < 0;
                final isIncentive = e.key == 'coordinator_incentive';
                final label = isIncentive
                    ? '${_formatKey(e.key)} (DEBUG)'
                    : _formatKey(e.key);
                final valueColor = isIncentive
                    ? DSColors.error
                    : (isDeduction ? DSColors.errorSurface : DSColors.white);

                return Padding(
                  padding: const EdgeInsets.only(bottom: DSSpacing.sm),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        label,
                        style: DSTypography.body().copyWith(
                          color: isIncentive
                              ? DSColors.error
                              : DSColors.white.withValues(
                                  alpha: DSStyles.alphaOpaque,
                                ),
                          fontSize: DSTypography.sizeSm,
                        ),
                      ),
                      Text(
                        AppFormatters.currency(val),
                        style: DSTypography.body().copyWith(
                          color: valueColor,
                          fontWeight: FontWeight.w900,
                          fontSize: DSTypography.sizeMd,
                          letterSpacing: DSTypography.lsTight,
                        ),
                      ),
                    ],
                  ),
                );
              }),
          DSSpacing.hMd,
          Center(
            child: Text(
              'wallet.detail.tap_to_reveal'.tr(), // Fixed label to use tr()
              style:
                  DSTypography.caption(
                    color: DSColors.white.withValues(
                      alpha: DSStyles.alphaDisabled,
                    ),
                  ).copyWith(
                    fontSize: DSTypography.sizeSm,
                    letterSpacing: DSTypography.lsLoose,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.breakdown.isNotEmpty ? _flip : null,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final isUnder = _controller.value > 0.5;
          final transform = Matrix4.identity()
            ..setEntry(3, 2, 0.001) // perspective
            ..rotateX(_controller.value * math.pi);

          return Transform(
            transform: transform,
            alignment: Alignment.center,
            child: isUnder
                ? Transform(
                    transform: Matrix4.identity()..rotateX(math.pi),
                    alignment: Alignment.center,
                    child: _buildBack(context),
                  )
                : _buildFront(),
          );
        },
      ),
    );
  }
}
