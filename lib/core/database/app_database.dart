// DOCS: docs/development-standards.md
// DOCS: docs/core/database.md — update that file when you edit this one.

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Singleton SQLite database instance for the ITMS app.
///
/// SQLite is used as a **temporary operational data store** only.
/// The backend server remains the authoritative system.
///
/// Tables:
/// - [local_deliveries]     — deliveries stored after dispatch acceptance.
/// - [delivery_update_queue] — offline update queue pending sync to server.
class AppDatabase {
  AppDatabase._();

  static const int kVersion = 22;

  static Database? _instance;
  static Future<Database>? _openFuture;

  /// When set (tests only), open this path instead of the app documents path.
  static String? debugDatabasePath;

  /// Returns the open database, initializing it on first call.
  static Future<Database> getInstance({bool recoverInterrupted = true}) async {
    if (_instance != null && _instance!.isOpen) return _instance!;

    // Case 1: An initialization is already in progress, wait for it.
    if (_openFuture != null) return await _openFuture!;

    // Case 2: No initialization in progress, start one.
    _openFuture = _open(recoverInterrupted: recoverInterrupted);
    try {
      _instance = await _openFuture;
      return _instance!;
    } catch (e) {
      // If opening fails, reset the future so we can retry on the next call.
      _openFuture = null;
      rethrow;
    }
  }

  /// Closes and forgets the singleton (unit tests with sqflite_ffi).
  static Future<void> debugResetForTests() async {
    final db = _instance;
    _instance = null;
    _openFuture = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  static Future<Database> _open({required bool recoverInterrupted}) async {
    final path =
        debugDatabasePath ?? p.join(await getDatabasesPath(), 'fsi_courier.db');
    final db = await openDatabase(
      path,
      version: kVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    // sqflite blocks execute() inside all open callbacks (onConfigure, onOpen).
    // Running PRAGMAs here — after openDatabase() returns a live handle — is
    // the only reliable way to apply connection-level tuning.
    await _applyPragmas(db);
    // This runs once per database open, before any flush can start. A previous
    // process may have died after sending a request but before storing its receipt.
    if (recoverInterrupted) {
      await db.rawUpdate(
        "UPDATE sync_operations SET status = 'pending', last_attempt_at = NULL "
        "WHERE status = 'processing'",
      );
      // Older app versions treated rejected delivery updates as synced. Requeue
      // retained evidence once; only a durable receipt may complete it now.
      await db.rawUpdate(
        "UPDATE sync_operations SET status = 'pending', retry_count = 0, "
        "last_attempt_at = NULL, last_error = 'Awaiting server history acknowledgement' "
        "WHERE status = 'synced' AND operation_type = 'UPDATE_STATUS' "
        "AND barcode NOT LIKE 'BAGSAKAN_%' AND last_error LIKE 'Resolved:%' "
        "AND payload_json IS NOT NULL AND payload_json != '{}'",
      );
    }
    return db;
  }

  /// Applies performance PRAGMAs on an already-open database connection.
  /// Failures are non-fatal: the app continues with SQLite defaults.
  static Future<void> _applyPragmas(Database db) async {
    try {
      // Use rawQuery for PRAGMAs to avoid "Queries can be performed using
      // SQLiteDatabase query or rawQuery methods only" DatabaseExceptions.
      await db.rawQuery('PRAGMA journal_mode=WAL');
      await db.rawQuery('PRAGMA synchronous=NORMAL');
      await db.rawQuery('PRAGMA temp_store=MEMORY');
      await db.rawQuery('PRAGMA mmap_size=67108864');
      await db.rawQuery('PRAGMA busy_timeout=5000');
    } catch (e) {
      // Log but never crash — SQLite defaults are safe fallbacks.
      debugPrint('[DB] PRAGMA setup warning (non-fatal): $e');
    }
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE local_deliveries (
        id              INTEGER PRIMARY KEY AUTOINCREMENT,
        barcode         TEXT    UNIQUE NOT NULL,
        tracking_number TEXT,
        recipient_name  TEXT,
        delivery_address TEXT,
        delivery_status  TEXT    NOT NULL DEFAULT 'FOR_DELIVERY',
        mail_type        TEXT,
        product          TEXT,
        dispatch_code    TEXT,
        raw_json         TEXT    NOT NULL,
        created_at       INTEGER NOT NULL,
        updated_at       INTEGER NOT NULL,
        delivered_at     INTEGER,
        completed_at     INTEGER,
        server_updated_at INTEGER,
        sync_status      TEXT    NOT NULL DEFAULT 'clean',
        is_archived      INTEGER NOT NULL DEFAULT 0,
        rts_verification_status TEXT NOT NULL DEFAULT 'unvalidated',
        piece_count      INTEGER NOT NULL DEFAULT 1,
        piece_index      INTEGER NOT NULL DEFAULT 1,
        allowed_statuses TEXT,
        data_checksum    TEXT,
        bagsakan_id      INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE bagsakan_groups (
        id           INTEGER PRIMARY KEY AUTOINCREMENT,
        name         TEXT    NOT NULL,
        description  TEXT,
        status       TEXT    NOT NULL DEFAULT 'draft',
        submitted_at INTEGER,
        is_archived  INTEGER NOT NULL DEFAULT 0,
        created_at   INTEGER NOT NULL,
        updated_at   INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE delivery_update_queue (
        id              INTEGER PRIMARY KEY AUTOINCREMENT,
        courier_id      TEXT,
        barcode         TEXT    NOT NULL,
        payload_json    TEXT    NOT NULL,
        sync_status     TEXT    NOT NULL DEFAULT 'pending',
        error_message   TEXT,
        attempt_count   INTEGER NOT NULL DEFAULT 0,
        created_at      INTEGER NOT NULL,
        updated_at      INTEGER NOT NULL,
        synced_at       INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_operations (
        id               TEXT PRIMARY KEY,
        courier_id       TEXT,
        barcode          TEXT NOT NULL,
        operation_type   TEXT NOT NULL,
        payload_json     TEXT NOT NULL,
        media_paths_json TEXT,
        status           TEXT NOT NULL DEFAULT 'pending',
        retry_count      INTEGER NOT NULL DEFAULT 0,
        last_error       TEXT,
        created_at       INTEGER NOT NULL,
        last_attempt_at  INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE error_logs (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        level      TEXT    NOT NULL DEFAULT 'error',
        context    TEXT    NOT NULL,
        message    TEXT    NOT NULL,
        detail     TEXT,
        barcode    TEXT,
        created_at INTEGER NOT NULL
      )
    ''');
  }

  static Future<void> _onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    Future<void> addColumn(String sql) async {
      try {
        await db.execute(sql);
      } catch (e) {
        // Log info only — "duplicate column" is common during dev hot-restarts
        // or interrupted migrations, and should not be a fatal error.
        debugPrint('[DB] Migration info (add column): $e');
      }
    }

    if (oldVersion < 2) {
      // v2: add courier_id to delivery_update_queue for per-courier isolation.
      // Existing rows get NULL, which the DAO treats as belonging to the
      // current user (safe because logout already cleared foreign-user rows).
      await addColumn(
        'ALTER TABLE delivery_update_queue ADD COLUMN courier_id TEXT',
      );
    }
    if (oldVersion < 3) {
      // v3: add paid_at to local_deliveries.
      // Once a delivery is part of a paid payout, paid_at is set to the
      // timestamp when the payout was marked paid. The cleanup service uses
      // this to enforce a 1-day retention (kPaidDeliveryRetentionDays) for
      // paid records — shorter than the standard retention — for privacy.
      await addColumn(
        'ALTER TABLE local_deliveries ADD COLUMN paid_at INTEGER',
      );
    }
    if (oldVersion < 4) {
      // v4: add delivered_at to local_deliveries.
      // Set when a delivery transitions to the 'delivered' status so the
      // dashboard offline count and the delivered list use the same
      // today-only filter, matching the server's delivered_today figure.
      await addColumn(
        'ALTER TABLE local_deliveries ADD COLUMN delivered_at INTEGER',
      );
      // Backfill existing delivered records using updated_at as a proxy.
      try {
        await db.execute(
          "UPDATE local_deliveries SET delivered_at = updated_at "
          "WHERE delivery_status = 'delivered' AND delivered_at IS NULL",
        );
      } catch (e) {
        debugPrint('[DB] Migration warning (backfill delivered_at): $e');
      }
    }
    if (oldVersion < 6) {
      // v6: add completed_at to local_deliveries.
      // This timestamp is used for all terminal statuses (delivered, failed-delivery, misrouted)
      // so that the today-only filter can be applied consistently across
      // all of them.
      await addColumn(
        'ALTER TABLE local_deliveries ADD COLUMN completed_at INTEGER',
      );
      // Backfill completed_at from delivered_at or updated_at.
      try {
        await db.execute(
          "UPDATE local_deliveries SET completed_at = COALESCE(delivered_at, updated_at) "
          "WHERE delivery_status IN ('delivered', 'FAILED_DELIVERY', 'MISROUTED')",
        );
      } catch (e) {
        debugPrint('[DB] Migration warning (backfill completed_at): $e');
      }
    }
    if (oldVersion < 7) {
      // v7: Add mobile-only offline sync architecture components
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS sync_operations (
            id               TEXT PRIMARY KEY,
            courier_id       TEXT,
            barcode          TEXT NOT NULL,
            operation_type   TEXT NOT NULL,
            payload_json     TEXT NOT NULL,
            media_paths_json TEXT,
            status           TEXT NOT NULL DEFAULT 'pending',
            retry_count      INTEGER NOT NULL DEFAULT 0,
            last_error       TEXT,
            created_at       INTEGER NOT NULL,
            last_attempt_at  INTEGER
          )
        ''');
      } catch (e) {
        debugPrint('[DB] Migration info (create sync_operations): $e');
      }

      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN server_updated_at INTEGER",
      );
      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'clean'",
      );
      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN is_archived INTEGER NOT NULL DEFAULT 0",
      );
    }
    if (oldVersion < 8) {
      // v8: add rts_verification_status (legacy) to local_deliveries.
      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN rts_verification_status TEXT NOT NULL DEFAULT 'unvalidated'",
      );
    }
    if (oldVersion < 9) {
      // v9: add error_logs table for on-device diagnostic logging.
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS error_logs (
            id         INTEGER PRIMARY KEY AUTOINCREMENT,
            level      TEXT    NOT NULL DEFAULT 'error',
            context    TEXT    NOT NULL,
            message    TEXT    NOT NULL,
            detail     TEXT,
            barcode    TEXT,
            created_at INTEGER NOT NULL
          )
        ''');
      } catch (e) {
        debugPrint('[DB] Migration info (create error_logs): $e');
      }
    }
    if (oldVersion < 10) {
      // v10: add index on sync_operations(courier_id, status) to speed up
      // the sync-lock barcode query that runs on every delivery list load.
      try {
        await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_sync_courier '
          'ON sync_operations(courier_id, status)',
        );
      } catch (e) {
        debugPrint('[DB] Migration info (create index): $e');
      }
    }
    if (oldVersion < 11) {
      // v11: rename legacy 'RTS' delivery_status values to 'FAILED_DELIVERY'
      try {
        await db.execute(
          "UPDATE local_deliveries SET delivery_status = 'FAILED_DELIVERY' "
          "WHERE delivery_status = 'RTS'",
        );
      } catch (e) {
        debugPrint('[DB] Migration warning (rename RTS): $e');
      }
    }
    if (oldVersion < 12) {
      // v12: Keep rts_verification_status as per requirement.
      // (This slot is preserved to maintain version numbering)
    }
    if (oldVersion < 14) {
      // v14: Normalise legacy 'PENDING' delivery_status values to 'FOR_DELIVERY'
      try {
        await db.execute(
          "UPDATE local_deliveries SET delivery_status = 'FOR_DELIVERY' "
          "WHERE delivery_status = 'PENDING'",
        );
      } catch (e) {
        debugPrint('[DB] Migration warning (normalize PENDING): $e');
      }
    }
    if (oldVersion < 13) {
      // v13: Restore rts_verification_status if it was renamed to failed_delivery_verification_status
      final cols = await db.rawQuery('PRAGMA table_info(local_deliveries)');
      final hasModern = cols.any(
        (c) => c['name'] == 'failed_delivery_verification_status',
      );
      final hasLegacy = cols.any((c) => c['name'] == 'rts_verification_status');

      if (hasModern && !hasLegacy) {
        try {
          await db.execute(
            'ALTER TABLE local_deliveries RENAME COLUMN failed_delivery_verification_status TO rts_verification_status',
          );
        } catch (e) {
          debugPrint('[DB] Migration failed (rename): $e');
          await addColumn(
            "ALTER TABLE local_deliveries ADD COLUMN rts_verification_status TEXT NOT NULL DEFAULT 'unvalidated'",
          );
        }
      } else if (!hasLegacy) {
        await addColumn(
          "ALTER TABLE local_deliveries ADD COLUMN rts_verification_status TEXT NOT NULL DEFAULT 'unvalidated'",
        );
      }
    }
    if (oldVersion < 15) {
      // v15: drop paid_at column from local_deliveries.
      try {
        await db.execute('ALTER TABLE local_deliveries DROP COLUMN paid_at');
      } catch (e) {
        debugPrint('[DB] Migration warning (drop column): $e');
      }
    }
    if (oldVersion < 16) {
      // v16: Add v3.6 compliance fields for piece counts, transitions, and checksums.
      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN piece_count INTEGER NOT NULL DEFAULT 1",
      );
      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN piece_index INTEGER NOT NULL DEFAULT 1",
      );
      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN allowed_statuses TEXT",
      );
      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN data_checksum TEXT",
      );
    }
    if (oldVersion < 17) {
      // v17: Add product column to local_deliveries.
      await addColumn("ALTER TABLE local_deliveries ADD COLUMN product TEXT");
    }
    if (oldVersion < 18) {
      // v18: Preservation of version numbering (previously account_number).
    }
    if (oldVersion < 19) {
      // v19: Preservation of version numbering.
    }
    if (oldVersion < 20) {
      // v20: Add bagsakan_groups table and bagsakan_id column to local_deliveries.
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS bagsakan_groups (
            id           INTEGER PRIMARY KEY AUTOINCREMENT,
            name         TEXT    NOT NULL,
            description  TEXT,
            status       TEXT    NOT NULL DEFAULT 'draft',
            submitted_at INTEGER,
            created_at   INTEGER NOT NULL,
            updated_at   INTEGER NOT NULL
          )
        ''');
      } catch (e) {
        debugPrint('[DB] Migration info (create bagsakan_groups): $e');
      }
      await addColumn(
        "ALTER TABLE local_deliveries ADD COLUMN bagsakan_id INTEGER",
      );
    }

    if (oldVersion < 21) {
      // v21: Ensure status and submitted_at exist in bagsakan_groups (Fix for missing columns).
      await addColumn(
        "ALTER TABLE bagsakan_groups ADD COLUMN status TEXT NOT NULL DEFAULT 'draft'",
      );
      await addColumn(
        "ALTER TABLE bagsakan_groups ADD COLUMN submitted_at INTEGER",
      );
    }

    if (oldVersion < 22) {
      // v22: Add is_archived column to bagsakan_groups
      await db.execute(
        'ALTER TABLE bagsakan_groups ADD COLUMN is_archived INTEGER DEFAULT 0',
      );
    }
  }

  /// Deletes ALL rows from [local_deliveries] and [delivery_update_queue].
  /// Called on logout and on session-fingerprint mismatch at login to prevent
  /// stale data from a previous user/server being visible to the next user.
  ///
  /// Callers that wipe the table **must also** reset
  /// [AuthStorage.setLastSyncTime] to `0` (or the next bootstrap will run a
  /// useless delta sync against an empty DB). See [DeliveryBootstrapService].
  static Future<void> clearAllDeliveryData() async {
    final db = await getInstance();
    await db.delete('local_deliveries');
    await db.delete('delivery_update_queue');
    await db.delete('sync_operations');
    await db.delete('error_logs');
    await db.delete('bagsakan_groups');
  }
}
