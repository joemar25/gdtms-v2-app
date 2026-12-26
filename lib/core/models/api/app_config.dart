import 'package:fsi_courier_app/core/config.dart';
import 'package:fsi_courier_app/core/constants.dart';
import 'package:fsi_courier_app/core/models/failed_delivery_reason.dart';

/// Model for the remote application configuration.
///
/// Endpoint: `GET /api/mbl/app-config`
class AppConfig {
  final bool success;
  final ConfigData data;

  AppConfig({required this.success, required this.data});

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    return AppConfig(
      success: json['success'] ?? false,
      data: ConfigData.fromJson(json['data'] ?? {}),
    );
  }
}

class ConfigData {
  final double minFreeStorageGb;
  final int syncRetentionDays;
  final List<String> supportedMediaExtensions;
  final List<String> supportedMediaTypes;
  final int maxBarcodesPerBatch;
  final int maxFailedDeliveryAttempts;
  final int tatDays;

  /// NEW v3.6 — Localized reasons if included in config.
  final List<FailedDeliveryReason> failedDeliveryReasons;

  // ── Phase 2 (App Configuration admin dashboard) ─────────────────────────
  // Backend-editable retention policy + feature toggles. Default to today's
  // `constants.dart`/dart-define values, so a first-run/offline app (or a
  // response missing these keys) behaves identically to before this field
  // existed.
  final int localDataRetentionDays;
  final int paidDeliveryRetentionDays;
  final bool enableGlobalSearch;

  /// Bagsakan is a distinct, optional mobile workflow — a real standalone
  /// kill-switch (unlike bulk-update/sync-stream, which were either
  /// redundant with this one or core plumbing that must always run, and so
  /// were never made admin-toggleable).
  final bool featureBagsakan;

  /// Mirrors the `SECURE_SCREENSHOTS` dart-define default. Only gates
  /// specific recipient-PII screens (see `SecureView`), never login/splash,
  /// so resolving it after login via this config is safe.
  final bool secureScreenshots;

  ConfigData({
    this.minFreeStorageGb = 1.0,
    this.syncRetentionDays = 30,
    this.supportedMediaExtensions = const [],
    this.supportedMediaTypes = const [],
    this.maxBarcodesPerBatch = 500,
    this.maxFailedDeliveryAttempts = 3,
    this.tatDays = 5,
    this.failedDeliveryReasons = const [],
    this.localDataRetentionDays = kLocalDataRetentionDays,
    this.paidDeliveryRetentionDays = kPaidDeliveryRetentionDays,
    this.enableGlobalSearch = kEnableGlobalSearch,
    this.featureBagsakan = true,
    this.secureScreenshots = kSecureScreenshots,
  });

  factory ConfigData.fromJson(Map<String, dynamic> json) {
    return ConfigData(
      minFreeStorageGb: (json['min_free_storage_gb'] ?? 1.0).toDouble(),
      syncRetentionDays: json['sync_retention_days'] ?? 30,
      supportedMediaExtensions: List<String>.from(
        json['supported_media_extensions'] ?? [],
      ),
      supportedMediaTypes: List<String>.from(
        json['supported_media_types'] ?? [],
      ),
      maxBarcodesPerBatch: json['max_barcodes_per_batch'] ?? 500,
      maxFailedDeliveryAttempts: json['max_failed_delivery_attempts'] ?? 3,
      tatDays: json['tat_days'] ?? 5,
      failedDeliveryReasons: (json['failed_delivery_reasons'] as List? ?? [])
          .map((e) => FailedDeliveryReason.fromJson(e))
          .toList(),
      localDataRetentionDays:
          json['local_data_retention_days'] ?? kLocalDataRetentionDays,
      paidDeliveryRetentionDays:
          json['paid_delivery_retention_days'] ?? kPaidDeliveryRetentionDays,
      enableGlobalSearch: json['enable_global_search'] ?? kEnableGlobalSearch,
      featureBagsakan: json['feature_bagsakan'] ?? true,
      secureScreenshots: json['secure_screenshots'] ?? kSecureScreenshots,
    );
  }

  Map<String, dynamic> toJson() => {
    'min_free_storage_gb': minFreeStorageGb,
    'sync_retention_days': syncRetentionDays,
    'supported_media_extensions': supportedMediaExtensions,
    'supported_media_types': supportedMediaTypes,
    'max_barcodes_per_batch': maxBarcodesPerBatch,
    'max_failed_delivery_attempts': maxFailedDeliveryAttempts,
    'tat_days': tatDays,
    'local_data_retention_days': localDataRetentionDays,
    'paid_delivery_retention_days': paidDeliveryRetentionDays,
    'enable_global_search': enableGlobalSearch,
    'feature_bagsakan': featureBagsakan,
    'secure_screenshots': secureScreenshots,
  };
}
