// DOCS: docs/development-standards.md
// DOCS: docs/core/auth.md — update that file when you edit this one.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fsi_courier_app/core/settings/app_settings.dart';
import 'package:fsi_courier_app/core/auth/auth_storage.dart';
import 'package:fsi_courier_app/core/database/app_database.dart';
import 'package:fsi_courier_app/core/services/profile_service.dart';

class AuthState {
  const AuthState({
    required this.isAuthenticated,
    required this.themeMode,
    this.courier,
    this.initialSyncCompleted = false,
  });

  final bool isAuthenticated;
  final ThemeMode themeMode;
  final Map<String, dynamic>? courier;
  final bool initialSyncCompleted;

  AuthState copyWith({
    bool? isAuthenticated,
    ThemeMode? themeMode,
    Map<String, dynamic>? courier,
    bool? initialSyncCompleted,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      themeMode: themeMode ?? this.themeMode,
      courier: courier ?? this.courier,
      initialSyncCompleted: initialSyncCompleted ?? this.initialSyncCompleted,
    );
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);

/// Provides the theme mode loaded at app startup before runApp.
/// Defaults to light if not overridden in main.dart.
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.light);

class AuthNotifier extends Notifier<AuthState> {
  AuthStorage get _authStorage => ref.read(authStorageProvider);
  AppSettings get _settings => ref.read(appSettingsProvider);

  @override
  AuthState build() {
    final initialTheme = ref.watch(initialThemeModeProvider);
    return AuthState(isAuthenticated: false, themeMode: initialTheme);
  }

  Future<void> initialize() async {
    // Start all reads concurrently to avoid sequential I/O blocking.
    final isAuthFuture = _authStorage.isAuthenticated();
    final courierFuture = _authStorage.getCourier();
    final themeModeFuture = _settings.getThemeMode();
    final lastCourierIdFuture = _authStorage.getLastCourierId();
    final initialSyncFuture = _authStorage.isInitialSyncCompleted();

    final isAuth = await isAuthFuture;
    final courier = await courierFuture;
    final themeMode = await themeModeFuture;
    final lastCourierId = await lastCourierIdFuture;
    final initialSync = await initialSyncFuture;

    if (isAuth && courier != null) {
      final currentCourierId = courier['id']?.toString().trim() ?? '';
      // Wipe local deliveries only when the **courier** identity truly changed
      // (different courier logged in). Profile field refreshes must not flip
      // `id` (see [updateCourierProfile] / [ProfileService.applyProfileUpdate]).
      if (currentCourierId.isNotEmpty &&
          lastCourierId != null &&
          currentCourierId != lastCourierId) {
        await AppDatabase.clearAllDeliveryData();
        // Empty DB + stale lastSyncTime would trap us in delta-only mode
        // and never re-download deliveries. Always reset the clock on wipe.
        await _authStorage.setLastSyncTime(0);
        await _authStorage.setNeedsFullResync(true);
        await _authStorage.setLastCourierId(currentCourierId);
      } else if (lastCourierId == null && currentCourierId.isNotEmpty) {
        await _authStorage.setLastCourierId(currentCourierId);
      }
    }

    state = state.copyWith(
      isAuthenticated: isAuth,
      courier: courier,
      themeMode: themeMode,
      initialSyncCompleted: initialSync,
    );
  }

  /// Full session write after **login** (or explicit identity replace).
  ///
  /// Prefer [updateCourierProfile] for `GET /me` / edit saves so sync identity
  /// (`id` / `lastCourierId`) is never disturbed by profile fields.
  Future<void> setAuthenticated({required Map<String, dynamic> courier}) async {
    await _authStorage.setCourier(courier);
    final id = courier['id']?.toString().trim() ?? '';
    if (id.isNotEmpty) {
      await _authStorage.setLastCourierId(id);
    }
    state = state.copyWith(isAuthenticated: true, courier: courier);
  }

  /// Merge profile API fields onto the current courier **without** changing
  /// sync identity. Safe for Profile tab refresh and edit-save.
  ///
  /// Returns the merged courier map (also written to secure storage).
  Future<Map<String, dynamic>> updateCourierProfile(
    Map<String, dynamic> incoming,
  ) async {
    final existing = state.courier;
    final merged = ProfileService.applyProfileUpdate(existing, incoming);
    await _authStorage.setCourier(merged);
    // Do **not** touch lastCourierId — identity is locked from login.
    state = state.copyWith(isAuthenticated: true, courier: merged);
    return merged;
  }

  Future<void> markInitialSyncCompleted() async {
    // Update in-memory first so router can leave /initial-sync even if
    // secure-storage write is slow or flaky.
    state = state.copyWith(initialSyncCompleted: true);
    try {
      await _authStorage.setInitialSyncCompleted(true);
    } catch (e) {
      // State already reflects completion for this session; persist best-effort.
      assert(() {
        // ignore: avoid_print
        print('[Auth] setInitialSyncCompleted failed: $e');
        return true;
      }());
    }
  }

  Future<void> clearAuth() async {
    await _authStorage.clearAll();
    try {
      await AppDatabase.getInstance().then((db) => db.delete('error_logs'));
    } catch (_) {}
    state = state.copyWith(
      isAuthenticated: false,
      courier: null,
      initialSyncCompleted: false,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _settings.setThemeMode(mode);
    state = state.copyWith(themeMode: mode);
  }

  Future<void> setDarkMode(bool enabled) =>
      setThemeMode(enabled ? ThemeMode.dark : ThemeMode.light);
}
