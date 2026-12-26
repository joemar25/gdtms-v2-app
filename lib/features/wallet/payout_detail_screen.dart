// DOCS: docs/development-standards.md
// DOCS: docs/features/wallet.md — update that file when you edit this one.

import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/shared/helpers/api_payload_helper.dart';
import 'package:fsi_courier_app/shared/helpers/date_format_helper.dart';
import 'package:fsi_courier_app/shared/widgets/app_header_bar.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';
import 'package:fsi_courier_app/utils/formatters.dart';
import 'package:fsi_courier_app/features/wallet/widgets/deliveries_rundown_card.dart';
import 'package:fsi_courier_app/features/wallet/widgets/payout_history_sheet.dart';
import 'package:fsi_courier_app/features/wallet/widgets/payout_detail_components.dart';
import 'package:fsi_courier_app/features/wallet/payout_detail_load_outcome.dart';

/// Detailed view of a specific payout request.
///
/// Displays the breakdown of earnings, transaction history, and the
/// list of individual deliveries included in the payout.
class PayoutDetailScreen extends ConsumerStatefulWidget {
  const PayoutDetailScreen({super.key, required this.reference});

  final String reference;

  @override
  ConsumerState<PayoutDetailScreen> createState() => _PayoutDetailScreenState();
}

class _PayoutDetailScreenState extends ConsumerState<PayoutDetailScreen> {
  bool _loading = true;
  Map<String, dynamic> _data = {};

  /// Terminal "this payout does not exist" state (HTTP 404 / WALLET_NOT_FOUND).
  /// No retry — the record is genuinely gone.
  String? _notFound;

  /// Transient, retryable failure (HTTP 500 / WALLET_ERROR, network, etc.).
  /// A courier tapping a rejected-payout notification used to land here on a
  /// server 500; we now show a friendly message with a Try Again button instead
  /// of a misleading "not found" dead-end.
  String? _loadError;

  // ── Daily-breakdown pagination ─────────────────────────────────────────
  int _breakdownPage = 1;
  bool _loadingMoreDays = false;
  bool _hasMoreBreakdownPages = false;
  List<Map<String, dynamic>> _accumulatedBreakdown = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Reset prior outcome so a retry starts clean and shows the spinner.
    if (mounted) {
      setState(() {
        _loading = true;
        _notFound = null;
        _loadError = null;
      });
    }

    final result = await ref
        .read(apiClientProvider)
        .get<Map<String, dynamic>>(
          '/wallet/${widget.reference}',
          parser: parseApiMap,
        );

    if (!mounted) return;
    switch (classifyPayoutLoad(result)) {
      case PayoutLoadOutcome.success:
        final data = (result as ApiSuccess<Map<String, dynamic>>).data;
        _data = mapFromKey(data, 'data');
        _accumulatedBreakdown = _normalisedBreakdown();
        _breakdownPage = 1;
        final rawBreakdown = _data['daily_breakdown'];
        if (rawBreakdown is Map<String, dynamic>) {
          final meta = rawBreakdown['meta'] as Map<String, dynamic>?;
          if (meta != null) {
            final currentPage = (meta['current_page'] as num?)?.toInt() ?? 1;
            final lastPage = (meta['last_page'] as num?)?.toInt() ?? 1;
            _breakdownPage = currentPage;
            _hasMoreBreakdownPages = currentPage < lastPage;
          }
        }
      case PayoutLoadOutcome.notFound:
        // The payout genuinely doesn't exist — terminal, no retry.
        final message = (result as ApiNotFound<Map<String, dynamic>>).message;
        _notFound = message.isNotEmpty
            ? message
            : 'wallet.detail.not_found'.tr();
      case PayoutLoadOutcome.error:
        // Server 500 (WALLET_ERROR), network, or any other failure: recoverable.
        // Keep the backend message out of the UI — show a friendly, retryable state.
        _loadError = 'wallet.detail.load_error'.tr();
    }
    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final reference =
        '${_data['reference'] ?? _data['payment_reference'] ?? widget.reference}';
    final status = '${_data['status'] ?? ''}';
    final amount = double.tryParse('${_data['amount'] ?? 0}') ?? 0.0;
    final from = AppFormatters.date(
      DateTime.tryParse('${_data['from_date'] ?? ''}') ?? DateTime(0),
      context,
    );
    final to = AppFormatters.date(
      DateTime.tryParse('${_data['to_date'] ?? ''}') ?? DateTime(0),
      context,
    );
    final periodLabel = (from == to) ? from : '$from – $to';
    final totalItems = _data['total_items'];
    final breakdown = asStringDynamicMap(_data['breakdown']);
    final transactionHistory =
        (_data['transaction_history'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        [];

    final requestedAt = _data['requested_at'] != null
        ? formatDate('${_data['requested_at']}', includeTime: true)
        : null;

    // Screenshots allowed for courier support (wallet earnings, not recipient PII).
    return DsAppScaffold(
      appBar: AppHeaderBar(
        title: reference,
        actions: [
          if (transactionHistory.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.history_rounded),
              color: DSColors.white,
              onPressed: () => showPayoutHistorySheet(
                context: context,
                history: _data['transaction_history'] ?? [],
              ),
              tooltip: 'wallet.detail.view_history'.tr(),
            ),
        ],
        showNotificationBell: false,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? _buildErrorState(context)
          : _notFound != null
          ? _buildNotFoundState(context)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  DSSpacing.md,
                  DSSpacing.sm,
                  DSSpacing.md,
                  DSSpacing.xl,
                ),
                children: [
                  PayoutHeroFlipCard(
                    amount: amount,
                    status: status,
                    reference: reference,
                    periodLabel: periodLabel,
                    requestedAt: requestedAt,
                    totalItems: totalItems,
                    breakdown: breakdown,
                  ).dsHeroEntry(),
                  DSSpacing.hMd,
                  ..._buildDateStripSection(),
                ],
              ),
            ),
    );
  }

  /// Terminal empty state — the payout genuinely doesn't exist.
  Widget _buildNotFoundState(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.search_off_rounded,
            size: DSIconSize.xl,
            color: isDark ? DSColors.labelTertiaryDark : DSColors.labelTertiary,
          ),
          DSSpacing.hMd,
          Text(
            _notFound!,
            style: DSTypography.body(
              color: isDark
                  ? DSColors.labelSecondaryDark
                  : DSColors.labelSecondary,
            ),
          ),
        ],
      ),
    );
  }

  /// Recoverable error state — server/network hiccup, offers a retry.
  /// This is what a courier sees after tapping a rejected-payout notification
  /// when the backend returns a transient 500, instead of a misleading
  /// "not found" message with no way forward.
  Widget _buildErrorState(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(DSSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: DSIconSize.xl,
              color: isDark
                  ? DSColors.labelTertiaryDark
                  : DSColors.labelTertiary,
            ),
            DSSpacing.hMd,
            Text(
              _loadError!,
              textAlign: TextAlign.center,
              style: DSTypography.body(
                color: isDark
                    ? DSColors.labelSecondaryDark
                    : DSColors.labelSecondary,
              ),
            ),
            DSSpacing.hMd,
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
              label: Text('wallet.detail.retry'.tr()),
            ),
          ],
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _normalisedBreakdown([dynamic rawOverride]) {
    final rawBreakdown = rawOverride ?? _data['daily_breakdown'];
    final List<dynamic> raw;
    if (rawBreakdown is List) {
      raw = rawBreakdown;
    } else if (rawBreakdown is Map<String, dynamic>) {
      final inner = rawBreakdown['data'];
      raw = inner is List ? inner : const [];
    } else {
      return [];
    }

    final List<Map<String, dynamic>> normalised = raw
        .whereType<Map<String, dynamic>>()
        .map((day) {
          final deliveries =
              (day['deliveries'] as List?)
                  ?.whereType<Map<String, dynamic>>()
                  .map((d) {
                    final status = (d['delivery_status'] ?? 'DELIVERED')
                        .toString()
                        .toUpperCase();
                    final defaultFailedDeliveryVerif =
                        status == 'FAILED_DELIVERY'
                        ? 'verified_with_pay'
                        : 'unvalidated';
                    return <String, dynamic>{
                      ...d,
                      'delivery_status': status,
                      'barcode': d['barcode'],
                      'job_order': d['job_order'],
                      'sequence_number': d['sequence_number'],
                      'mail_type': d['mail_type'],
                      'transaction_at': d['transaction_at'],
                      'rts_verification_status':
                          d['rts_verification_status'] ??
                          d['failed_delivery_verification_status'] ??
                          d['verification_status'] ??
                          d['failed_delivery_verification'] ??
                          d['status_verification'] ??
                          defaultFailedDeliveryVerif,
                    };
                  })
                  .toList() ??
              [];
          return <String, dynamic>{
            ...day,
            'deliveries': deliveries,
            'delivery_count': deliveries.length,
          };
        })
        .toList();

    // Sort by date descending (latest first)
    normalised.sort((a, b) {
      final dateA = DateTime.tryParse('${a['date'] ?? ''}') ?? DateTime(0);
      final dateB = DateTime.tryParse('${b['date'] ?? ''}') ?? DateTime(0);
      return dateB.compareTo(dateA);
    });

    return normalised;
  }

  Future<void> _loadMoreBreakdown() async {
    if (_loadingMoreDays || !mounted) return;
    setState(() => _loadingMoreDays = true);
    final nextPage = _breakdownPage + 1;
    final result = await ref
        .read(apiClientProvider)
        .get<Map<String, dynamic>>(
          '/wallet/${widget.reference}?page=$nextPage',
          parser: parseApiMap,
        );
    if (!mounted) return;
    if (result case ApiSuccess<Map<String, dynamic>>(:final data)) {
      final pageData = mapFromKey(data, 'data');
      final newDays = _normalisedBreakdown(pageData['daily_breakdown']);
      final rawBreakdown = pageData['daily_breakdown'];
      final meta = (rawBreakdown is Map<String, dynamic>)
          ? rawBreakdown['meta'] as Map<String, dynamic>?
          : null;
      final lastPage = (meta?['last_page'] as num?)?.toInt() ?? nextPage;
      setState(() {
        final merged = [..._accumulatedBreakdown, ...newDays];
        // Ensure the entire merged list is sorted by date descending
        merged.sort((a, b) {
          final dateA = DateTime.tryParse('${a['date'] ?? ''}') ?? DateTime(0);
          final dateB = DateTime.tryParse('${b['date'] ?? ''}') ?? DateTime(0);
          return dateB.compareTo(dateA);
        });
        _accumulatedBreakdown = merged;
        _breakdownPage = nextPage;
        _hasMoreBreakdownPages = nextPage < lastPage;
        _loadingMoreDays = false;
      });
    } else {
      setState(() => _loadingMoreDays = false);
    }
  }

  List<Widget> _buildDateStripSection() {
    if (_accumulatedBreakdown.isEmpty) return [];

    return [
      SectionCard(
        title: 'wallet.detail.deliveries_rundown'.tr().toUpperCase(),
        children: [
          DeliveriesRundownCard(dailyBreakdown: _accumulatedBreakdown),
          if (_hasMoreBreakdownPages)
            Padding(
              padding: const EdgeInsets.only(top: DSSpacing.md),
              child: Center(
                child: _loadingMoreDays
                    ? const CircularProgressIndicator()
                    : TextButton(
                        onPressed: _loadMoreBreakdown,
                        child: Text('wallet.detail.load_more'.tr()),
                      ),
              ),
            ),
        ],
      ).dsCardEntry(delay: DSAnimations.stagger(1)),
      DSSpacing.hMd,
    ];
  }
}
