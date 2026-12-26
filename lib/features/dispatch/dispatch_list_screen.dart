// DOCS: docs/development-standards.md
// DOCS: docs/features/dispatch.md — update that file when you edit this one.

// =============================================================================
// dispatch_list_screen.dart
// =============================================================================
//
// Purpose:
//   Displays the courier's current dispatch batch — the set of deliveries
//   assigned for today's run. The courier reviews the list, then confirms to
//   start the dispatch and seed deliveries into their local SQLite queue.
//
// Key behaviours:
//   • Fetches the dispatch list from GET /dispatch/items (requires connectivity).
//   • Each item shows barcode, recipient, address, mail type, and dispatch code.
//   • Compact / expanded card toggle respects the global compact mode setting.
//   • Confirm DISPATCH button calls POST /dispatch/confirm and triggers a full
//     delivery bootstrap, populating the local offline database.
//   • Offline guard — screen is unreachable without network; an offline banner
//     is shown and the confirm action is disabled.
//
// Navigation:
//   Route: /dispatch/list
//   Pushed from: DispatchEligibilityScreen (on eligible)
//   Pops back to: DashboardScreen after successful dispatch confirmation
// =============================================================================

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/providers/connectivity_provider.dart';
import 'package:fsi_courier_app/core/constants.dart';
import 'package:fsi_courier_app/core/settings/compact_mode_provider.dart';
import 'package:fsi_courier_app/core/settings/app_settings.dart';
import 'package:fsi_courier_app/core/services/dispatch_service.dart';
import 'package:fsi_courier_app/shared/helpers/api_payload_helper.dart';
import 'package:fsi_courier_app/shared/helpers/date_format_helper.dart';
import 'package:fsi_courier_app/shared/helpers/post_submit_navigation.dart';
import 'package:fsi_courier_app/shared/helpers/snackbar_helper.dart';
import 'package:fsi_courier_app/shared/widgets/app_header_bar.dart';
import 'package:fsi_courier_app/shared/widgets/delivery_card.dart';
import 'package:fsi_courier_app/shared/widgets/empty_state.dart';
import 'package:fsi_courier_app/shared/widgets/offline_placeholder.dart';
import 'package:fsi_courier_app/shared/widgets/pagination_bar.dart';
import 'package:fsi_courier_app/shared/widgets/pagination_swipe_area.dart';
import 'package:fsi_courier_app/core/device/device_info.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';

class DispatchListScreen extends ConsumerStatefulWidget {
  const DispatchListScreen({super.key});

  @override
  ConsumerState<DispatchListScreen> createState() => _DispatchListScreenState();
}

class _DispatchListScreenState extends ConsumerState<DispatchListScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _dispatches = [];
  // Tracks which card index is checking eligibility
  int? _checkingIndex;

  // Server-side pagination — 0-indexed to match PaginationBar's convention.
  int _currentPage = 0;
  int _totalCount = 0;
  int _lastPage = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int _asPositiveInt(dynamic value, {int fallback = 1}) {
    if (value is num) {
      final v = value.toInt();
      return v > 0 ? v : fallback;
    }
    if (value is String) {
      final v = int.tryParse(value.trim());
      if (v != null && v > 0) return v;
    }
    return fallback;
  }

  Future<void> _load() async {
    final status = ref.read(connectionStatusProvider);
    if (status != ConnectionStatus.online) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    final isCompact = ref.read(compactModeProvider);
    final pageSize = isCompact ? kCompactDispatchesPerPage : kDispatchesPerPage;
    final result = await ref
        .read(dispatchServiceProvider)
        .getPendingDispatches(page: _currentPage + 1, perPage: pageSize);

    if (!mounted) return;
    if (result case ApiSuccess<Map<String, dynamic>>(:final data)) {
      _dispatches = listOfMapsFromKey(data, 'pending_dispatches');
      _totalCount = _asPositiveInt(
        data['total_count'],
        fallback: _dispatches.length,
      );
      final pagination = mapFromKey(data, 'pagination');
      _lastPage = _asPositiveInt(pagination['last_page']);
    }
    setState(() => _loading = false);
  }

  Future<void> _goToPage(int page) async {
    if (page < 0 || page >= _lastPage || page == _currentPage) return;
    setState(() => _currentPage = page);
    await _load();
  }

  /// Masks the last 4 characters of the partial code
  String _maskCode(String code) {
    if (code.length <= 4) return '****';
    return '${code.substring(0, code.length - 4)}****';
  }

  Future<void> _openDispatch(int index, String dispatchCode) async {
    setState(() => _checkingIndex = index);
    try {
      const uuid = Uuid();
      final requestId = uuid.v4();
      final device = ref.read(deviceInfoProvider);
      final result = await ref
          .read(dispatchServiceProvider)
          .checkEligibility(
            partialCode: dispatchCode,
            clientRequestId: requestId,
            deviceInfo: await device.toMap(),
          );
      if (!mounted) return;
      if (result case ApiSuccess<Map<String, dynamic>>(:final data)) {
        final autoAccept = await ref
            .read(appSettingsProvider)
            .getAutoAcceptDispatch();
        if (!mounted) return;
        context.push(
          '/dispatches/eligibility',
          extra: {
            'dispatch_code': dispatchCode,
            'eligibility_response': data,
            'auto_accept': autoAccept,
          },
        );
      } else {
        final isAlreadyAccepted =
            result is ApiConflict<Map<String, dynamic>> ||
            (result is ApiBadRequest<Map<String, dynamic>> &&
                result.message.toLowerCase().contains('already accepted'));

        if (isAlreadyAccepted) {
          final msg = switch (result) {
            ApiBadRequest(:final message) => message,
            ApiConflict(:final message) => message,
            _ => 'Dispatch already accepted.',
          };
          showInfoNotification(context, msg);
          goToDashboardAfterSubmit(context);
          return;
        }

        final errorMessage = switch (result) {
          ApiBadRequest(:final message) => message,
          ApiValidationError(:final message) => message ?? 'Validation error',
          ApiNetworkError(:final message) => message,
          ApiRateLimited(:final message) => message,
          ApiConflict(:final message) => message,
          ApiServerError(:final message) => message,
          _ => 'Could not check eligibility. Please try again.',
        };
        showErrorNotification(context, errorMessage);
      }
    } finally {
      if (mounted) setState(() => _checkingIndex = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(compactModeProvider, (_, _) {
      _currentPage = 0;
      _load();
    });
    final isCompact = ref.watch(compactModeProvider);
    final pageSize = isCompact ? kCompactDispatchesPerPage : kDispatchesPerPage;
    final firstItem = _dispatches.isEmpty ? 0 : _currentPage * pageSize + 1;
    final lastItem = _dispatches.isEmpty
        ? 0
        : firstItem + _dispatches.length - 1;
    final status = ref.watch(connectionStatusProvider);
    final isOnline = status == ConnectionStatus.online;

    final offlineMessage = status == ConnectionStatus.apiUnreachable
        ? 'Server unavailable. Pending dispatches cannot be loaded.'
        : 'Viewing pending dispatches requires an internet connection.';

    return DsAppScaffold(
      appBar: AppHeaderBar(
        title: 'Dispatch',
        pageIcon: Icons.local_shipping_rounded,
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_scanner_rounded),
            color: DSGlass.onChrome(context),
            tooltip: 'Scan Dispatch',
            onPressed: () => context.push('/scan', extra: {'mode': 'dispatch'}),
          ),
        ],
      ),
      body: !isOnline
          ? OfflinePlaceholder(onRetry: _load, message: offlineMessage)
          : _loading
          ? const Center(child: DSLoading(color: DSColors.primary))
          : PaginationSwipeArea(
              currentPage: _currentPage,
              totalPages: _lastPage,
              onPageChanged: _goToPage,
              child: RefreshIndicator(
                onRefresh: _load,
                child: _dispatches.isEmpty
                    ? CustomScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: EmptyState(
                              message: 'empty_states.dispatch.title'.tr(),
                              subMessage: 'empty_states.dispatch.subtitle'.tr(),
                              icon: Icons.local_shipping_rounded,
                              iconColor: DSColors.primary,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          Expanded(
                            child: ListView.separated(
                              padding: EdgeInsets.all(DSSpacing.md),
                              separatorBuilder: (_, _) => DSSpacing.hSm,
                              itemCount: _dispatches.length,
                              itemBuilder: (_, i) {
                                final item = _dispatches[i];
                                final dispatchCode =
                                    item['dispatch_code']?.toString() ?? '';
                                final maskedCode = _maskCode(dispatchCode);
                                final branch = item['branch'] is Map
                                    ? item['branch'] as Map
                                    : <String, dynamic>{};
                                final branchName =
                                    branch['branch_name']?.toString() ?? '';
                                final volume =
                                    item['volume']?.toString() ?? '-';
                                final tat = item['tat']?.toString() ?? '';
                                final isBagsakan = item['is_bagsakan'] == true;
                                final bagsakanId = item['bagsakan_id']
                                    ?.toString();
                                final isChecking = _checkingIndex == i;

                                // Add TAT label to reportingDate
                                final reportingDate = tat.isNotEmpty
                                    ? '${formatDate(tat)} (TAT)'
                                    : '-';

                                // Map dispatch data to DeliveryCard format
                                final deliveryMap = {
                                  'barcode': maskedCode,
                                  'delivery_status': '',
                                  'metadata': [
                                    if (isBagsakan)
                                      {
                                        'icon': Icons.inventory_2_rounded,
                                        'label':
                                            bagsakanId != null &&
                                                bagsakanId.isNotEmpty
                                            ? 'Bagsakan #$bagsakanId'
                                            : 'Bagsakan Batch',
                                      },
                                    {
                                      'icon': Icons.store_outlined,
                                      'label': branchName.isNotEmpty
                                          ? branchName
                                          : 'N/A',
                                    },
                                    {
                                      'icon': Icons.inventory_2_outlined,
                                      'label':
                                          '$volume item${volume == '1' ? '' : 's'}',
                                    },
                                    {
                                      'icon': Icons.event_outlined,
                                      'label': reportingDate,
                                    },
                                  ],
                                };

                                return DeliveryCard(
                                  delivery: deliveryMap,
                                  compact: isCompact,
                                  footerText:
                                      'Tap to view and accept or reject',
                                  isChecking: isChecking,
                                  enableHoldToReveal: false,
                                  showChevron: false,
                                  showLockIcon: false,
                                  onTap: isChecking
                                      ? null
                                      : () => _openDispatch(i, dispatchCode),
                                ).dsCardEntry(
                                  delay: DSAnimations.stagger(
                                    i,
                                    step: DSAnimations.staggerFine,
                                  ),
                                );
                              },
                            ),
                          ),
                          if (_lastPage > 1)
                            PaginationBar(
                              currentPage: _currentPage,
                              totalPages: _lastPage,
                              firstItem: firstItem,
                              lastItem: lastItem,
                              totalCount: _totalCount,
                              onPageChanged: _goToPage,
                            ),
                        ],
                      ),
              ),
            ),
    );
  }
}
