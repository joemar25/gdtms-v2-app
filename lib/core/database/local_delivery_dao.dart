// DOCS: docs/development-standards.md
// DOCS: docs/core/database.md — update that file when you edit this one.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'package:fsi_courier_app/core/config.dart';
import 'package:fsi_courier_app/core/database/app_database.dart';
import 'package:fsi_courier_app/core/database/bagsakan_dao.dart';
import 'package:fsi_courier_app/core/models/local_delivery.dart';
import 'package:fsi_courier_app/core/sync/sync_upsert_policy.dart';
import 'package:fsi_courier_app/shared/helpers/date_format_helper.dart';
import 'package:fsi_courier_app/shared/helpers/delivery_helper.dart';
import 'package:fsi_courier_app/core/models/delivery_status.dart';

/// Data access object for the [local_deliveries] table.
class LocalDeliveryDao {
  const LocalDeliveryDao._();

  static const LocalDeliveryDao instance = LocalDeliveryDao._();

  Future<Database> get _db => AppDatabase.getInstance();

  // ── Visibility window helpers ──────────────────────────────────────────────

  /// Converts a [minutes] value from config into milliseconds.
  /// Returns `null` when [minutes] is 0 (= no window, production mode).
  static int? _windowMs(int minutes) {
    if (minutes <= 0) return null;
    return minutes * Duration.millisecondsPerMinute;
  }

  /// Returns a SQL `AND completed_at >= ?` clause + arg list for a rolling
  /// visibility window, or an empty string + empty list when no window is set.
  ///
  /// The [timestampColumn] is the column to compare against (usually
  /// `completed_at` for FAILED_DELIVERY / MISROUTED, `created_at` for FOR_DELIVERY).
  ///
  /// Usage:
  /// ```dart
  /// final (clause, args) = _windowClause(kFailedDeliveryVisibilityWindowMinutes);
  /// where += clause;
  /// whereArgs.addAll(args);
  /// ```
  static (String, List<Object>) _windowClause(
    int minutes, {
    String timestampColumn = 'completed_at',
  }) {
    final ms = _windowMs(minutes);
    if (ms == null) return ('', []);
    final cutoff = DateTime.now().millisecondsSinceEpoch - ms;
    debugPrint(
      '[DAO] visibility window active: ${minutes}min for $timestampColumn '
      '(cutoff=${DateTime.fromMillisecondsSinceEpoch(cutoff)})',
    );
    return ('AND COALESCE($timestampColumn, 0) >= ? ', [cutoff]);
  }

  /// Inserts (or replaces) the delivery objects from the eligibility response
  /// into local storage, binding them to the accepting [dispatchCode].
  ///
  /// Deliveries with no resolvable barcode are silently skipped.
  Future<void> insertAll(
    List<Map<String, dynamic>> deliveries, {
    required String dispatchCode,
    String? tat,
    String? transmittalDate,
  }) async {
    final db = await _db;
    final batch = db.batch();
    for (final json in deliveries) {
      final delivery = LocalDelivery.fromJson(
        json,
        dispatchCode: dispatchCode,
        tat: tat,
        transmittalDate: transmittalDate,
      );
      if (delivery.barcode.isEmpty) continue;

      if (delivery.failedDeliveryVerifEnum.isVerified) {
        debugPrint(
          '[DAO] Purging verified item during insertAll: ${delivery.barcode}',
        );
        batch.delete(
          'local_deliveries',
          where: 'barcode COLLATE NOCASE = ?',
          whereArgs: [delivery.barcode],
        );
        continue;
      }

      batch.insert(
        'local_deliveries',
        delivery.toDb(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Updates only [delivery_status] and [updated_at] for the given [barcode].
  /// Used for optimistic local updates when a rider submits offline.
  ///
  /// Issue #8: Also touches [bagsakan_groups.updated_at] when the delivery
  /// belongs to a Bagsakan group so the group list sorts correctly.
  Future<void> updateStatus(String barcode, String status) async {
    final db = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'local_deliveries',
      {
        'delivery_status': status.toUpperCase(),
        'updated_at': now,
        if (status.toUpperCase() == kStatusDelivered) 'delivered_at': now,
        if (status.toUpperCase() == kStatusDelivered ||
            status.toUpperCase() == kStatusFailedDelivery ||
            status.toUpperCase() == kStatusMisrouted)
          'completed_at': now,
        'sync_status': 'dirty',
      },
      where: 'barcode = ?',
      whereArgs: [barcode],
    );

    // Touch the parent Bagsakan group's updated_at so the group list re-sorts.
    final rows = await db.query(
      'local_deliveries',
      columns: ['bagsakan_id'],
      where: 'barcode = ?',
      whereArgs: [barcode],
      limit: 1,
    );
    final bagsakanId = rows.isNotEmpty
        ? rows.first['bagsakan_id'] as int?
        : null;
    if (bagsakanId != null) {
      await BagsakanDao.instance.touchBagsakanGroupUpdatedAt(bagsakanId);
    }
  }

  /// Refreshes a record's indexed fields and [rawJson] from a fresh API response.
  /// Called after a successful GET or PATCH while online.
  Future<void> updateFromJson(String barcode, Map<String, dynamic> json) async {
    final db = await _db;
    // Always uppercase — server returns UPPERCASE (e.g. 'DELIVERED').
    // All DAO queries filter on uppercase values; storing lowercase makes
    // the record invisible to countVisibleDelivered / getVisibleDeliveredPaged
    // until the next syncFromApi pass overwrites it.
    final status = (json['delivery_status']?.toString() ?? 'FOR_DELIVERY')
        .toUpperCase();
    final now = DateTime.now().millisecondsSinceEpoch;

    // Parse rts_verification_status from fresh API response.
    // Get existing raw_json to merge
    final existing = await getByBarcode(barcode);
    final existingJson = existing?.toDeliveryMap() ?? {};
    final mergedJson = {...existingJson, ...json};

    // Parse rts_verification_status from fresh API response.
    final failedDeliveryVerifStatus =
        json['rts_verification_status']?.toString() ??
        existing?.rtsVerificationStatus;

    final values = <String, dynamic>{
      'delivery_status': status,
      'mail_type': json['mail_type']?.toString() ?? existing?.mailType,
      'product': json['product']?.toString() ?? existing?.product,
      'recipient_name':
          json['recipient_name']?.toString() ?? existing?.recipientName,
      'delivery_address':
          json['recipient_address']?.toString() ?? existing?.deliveryAddress,
      'raw_json': jsonEncode(mergedJson),
      'updated_at': now,
      'sync_status': 'clean',
      'piece_count': json['piece_count'] as int? ?? existing?.pieceCount ?? 1,
      'piece_index': json['piece_index'] as int? ?? existing?.pieceIndex ?? 1,
      'allowed_statuses': jsonEncode(
        (json['allowed_statuses'] as List?)?.cast<String>() ??
            existing?.allowedStatuses ??
            const [],
      ),
      'data_checksum':
          json['data_checksum']?.toString() ?? existing?.dataChecksum,
    };

    if (status == kStatusDelivered ||
        status == kStatusFailedDelivery ||
        status == kStatusMisrouted) {
      values['completed_at'] = now;
    }

    // Rule: if the record is now verified (RTS), purge it from local DB immediately.
    // Verified items are no longer part of the courier's active workload and must
    // be removed to ensure they cannot be accessed or viewed again.
    final verifEnum = FailedDeliveryVerificationStatus.fromString(
      failedDeliveryVerifStatus,
    );
    if (verifEnum.isVerified) {
      debugPrint('[DAO] Purging verified item during updateFromJson: $barcode');
      await db.delete(
        'local_deliveries',
        where: 'barcode = ?',
        whereArgs: [barcode],
      );
      return;
    }

    if (failedDeliveryVerifStatus != null) {
      values['rts_verification_status'] = failedDeliveryVerifStatus;
    }

    await db.update(
      'local_deliveries',
      values,
      where: 'barcode = ?',
      whereArgs: [barcode],
    );

    // Preserve the original delivered_at — prefer the server's delivered_date,
    // fall back to transaction_at, then now. COALESCE keeps the earlier value
    // on subsequent syncs so the timestamp is never overwritten.
    if (status == 'DELIVERED') {
      // Only use delivered_date — transaction_at is the package creation date,
      // not the delivery completion date. Using it would push delivered_at
      // to a past date and exclude the item from the today-filter.
      final dateStr = json['delivered_date']?.toString();
      int deliveredAt = now;
      if (dateStr != null && dateStr.isNotEmpty) {
        final parsedDate = parseServerDate(dateStr);
        if (parsedDate != null) {
          deliveredAt = parsedDate.millisecondsSinceEpoch;
        } else {
          deliveredAt = now;
        }
      }
      await db.rawUpdate(
        'UPDATE local_deliveries SET delivered_at = COALESCE(delivered_at, ?) WHERE barcode = ?',
        [deliveredAt, barcode],
      );
    }
  }

  /// Marks a specific delivery as 'clean' (synced).
  Future<void> markClean(String barcode) async {
    final db = await _db;
    await db.update(
      'local_deliveries',
      {
        'sync_status': 'clean',
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'barcode COLLATE NOCASE = ?',
      whereArgs: [barcode],
    );
  }

  // ─── MARK: Bagsakan (Legacy) ────────────────────────────────────────────────
  // Note: Most Bagsakan operations have been moved to BagsakanDao.
  // Use bagsakanDaoProvider instead.

  /// Inserts (or replaces) delivery items from the `GET /deliveries` API response.
  /// Uses [LocalDelivery.fromApiItem] which tolerates both eligibility-response
  /// field names and delivery-API field names.
  ///
  /// ## Reconciliation Rules
  ///
  /// - If the SERVER returns an item with a *terminal* status (`delivered`,
  ///   `failed_delivery`, `misrouted`) the local record is **always** updated so that
  ///   manual web-app status changes are reflected on the mobile device.
  ///
  /// - If the SERVER returns an item with a *pending* status, local terminal
  ///   records are **not** downgraded (prevents a courier's confirmed delivery
  ///   from reverting to pending during a background sync).
  ///
  /// - `delivered_at` and `completed_at` timestamps are always corrected from
  ///   the server-provided date fields so the today-filter works accurately.
  ///
  /// [serverStatus] — the status bucket this batch was fetched from (e.g.
  /// `'FOR_DELIVERY'`, `'DELIVERED'`, `'FAILED_DELIVERY'`). Pass it so the DAO can apply the right rule.
  Future<void> insertAllFromApiItems(
    List<Map<String, dynamic>> items, {
    String dispatchCode = '',
    String serverStatus = 'FOR_DELIVERY',
  }) async {
    debugPrint(
      '[DAO] insertAllFromApiItems: ${items.length} items, status=$serverStatus',
    );
    final db = await _db;

    // Collect all local records so we can decide what to do per-item.
    final existingRows = await db.query(
      'local_deliveries',
      columns: ['barcode', 'sync_status', 'bagsakan_id', 'data_checksum'],
    );
    final syncStatusByBarcode = <String, String?>{
      for (final row in existingRows)
        row['barcode'] as String: row['sync_status'] as String?,
    };
    // The server delivery-list response never includes bagsakan_id.
    // Preserve the local assignment so ConflictAlgorithm.replace doesn't wipe it.
    final bagsakanIdByBarcode = <String, int?>{
      for (final row in existingRows)
        row['barcode'] as String: row['bagsakan_id'] as int?,
    };
    // P5: skip SQLite rewrite when server data_checksum matches local.
    final checksumByBarcode = <String, String?>{
      for (final row in existingRows)
        row['barcode'] as String: row['data_checksum'] as String?,
    };

    final terminalStatuses = {
      kStatusDelivered,
      kStatusFailedDelivery,
      kStatusMisrouted,
    };
    final batch = db.batch();
    final serverStatusUpper = serverStatus.toUpperCase();
    var skippedUnchanged = 0;

    for (final json in items) {
      final delivery = LocalDelivery.fromApiItem(
        json,
        dispatchCode: dispatchCode,
        serverStatus: serverStatusUpper,
      );
      if (delivery.barcode.isEmpty) continue;

      // Special rule: if the server reports it as verified (RTS), it must be purged
      // immediately. Verified items are no longer part of the courier's active workload.
      if (delivery.failedDeliveryVerifEnum.isVerified) {
        debugPrint(
          '[DAO] Purging verified item during sync: ${delivery.barcode}',
        );
        batch.delete(
          'local_deliveries',
          where: 'barcode = ?',
          whereArgs: [delivery.barcode],
        );
        continue;
      }

      final syncStatus = syncStatusByBarcode[delivery.barcode];
      final isDirty = syncStatus == 'dirty';
      final isServerTerminal = terminalStatuses.contains(serverStatusUpper);

      // P5: identical checksum → no real server change; skip write (accuracy-safe).
      if (SyncUpsertPolicy.shouldSkipUnchangedChecksum(
        isDirty: isDirty,
        existingChecksum: checksumByBarcode[delivery.barcode],
        incomingChecksum: delivery.dataChecksum,
      )) {
        skippedUnchanged++;
        continue;
      }

      if (isDirty) {
        // Rule: Never overwrite status of dirty (unsynced courier update).
        // Clean terminal records CAN be updated by the server (e.g. web admin correction).
        // Only correct timestamps if available.
        if (delivery.deliveredAt != null || delivery.completedAt != null) {
          batch.update(
            'local_deliveries',
            {
              if (delivery.deliveredAt != null)
                'delivered_at': delivery.deliveredAt,
              if (delivery.completedAt != null)
                'completed_at': delivery.completedAt,
            },
            where: 'barcode = ?',
            whereArgs: [delivery.barcode],
          );
        }
        continue;
      }

      // If it is terminal on the server, we always want the server's state
      // (either it's a new terminal state, or upgrading from pending to terminal).
      if (isServerTerminal) {
        batch.update(
          'local_deliveries',
          {
            'delivery_status': delivery.deliveryStatus,
            'mail_type': delivery.mailType,
            'product': delivery.product,
            'raw_json': delivery.rawJson,
            'updated_at': delivery.updatedAt,
            if (delivery.deliveredAt != null)
              'delivered_at': delivery.deliveredAt,
            if (delivery.completedAt != null)
              'completed_at': delivery.completedAt,
            // Always refresh so pay-status badge stays current without
            // requiring a full re-insert (ConflictAlgorithm.ignore skips it).
            'rts_verification_status': delivery.rtsVerificationStatus,
            'piece_count': delivery.pieceCount,
            'piece_index': delivery.pieceIndex,
            'allowed_statuses': jsonEncode(delivery.allowedStatuses),
            'data_checksum': delivery.dataChecksum,
          },
          where: 'barcode = ?',
          whereArgs: [delivery.barcode],
        );
        // If the row didn't exist at all, the update above does nothing, so we
        // also insert — but only for genuinely new rows (IGNORE keeps existing
        // rows untouched, preserving dispatch_code, created_at, etc.).
        batch.insert(
          'local_deliveries',
          delivery.toDb(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        continue;
      }

      // Default for pending items: upsert the record (new item or same-status update).
      // Since it's pending on the server, it's safe to replace.
      // Preserve local bagsakan_id — the server delivery-list response never
      // returns this field, so replace would wipe any existing group assignment.
      final dbMap = Map<String, dynamic>.from(delivery.toDb());
      final existingBagsakanId = bagsakanIdByBarcode[delivery.barcode];
      if (existingBagsakanId != null) {
        dbMap['bagsakan_id'] = existingBagsakanId;
      }
      batch.insert(
        'local_deliveries',
        dbMap,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
    final totalRows = await db.rawQuery(
      'SELECT COUNT(*) as c FROM local_deliveries',
    );
    debugPrint(
      '[DAO] insertAllFromApiItems done — total rows in DB: '
      '${totalRows.first['c']}, skipped_unchanged=$skippedUnchanged',
    );
  }

  // ── Read ──────────────────────────────────────────────────────────────────────────────

  /// Returns the count of deliveries matching [status].
  ///
  /// NOTE: This excludes deliveries assigned to a Bagsakan group (bagsakan_id IS NOT NULL)
  /// to ensure they are only actionable through the Bagsakan workflow.
  /// Total rows in [local_deliveries] (any status, including archived).
  ///
  /// Used by bootstrap to decide **full status sweep vs delta**: an empty table
  /// with a non-zero [AuthStorage.lastSyncTime] cannot be repaired by delta.
  Future<int> countAllRows() async {
    final db = await _db;
    final res = await db.rawQuery('SELECT COUNT(*) AS c FROM local_deliveries');
    return Sqflite.firstIntValue(res) ?? 0;
  }

  Future<int> countByStatus(String status) async {
    final db = await _db;
    final res = await db.rawQuery(
      'SELECT COUNT(*) FROM local_deliveries '
      'WHERE delivery_status COLLATE NOCASE = ? '
      'AND COALESCE(is_archived, 0) = 0 '
      'AND bagsakan_id IS NULL',
      [status.toUpperCase()],
    );
    if (status.toUpperCase() == 'FOR_DELIVERY') {
      // Diagnostic: dump distinct statuses and archived counts to trace pending=0.
      final dist = await db.rawQuery(
        "SELECT delivery_status, COALESCE(is_archived,0) as arch, COUNT(*) as n "
        "FROM local_deliveries GROUP BY delivery_status, arch",
      );
      debugPrint(
        '[DAO] countByStatus(pending)=${Sqflite.firstIntValue(res) ?? 0} — breakdown: $dist',
      );
    }
    return Sqflite.firstIntValue(res) ?? 0;
  }

  /// Returns all barcodes for locally-pending deliveries.
  /// Used by [DeliveryBootstrapService] to identify which items need
  /// priority reconciliation against the server on the next sync.
  Future<Set<String>> getPendingBarcodes() async {
    final db = await _db;
    final rows = await db.query(
      'local_deliveries',
      columns: ['barcode'],
      where:
          "delivery_status COLLATE NOCASE IN ('FOR_DELIVERY') "
          "AND COALESCE(is_archived, 0) = 0 "
          "AND bagsakan_id IS NULL ",
    );
    return rows.map((r) => r['barcode'] as String).toSet();
  }

  /// Returns all deliveries with the given [status], ordered by [created_at].
  Future<List<LocalDelivery>> getByStatus(String status) async {
    final db = await _db;
    final rows = await db.query(
      'local_deliveries',
      where:
          'delivery_status COLLATE NOCASE = ? '
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL ',
      whereArgs: [status.toUpperCase()],
      orderBy: 'updated_at DESC',
    );
    return rows.map(LocalDelivery.fromDb).toList();
  }

  /// Paginated variant of [getByStatus].
  ///
  /// NOTE: This excludes deliveries assigned to a Bagsakan group (bagsakan_id IS NOT NULL).
  Future<List<LocalDelivery>> getByStatusPaged(
    String status, {
    int limit = 30,
    int offset = 0,
  }) async {
    final db = await _db;

    String where =
        'delivery_status COLLATE NOCASE = ? '
        'AND COALESCE(is_archived, 0) = 0 '
        'AND bagsakan_id IS NULL ';
    List<Object?> whereArgs = [status.toUpperCase()];

    // Apply testing window for FOR_DELIVERY if configured.
    if (status.toUpperCase() == 'FOR_DELIVERY') {
      final (wClause, wArgs) = _windowClause(
        kForDeliveryVisibilityWindowMinutes,
        timestampColumn: 'created_at',
      );
      where += ' $wClause';
      whereArgs.addAll(wArgs);
    }

    final rows = await db.query(
      'local_deliveries',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'updated_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(LocalDelivery.fromDb).toList();
  }

  /// Paginated variant of [getVisibleFailedDelivery].
  ///
  /// NOTE: This excludes deliveries assigned to a Bagsakan group (bagsakan_id IS NOT NULL).
  Future<List<LocalDelivery>> getVisibleFailedDeliveryPaged({
    int limit = 30,
    int offset = 0,
  }) async {
    final db = await _db;
    // Production: no date filter — items persist until verified or archived.
    // Testing: apply rolling window from kFailedDeliveryVisibilityWindowHours.
    final (windowClause, windowArgs) = _windowClause(
      kFailedDeliveryVisibilityWindowMinutes,
    );
    final rows = await db.query(
      'local_deliveries',
      where:
          "delivery_status COLLATE NOCASE = 'FAILED_DELIVERY' "
          "AND COALESCE(rts_verification_status, 'unvalidated') COLLATE NOCASE NOT IN ('verified_with_pay', 'verified_no_pay') "
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL '
          '$windowClause',
      whereArgs: [...windowArgs],
      orderBy: 'updated_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(LocalDelivery.fromDb).toList();
  }

  /// Paginated variant of [getVisibleMisrouted].
  ///
  /// NOTE: This excludes deliveries assigned to a Bagsakan group (bagsakan_id IS NOT NULL).
  Future<List<LocalDelivery>> getVisibleMisroutedPaged({
    int limit = 30,
    int offset = 0,
  }) async {
    final db = await _db;
    // Production: no date filter — items persist until archived by the server.
    // Testing: apply rolling window from kMisroutedVisibilityWindowMinutes.
    final (windowClause, windowArgs) = _windowClause(
      kMisroutedVisibilityWindowMinutes,
    );
    final rows = await db.query(
      'local_deliveries',
      where:
          "delivery_status COLLATE NOCASE IN ('$kStatusMisrouted') "
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL '
          '$windowClause',
      whereArgs: [...windowArgs],
      orderBy: 'updated_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(LocalDelivery.fromDb).toList();
  }

  /// Paginated variant of [getVisibleDelivered].
  ///
  /// NOTE: This excludes deliveries assigned to a Bagsakan group (bagsakan_id IS NOT NULL).
  Future<List<LocalDelivery>> getVisibleDeliveredPaged({
    int limit = 30,
    int offset = 0,
  }) async {
    final db = await _db;
    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    final tomorrowStart = DateTime(
      now.year,
      now.month,
      now.day + 1,
    ).millisecondsSinceEpoch;
    final rows = await db.query(
      'local_deliveries',
      where:
          "delivery_status COLLATE NOCASE = 'DELIVERED' "
          'AND delivered_at >= ? AND delivered_at < ? '
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL',
      whereArgs: [todayStart, tomorrowStart],
      orderBy: 'updated_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(LocalDelivery.fromDb).toList();
  }

  /// Searches deliveries by [query] filtered to a specific [status].
  /// For the 'delivered' status, restricts to today's range.
  Future<List<LocalDelivery>> searchByStatusAndQuery(
    String status,
    String query, {
    int limit = 300,
  }) async {
    if (query.trim().isEmpty) return [];
    final db = await _db;
    final q = '%${query.trim()}%';

    String where;
    List<Object?> whereArgs;

    if (status.toUpperCase() == 'DELIVERED') {
      final now = DateTime.now();
      final todayStart = DateTime(
        now.year,
        now.month,
        now.day,
      ).millisecondsSinceEpoch;
      final tomorrowStart = DateTime(
        now.year,
        now.month,
        now.day + 1,
      ).millisecondsSinceEpoch;
      where =
          "(barcode LIKE ? OR recipient_name LIKE ? COLLATE NOCASE) "
          "AND delivery_status COLLATE NOCASE = 'DELIVERED' "
          'AND delivered_at >= ? AND delivered_at < ? '
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL ';
      whereArgs = [q, q, todayStart, tomorrowStart];
    } else if (status.toUpperCase() == 'FAILED_DELIVERY') {
      final (wClause, wArgs) = _windowClause(
        kFailedDeliveryVisibilityWindowMinutes,
      );
      where =
          "(barcode LIKE ? OR recipient_name LIKE ? COLLATE NOCASE) "
          "AND delivery_status COLLATE NOCASE = 'FAILED_DELIVERY' "
          // Exclude verified failed-delivery items — once verified the courier can no longer act.
          "AND COALESCE(rts_verification_status, 'unvalidated') COLLATE NOCASE NOT IN ('verified_with_pay', 'verified_no_pay') "
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL '
          '$wClause';
      whereArgs = [q, q, ...wArgs];
    } else if (status.toUpperCase() == kStatusMisrouted) {
      final (wClause, wArgs) = _windowClause(kMisroutedVisibilityWindowMinutes);
      where =
          "(barcode LIKE ? OR recipient_name LIKE ? COLLATE NOCASE) "
          "AND delivery_status COLLATE NOCASE = ? "
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL '
          '$wClause';
      whereArgs = [q, q, status.toUpperCase(), ...wArgs];
    } else if (status.toUpperCase() == 'FOR_DELIVERY') {
      final (wClause, wArgs) = _windowClause(
        kForDeliveryVisibilityWindowMinutes,
        timestampColumn: 'created_at',
      );
      where =
          '(barcode LIKE ? OR recipient_name LIKE ? COLLATE NOCASE) AND delivery_status COLLATE NOCASE = ? '
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL '
          '$wClause';
      whereArgs = [q, q, status.toUpperCase(), ...wArgs];
    } else {
      where =
          '(barcode LIKE ? OR recipient_name LIKE ? COLLATE NOCASE) AND delivery_status COLLATE NOCASE = ? '
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL ';
      whereArgs = [q, q, status.toUpperCase()];
    }

    final rows = await db.query(
      'local_deliveries',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'updated_at DESC',
      limit: limit,
    );
    return rows.map(LocalDelivery.fromDb).toList();
  }

  /// Returns the delivery matching [barcode], or `null` if not found.
  Future<LocalDelivery?> getByBarcode(String barcode) async {
    final db = await _db;
    final rows = await db.query(
      'local_deliveries',
      where: 'barcode COLLATE NOCASE = ?',
      whereArgs: [barcode],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LocalDelivery.fromDb(rows.first);
  }

  Future<List<LocalDelivery>> searchByQuery(
    String query, {
    int limit = 30,
  }) async {
    if (query.trim().isEmpty) return [];
    final db = await _db;
    final q = '%${query.trim()}%';
    final rows = await db.query(
      'local_deliveries',
      where:
          '(barcode LIKE ? COLLATE NOCASE OR recipient_name LIKE ? COLLATE NOCASE) '
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL',
      whereArgs: [q, q],
      orderBy: 'updated_at DESC',
      limit: limit,
    );
    return rows.map(LocalDelivery.fromDb).toList();
  }

  /// Variant of [searchByQuery] restricted to deliveries that are actionable
  /// for delivery — PENDING or unverified FAILED_DELIVERY only.
  ///
  /// Used by the scan (POD) screen as a UX pre-filter. DELIVERED and MISROUTED are
  /// intentionally excluded: they are not valid delivery targets.
  ///
  ///   - `PENDING`          — any non-archived pending record
  ///   - `FAILED_DELIVERY` (RTS) — completed_at is today AND
  ///     rts_verification_status is NOT verified AND attempts < kMaxDeliveryAttempts
  ///
  /// MISROUTED, DELIVERED, and RTS with $kMaxDeliveryAttempts+ attempts are intentionally excluded —
  /// those are terminal states the courier cannot act on via POD scan.
  ///
  /// [DeliveryUpdateScreen._load] still calls [isVisibleToRider] as the
  /// canonical hard gate — this method is purely a performance and UX
  /// optimisation that avoids an N+1 per-match check in the scan screen.
  Future<List<LocalDelivery>> searchVisibleByQuery(
    String query, {
    int limit = 30,
  }) async {
    if (query.trim().isEmpty) return [];
    final db = await _db;
    final q = '%${query.trim()}%';
    final rows = await db.rawQuery(
      '''
      SELECT * FROM local_deliveries
      WHERE (barcode LIKE ? COLLATE NOCASE OR recipient_name LIKE ? COLLATE NOCASE)
        AND COALESCE(is_archived, 0) = 0
        AND bagsakan_id IS NULL
        AND (
          -- FOR_DELIVERY: any non-archived pending record
          (delivery_status COLLATE NOCASE IN ('FOR_DELIVERY','FOR_REDELIVERY'))

          -- FAILED_DELIVERY: include unverified failed deliveries (attempts >= $kMaxDeliveryAttempts are
          -- excluded by the Dart post-filter below because attempts live in raw_json).
          OR (delivery_status COLLATE NOCASE = 'FAILED_DELIVERY'
              AND COALESCE(rts_verification_status, 'unvalidated') COLLATE NOCASE NOT IN ('verified_with_pay', 'verified_no_pay'))
        )
      ORDER BY updated_at DESC
      LIMIT $limit
      ''',
      [q, q],
    );

    final deliveries = rows.map(LocalDelivery.fromDb).toList();

    // Post-filter: exclude RTS with $kMaxDeliveryAttempts+ attempts.
    // MISROUTED and DELIVERED are already excluded by the SQL WHERE clause.
    return deliveries.where((d) => d.isValidForDelivery).toList();
  }

  /// Returns delivered items whose [delivered_at] falls within today
  /// (i.e. transaction_date / delivered_date from the server is today).
  ///
  /// Strictly bounded to [todayStart, tomorrowStart) so only deliveries
  /// with an actual delivery date of today are shown.
  ///
  /// and must not resurface in the list.
  Future<List<LocalDelivery>> getVisibleDelivered() async {
    final db = await _db;
    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    final tomorrowStart = DateTime(
      now.year,
      now.month,
      now.day + 1,
    ).millisecondsSinceEpoch;
    final rows = await db.query(
      'local_deliveries',
      where:
          "delivery_status COLLATE NOCASE = 'DELIVERED' "
          'AND delivered_at >= ? AND delivered_at < ? '
          'AND COALESCE(is_archived, 0) = 0 '
          'AND bagsakan_id IS NULL',
      whereArgs: [todayStart, tomorrowStart],
      orderBy: 'updated_at DESC',
    );
    return rows.map(LocalDelivery.fromDb).toList();
  }

  /// Returns the count of delivered items whose [delivered_at] is today AND
  /// that have NOT yet been paid.
  ///
  /// request payout for.
  Future<int> countVisibleDelivered() async {
    final db = await _db;
    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    final tomorrowStart = DateTime(
      now.year,
      now.month,
      now.day + 1,
    ).millisecondsSinceEpoch;
    final res = await db.rawQuery(
      'SELECT COUNT(*) FROM local_deliveries '
      "WHERE delivery_status COLLATE NOCASE = 'DELIVERED' "
      'AND delivered_at >= ? AND delivered_at < ? '
      'AND COALESCE(is_archived, 0) = 0 '
      'AND bagsakan_id IS NULL',
      [todayStart, tomorrowStart],
    );
    final count = Sqflite.firstIntValue(res) ?? 0;
    // Log all delivered rows to diagnose date filter issues
    final allDelivered = await db.rawQuery(
      "SELECT barcode, delivered_at, completed_at FROM local_deliveries WHERE delivery_status COLLATE NOCASE='DELIVERED' LIMIT 5",
    );
    debugPrint(
      '[DAO] countVisibleDelivered: $count today (todayStart=$todayStart)',
    );
    for (final r in allDelivered) {
      debugPrint(
        '[DAO]   barcode=${r['barcode']} delivered_at=${r['delivered_at']} completed_at=${r['completed_at']}',
      );
    }
    return count;
  }

  /// Returns the count of unverified FAILED_DELIVERY items in the local DB.
  ///
  /// Visibility rule: items remain until they are verified by the hub
  /// (`rts_verification_status` → verified_with_pay / verified_no_pay)
  /// or the server stops returning them (reassigned / removed → is_archived).
  ///
  /// When [kFailedDeliveryVisibilityWindowHours] > 0 (testing mode), items
  /// older than the window are excluded.
  Future<int> countVisibleFailedDelivery() async {
    final db = await _db;
    final (wClause, wArgs) = _windowClause(
      kFailedDeliveryVisibilityWindowMinutes,
    );
    final res = await db.rawQuery(
      "SELECT COUNT(*) FROM local_deliveries "
      "WHERE delivery_status COLLATE NOCASE = 'FAILED_DELIVERY' "
      // Exclude all verified failed-delivery items (with or without pay).
      "AND COALESCE(rts_verification_status, 'unvalidated') COLLATE NOCASE NOT IN ('verified_with_pay', 'verified_no_pay') "
      'AND COALESCE(is_archived, 0) = 0 '
      'AND bagsakan_id IS NULL '
      '$wClause',
      wArgs,
    );
    return Sqflite.firstIntValue(res) ?? 0;
  }

  /// Returns the count of MISROUTED items in the local DB.
  ///
  /// Visibility rule: items remain until the server stops returning them
  /// (i.e., they have been reassigned to another courier → is_archived).
  ///
  /// When [kMisroutedVisibilityWindowMinutes] > 0 (testing mode), items
  /// disappear from the list after N minutes from [completed_at].
  Future<int> countVisibleMisrouted() async {
    final db = await _db;
    final (wClause, wArgs) = _windowClause(kMisroutedVisibilityWindowMinutes);
    final res = await db.rawQuery(
      'SELECT COUNT(*) FROM local_deliveries '
      "WHERE delivery_status COLLATE NOCASE IN ('$kStatusMisrouted') "
      'AND COALESCE(is_archived, 0) = 0 '
      'AND bagsakan_id IS NULL '
      '$wClause',
      wArgs,
    );
    return Sqflite.firstIntValue(res) ?? 0;
  }

  /// Returns `true` when [barcode] would appear in one of the courier's active
  /// list screens. This is the canonical hard gate used by the scan screen —
  /// a courier must not be able to open a delivery that is not in their workload.
  ///
  /// ## Visibility rules (strictly enforced)
  ///
  /// | Status          | Visible when                                                                    |
  /// |-----------------|---------------------------------------------------------------------------------|
  /// | FOR_DELIVERY    | Not archived. Remains until delivered / failed / MISROUTED by the server.             |
  /// | DELIVERED       | `delivered_at` is today (today-only — payout tracking window).                  |
  /// | FAILED_DELIVERY | Not verified (`rts_verification_status` is `unvalidated`). Remains until       |
  /// |                 | verified by hub OR status changes to DELIVERED / MISROUTED.                           |
  /// |                 | Items with $kMaxDeliveryAttempts+ attempts are still visible but locked (cannot act via POD scan).  |
  /// | MISROUTED       | Not archived. Remains until the server stops returning it                       |
  /// |                 | (i.e., reassigned to another courier → is_archived by removeStaleLocalPending). |
  /// | other           | Never visible.                                                                  |
  ///
  /// Used by the scan screen to gate navigation — a courier must not be able
  /// to open a delivery that is not in their active list.
  Future<bool> isVisibleToRider(String barcode) async {
    final db = await _db;
    // SELECT * so that LocalDelivery.fromDb() (used for attempt-count parsing
    // in the failedDelivery case) receives every column it expects.
    final rows = await db.query(
      'local_deliveries',
      where: 'barcode COLLATE NOCASE = ?',
      whereArgs: [barcode],
      limit: 1,
    );
    if (rows.isEmpty) {
      debugPrint('[DAO] isVisibleToRider($barcode) -> NO ROW');
      return false;
    }

    final row = rows.first;
    final statusStr = (row['delivery_status'] as String? ?? '').toUpperCase();
    final isArchived = (row['is_archived'] as int? ?? 0) != 0;
    final bagsakanId = row['bagsakan_id'] as int?;

    if (isArchived || bagsakanId != null) {
      debugPrint(
        '[DAO] isVisibleToRider($barcode) -> archived=$isArchived bagsakanId=$bagsakanId',
      );
      return false;
    }

    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    final tomorrowStart = DateTime(
      now.year,
      now.month,
      now.day + 1,
    ).millisecondsSinceEpoch;

    final ds = DeliveryStatus.fromString(statusStr);

    switch (ds) {
      case DeliveryStatus.pending:
        // Testing window: if set, apply rolling filter on created_at.
        final fdWindowMs = _windowMs(kForDeliveryVisibilityWindowMinutes);
        if (fdWindowMs != null) {
          final createdAt = row['created_at'] as int? ?? 0;
          final cutoff = DateTime.now().millisecondsSinceEpoch - fdWindowMs;
          if (createdAt < cutoff) {
            debugPrint(
              '[DAO] isVisibleToRider($barcode) -> pending window expired '
              '(createdAt=$createdAt cutoff=$cutoff) -> false',
            );
            return false;
          }
        }
        debugPrint('[DAO] isVisibleToRider($barcode) -> pending -> true');
        return true;

      case DeliveryStatus.delivered:
        final deliveredAt = row['delivered_at'] as int? ?? 0;
        final visible =
            deliveredAt >= todayStart && deliveredAt < tomorrowStart;
        debugPrint(
          '[DAO] isVisibleToRider($barcode) -> delivered_at=$deliveredAt visible=$visible',
        );
        return visible;

      case DeliveryStatus.failedDelivery:
        final failedDeliveryVerif =
            (row['rts_verification_status'] as String? ?? 'unvalidated')
                .toLowerCase();
        if (failedDeliveryVerif == 'verified_with_pay' ||
            failedDeliveryVerif == 'verified_no_pay') {
          debugPrint(
            '[DAO] isVisibleToRider($barcode) -> failedDelivery verif=$failedDeliveryVerif -> false',
          );
          return false;
        }
        // Testing window: if set, apply rolling hour filter on completed_at.
        final fdWindowMs = _windowMs(kFailedDeliveryVisibilityWindowMinutes);
        if (fdWindowMs != null) {
          final completedAt = row['completed_at'] as int? ?? 0;
          final cutoff = DateTime.now().millisecondsSinceEpoch - fdWindowMs;
          if (completedAt < cutoff) {
            debugPrint(
              '[DAO] isVisibleToRider($barcode) -> failedDelivery window expired '
              '(completedAt=$completedAt cutoff=$cutoff) -> false',
            );
            return false;
          }
        }
        try {
          final ld = LocalDelivery.fromDb(row);
          final attempts = getAttemptsCountFromMap(ld.toDeliveryMap());
          debugPrint(
            '[DAO] isVisibleToRider($barcode) -> failedDelivery attempts=$attempts -> visible=true (locked if >=$kMaxDeliveryAttempts)',
          );
          return true;
        } catch (e) {
          debugPrint(
            '[DAO] isVisibleToRider($barcode) -> failedDelivery parse error: $e',
          );
          return false;
        }

      case DeliveryStatus.misrouted:
        // Testing window: if set, apply rolling hour filter on completed_at.
        final misroutedWindowMs = _windowMs(kMisroutedVisibilityWindowMinutes);
        if (misroutedWindowMs != null) {
          final completedAt = row['completed_at'] as int? ?? 0;
          final cutoff =
              DateTime.now().millisecondsSinceEpoch - misroutedWindowMs;
          if (completedAt < cutoff) {
            debugPrint(
              '[DAO] isVisibleToRider($barcode) -> MISROUTED window expired '
              '(completedAt=$completedAt cutoff=$cutoff) -> false',
            );
            return false;
          }
        }
        debugPrint('[DAO] isVisibleToRider($barcode) -> MISROUTED -> true');
        return true;

      default:
        debugPrint(
          '[DAO] isVisibleToRider($barcode) -> default false for statusStr=$statusStr',
        );
        return false;
    }
  }

  /// Deletes ALL rows from [local_deliveries].
  /// Used by [DeliveryBootstrapService.clearAndSyncFromApi] to force a fresh
  /// load from the server (e.g. "Reload from Server" action on Sync screen).
  Future<void> deleteAll() async {
    final db = await _db;
    await db.delete('local_deliveries');
  }

  /// Archives (sets `is_archived = 1`) any local item whose barcode is NOT
  /// present in [serverBarcodes] — the full set returned by the server across
  /// ALL status pages during the latest full sync cycle.
  ///
  /// ## What this removes
  ///
  /// - **FOR_DELIVERY**: Cancelled, reassigned, or removed from the courier's
  ///   workload by a web admin. These are archived so they disappear from
  ///   the pending list but can be recovered if the admin reverses the action.
  ///
  /// - **FAILED_DELIVERY**: If the server no longer returns a FAILED_DELIVERY
  ///   barcode at all, it has been reassigned to another courier or removed
  ///   from the system. Archive it so the courier cannot interact with it.
  ///
  /// - **MISROUTED**: If the server no longer returns a MISROUTED barcode,
  ///   the item has been reassigned to the correct branch/courier. Archive it.
  ///
  /// ## What this does NOT touch
  ///
  /// - **DELIVERED**: Never archived here — kept for payout tracking.
  /// - **Dirty records** (`sync_status = 'dirty'`): Skipped — the courier
  ///   has a pending offline update that has not reached the server yet.
  ///   Removing it here would silently drop a queued status change.
  ///
  /// ## Safety guard
  ///
  /// Only called during a **FULL** sync (when `updatedSince` is null/0).
  /// Never called during a DELTA sync, because a delta response only covers
  /// *changed* items and cannot determine whether unchanged items are gone.
  Future<void> removeStaleLocalPending(Set<String> serverBarcodes) async {
    if (serverBarcodes.isEmpty) return;
    final db = await _db;

    // Collect all local active (non-DELIVERED, non-dirty) records to check.
    final activeRows = await db.query(
      'local_deliveries',
      columns: ['barcode'],
      where:
          "delivery_status COLLATE NOCASE IN ('$kStatusForDelivery', '$kStatusFailedDelivery', '$kStatusMisrouted') "
          "AND COALESCE(sync_status, '') != 'dirty' "
          "AND bagsakan_id IS NULL",
    );

    final staleBarcodes = activeRows
        .map((r) => r['barcode'] as String)
        .where((b) => !serverBarcodes.contains(b))
        .toList();

    if (staleBarcodes.isEmpty) return;

    debugPrint(
      '[DAO] removeStaleLocalPending: archiving ${staleBarcodes.length} stale barcodes '
      '(not in server set of ${serverBarcodes.length})',
    );

    // Set is_archived = 1 in batches to stay within SQLite parameter limits.
    const chunkSize = 50;
    for (var i = 0; i < staleBarcodes.length; i += chunkSize) {
      final chunk = staleBarcodes.skip(i).take(chunkSize).toList();
      final placeholders = List.filled(chunk.length, '?').join(',');
      // Archive all actionable statuses — not just FOR_DELIVERY.
      // FAILED_DELIVERY and MISROUTED items absent from the server have been
      // reassigned or removed and must not remain accessible to this courier.
      await db.update(
        'local_deliveries',
        {'is_archived': 1},
        where:
            "barcode IN ($placeholders) "
            "AND delivery_status COLLATE NOCASE IN ('$kStatusForDelivery', '$kStatusFailedDelivery', '$kStatusMisrouted')",
        whereArgs: chunk,
      );
    }
  }

  // ── Cleanup ───────────────────────────────────────────────────────────────

  Future<int> deleteOldSynced(int retentionMs) async {
    final db = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    final cutoff = now - retentionMs;

    // Skip any barcode that still has an unresolved sync operation so that
    // captured photos and delivery data are never lost before a successful sync.
    final count = await db.rawDelete(
      "DELETE FROM local_deliveries "
      "WHERE delivery_status COLLATE NOCASE IN ('$kStatusDelivered', '$kStatusFailedDelivery', '$kStatusMisrouted') "
      "AND updated_at < ? "
      "AND barcode NOT IN ("
      "  SELECT DISTINCT barcode FROM sync_operations "
      "  WHERE status IN ('pending', 'processing', 'failed', 'error', 'conflict')"
      ")",
      [cutoff],
    );

    return count;
  }

  /// Permanently deletes all failed-delivery records that have been verified
  /// by the hub team. These records are no longer actionable by the courier.
  Future<int> purgeVerifiedRecords() async {
    final db = await _db;
    // Guard: do not purge if an unresolved sync operation exists for this barcode.
    return await db.rawDelete(
      "DELETE FROM local_deliveries "
      "WHERE rts_verification_status COLLATE NOCASE IN ('verified_with_pay', 'verified_no_pay') "
      "AND barcode NOT IN ("
      "  SELECT DISTINCT barcode FROM sync_operations "
      "  WHERE status IN ('pending', 'processing', 'failed', 'error', 'conflict')"
      ")",
    );
  }
}
