// DOCS: docs/development-standards.md
// DOCS: docs/core/providers.md — update that file when you edit this one.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fsi_courier_app/core/models/api/app_config.dart';
import 'package:fsi_courier_app/core/services/app_config_service.dart';
import 'package:fsi_courier_app/design_system/widgets/molecules/ds_secure_view.dart';

class AppConfigNotifier extends Notifier<ConfigData> {
  AppConfigService get _service => ref.read(appConfigServiceProvider);

  @override
  ConfigData build() => ConfigData();

  /// Cache-only (no network) — call at every app boot, before navigation,
  /// so a previously-fetched server config applies from the first frame
  /// even fully offline. Without this, a courier who logged in once and
  /// simply reopens the app later (session persists, no fresh login) would
  /// keep getting dart-define defaults instead of the cached server values.
  Future<void> loadFromCache() async {
    final config = await _service.current();
    state = config;
    SecureViewManager.applyRemoteConfig(config.secureScreenshots);
  }

  /// Fetches the latest config from the server and applies it. Called once
  /// per login, alongside delivery bootstrap (see InitialSyncScreen), so a
  /// setting an admin changed since the last cache write is picked up.
  Future<void> load() async {
    final config = await _service.refresh();
    state = config;
    SecureViewManager.applyRemoteConfig(config.secureScreenshots);
  }
}

final appConfigProvider = NotifierProvider<AppConfigNotifier, ConfigData>(
  AppConfigNotifier.new,
);
