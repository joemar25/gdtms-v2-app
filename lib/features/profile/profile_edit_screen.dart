// DOCS: docs/development-standards.md
// DOCS: docs/features/profile.md — update that file when you edit this one.

// =============================================================================
// profile_edit_screen.dart
// =============================================================================
//
// Purpose:
//   Allows the authenticated courier to update their profile information,
//   including display name, email, and profile picture.
//
// Key behaviours:
//   • Online-only — profile updates require an active internet connection.
//     No sync queue; all changes go direct to the API.
//   • Profile picture — gallery pick (resized), multipart POST /me/media via
//     [ProfileService], then URL included in PATCH /me. Size/type validated.
//   • Form fields — validated before submission; PATCH /me for text fields.
//   • Loading overlay — blocks double-submit while save is in flight.
//   • Local persist — on success, [AuthNotifier.updateCourierProfile] writes
//     display fields only (courier id for sync is never changed).
//
// Navigation:
//   Route: /profile/edit
//   Pushed from: ProfileScreen
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/auth/auth_provider.dart';
import 'package:fsi_courier_app/core/auth/courier_session_provider.dart';
import 'package:fsi_courier_app/core/providers/connectivity_provider.dart';
import 'package:fsi_courier_app/core/services/profile_service.dart';
import 'package:fsi_courier_app/shared/helpers/snackbar_helper.dart';
import 'package:fsi_courier_app/shared/widgets/loading_overlay.dart';
import 'package:fsi_courier_app/shared/widgets/app_header_bar.dart';
import 'package:fsi_courier_app/shared/helpers/formatters.dart';
import 'package:fsi_courier_app/shared/widgets/offline_banner.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';

class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _middleNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();

  File? _profileImage;
  bool _loading = false;
  final _picker = ImagePicker();
  bool get isDark => Theme.of(context).brightness == Brightness.dark;

  @override
  void initState() {
    super.initState();
    _loadCurrentProfile();
  }

  void _loadCurrentProfile() {
    final courier = ref.read(courierSessionProvider).courier;
    if (courier != null) {
      _usernameController.text = courier['name']?.toString() ?? '';
      _firstNameController.text = courier['first_name']?.toString() ?? '';
      _middleNameController.text = courier['middle_name']?.toString() ?? '';
      _lastNameController.text = courier['last_name']?.toString() ?? '';
      _emailController.text = courier['email']?.toString() ?? '';
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _firstNameController.dispose();
    _middleNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    // Downscale for mobile upload — API allows 10MB; keep quality high enough
    // for an avatar without shipping multi‑megapixel originals.
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 85,
    );
    if (picked == null) return;

    final file = File(picked.path);
    final bytes = await file.length();
    if (bytes > ProfileService.maxBytes) {
      if (!mounted) return;
      showErrorNotification(
        context,
        'Photo is too large (max 10MB). Choose a smaller image.',
      );
      return;
    }

    setState(() => _profileImage = file);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final connStatus = ref.read(connectionStatusProvider);
    if (connStatus != ConnectionStatus.online) {
      showErrorNotification(
        context,
        connStatus == ConnectionStatus.apiUnreachable
            ? 'Cannot save profile — server unavailable.'
            : 'Profile updates require an internet connection.',
      );
      return;
    }

    setState(() => _loading = true);

    try {
      final api = ref.read(apiClientProvider);
      final profile = ProfileService.instance;

      final payload = <String, dynamic>{
        'name': _usernameController.text.trim(),
        'first_name': _firstNameController.text.trim().toUpperCase(),
        'middle_name': _middleNameController.text.trim().toUpperCase(),
        'last_name': _lastNameController.text.trim().toUpperCase(),
        'email': _emailController.text.trim(),
      };

      // 1) Upload new photo first (multipart /me/media) — abort save on failure
      // so we never PATCH text while the courier thinks the photo went through.
      if (_profileImage != null) {
        final bytes = await _profileImage!.readAsBytes();
        final filename = _profileImage!.path.split(RegExp(r'[/\\]')).last;
        final safeName = filename.isEmpty || !filename.contains('.')
            ? 'profile_picture.jpg'
            : filename;

        final uploadResult = await profile.uploadProfileMedia(
          api,
          bytes: bytes,
          filename: safeName,
        );

        if (uploadResult is! ApiSuccess<Map<String, dynamic>>) {
          if (!mounted) return;
          final msg = switch (uploadResult) {
            ApiServerError<Map<String, dynamic>>(:final message) => message,
            ApiBadRequest<Map<String, dynamic>>(:final message) => message,
            ApiNetworkError<Map<String, dynamic>>(:final message) => message,
            ApiValidationError<Map<String, dynamic>>(:final message) =>
              message ?? 'Photo rejected by server.',
            _ => 'Profile picture upload failed.',
          };
          showErrorNotification(context, msg);
          return;
        }

        final url = ProfileService.mediaUrlFromResponse(uploadResult.data);
        if (url == null || url.isEmpty) {
          if (!mounted) return;
          showErrorNotification(
            context,
            'Photo uploaded but no URL returned. Try again.',
          );
          return;
        }
        payload['profile_picture_url'] = url;
      }

      // 2) PATCH text fields (+ optional photo URL for clients that need it).
      final result = await profile.updateProfile(api, payload: payload);

      if (!mounted) return;

      if (result is ApiSuccess<Map<String, dynamic>>) {
        final data = ProfileService.courierFromResponse(result.data);
        if (data != null) {
          // Ensure picture URL is present even if PATCH body omitted it.
          if (payload['profile_picture_url'] != null &&
              (data['profile_picture_url'] == null ||
                  data['profile_picture_url'].toString().isEmpty)) {
            data['profile_picture_url'] = payload['profile_picture_url'];
          }
          // Profile fields only — preserve courier id for sync queue / wipe key.
          await ref.read(authProvider.notifier).updateCourierProfile(data);
          ProfileService.markFetchedNow();
        }
        if (!mounted) return;
        showSuccessNotification(context, 'Profile updated successfully.');
        Navigator.pop(context);
      } else {
        final msg = switch (result) {
          ApiValidationError<Map<String, dynamic>>(:final message) =>
            message ?? 'Validation failed.',
          ApiBadRequest<Map<String, dynamic>>(:final message) => message,
          ApiNetworkError<Map<String, dynamic>>(:final message) => message,
          _ => 'Failed to update profile.',
        };
        showErrorNotification(context, msg);
      }
    } catch (e) {
      if (mounted) showErrorNotification(context, 'Failed to save changes: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final courier = ref.watch(courierSessionProvider).courier;
    final currentProfilePic = courier?['profile_picture_url']?.toString();

    return LoadingOverlay(
      isLoading: _loading,
      child: DsAppScaffold(
        appBar: const AppHeaderBar(title: 'Edit Profile'),
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            DSSpacing.xl,
            DSSpacing.xl,
            DSSpacing.xl,
            DSSpacing.xl,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ConnectionStatusBanner(
                  isMinimal: true,
                  margin: EdgeInsets.only(bottom: DSSpacing.lg),
                ), // ── Profile Picture ──────────────────────────────────────
                Center(
                  child: GestureDetector(
                    onTap: _pickImage,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 110,
                          height: 110,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isDark
                                ? DSColors.secondarySurfaceDark
                                : DSColors.secondarySurfaceLight,
                            border: Border.all(
                              color: DSColors.primary.withValues(
                                alpha: DSStyles.alphaMuted,
                              ),
                              width: DSStyles.strokeWidth,
                            ),
                            image: _profileImage != null
                                ? DecorationImage(
                                    image: FileImage(_profileImage!),
                                    fit: BoxFit.cover,
                                  )
                                : (currentProfilePic != null &&
                                          currentProfilePic.isNotEmpty
                                      ? DecorationImage(
                                          image: NetworkImage(
                                            currentProfilePic,
                                          ),
                                          fit: BoxFit.cover,
                                        )
                                      : null),
                            boxShadow: DSStyles.shadowXS(context),
                          ),
                          child:
                              _profileImage == null &&
                                  (currentProfilePic == null ||
                                      currentProfilePic.isEmpty)
                              ? Icon(
                                  Icons.person_rounded,
                                  size: 50,
                                  color: isDark
                                      ? DSColors.labelTertiaryDark
                                      : DSColors.labelTertiary,
                                )
                              : null,
                        ),
                        Positioned(
                          bottom: 0,
                          right: 2,
                          child: Container(
                            padding: EdgeInsets.all(DSSpacing.sm),
                            decoration: const BoxDecoration(
                              color: DSColors.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.camera_alt_rounded,
                              color: DSColors.white,
                              size: DSIconSize.sm,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ).dsHeroEntry(),
                ),
                DSSpacing.hSm,
                Center(
                  child: Text(
                    'Tap to change photo',
                    style: DSTypography.caption().copyWith(
                      fontSize: DSTypography.sizeSm,
                      color: isDark
                          ? DSColors.labelSecondaryDark
                          : DSColors.labelSecondary,
                    ),
                  ),
                ),
                DSSpacing.hXl,

                // ── Username ─────────────────────────────────────────────
                _fieldLabel('Username'),
                const SizedBox(height: DSSpacing.sm),
                TextFormField(
                  controller: _usernameController,
                  decoration: const InputDecoration(
                    hintText: 'Your display name',
                  ),
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Username is required' : null,
                ).dsFieldEntry(delay: DSAnimations.stagger(1)),
                DSSpacing.hMd,

                // ── First Name ───────────────────────────────────────────
                _fieldLabel('First Name'),
                const SizedBox(height: DSSpacing.sm),
                TextFormField(
                  controller: _firstNameController,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseFormatter()],
                  decoration: const InputDecoration(hintText: 'e.g. JUAN'),
                  validator: (v) =>
                      v == null || v.isEmpty ? 'First name is required' : null,
                ).dsFieldEntry(delay: DSAnimations.stagger(2)),
                DSSpacing.hMd,

                // ── Middle Name ──────────────────────────────────────────
                _fieldLabel('Middle Name'),
                const SizedBox(height: DSSpacing.sm),
                TextFormField(
                  controller: _middleNameController,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseFormatter()],
                  decoration: const InputDecoration(hintText: 'Optional'),
                ).dsFieldEntry(delay: DSAnimations.stagger(3)),
                DSSpacing.hMd,

                // ── Last Name ────────────────────────────────────────────
                _fieldLabel('Last Name'),
                const SizedBox(height: DSSpacing.sm),
                TextFormField(
                  controller: _lastNameController,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [UpperCaseFormatter()],
                  decoration: const InputDecoration(hintText: 'e.g. DELA CRUZ'),
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Last name is required' : null,
                ).dsFieldEntry(delay: DSAnimations.stagger(4)),
                DSSpacing.hMd,

                // ── Email ────────────────────────────────────────────────
                _fieldLabel('Email'),
                const SizedBox(height: DSSpacing.sm),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    hintText: 'you@example.com',
                  ),
                  validator: (v) {
                    if (v == null || v.isEmpty) return 'Email is required';
                    if (!RegExp(
                      r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$',
                    ).hasMatch(v)) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ).dsFieldEntry(delay: DSAnimations.stagger(5)),
                DSSpacing.hXl,

                // ── Save Button ──────────────────────────────────────────
                FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                    shape: RoundedRectangleBorder(
                      borderRadius: DSStyles.cardRadius,
                    ),
                  ),
                  child: Text(
                    'Save Changes',
                    style: DSTypography.button().copyWith(
                      fontSize: DSTypography.sizeMd,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ).dsCtaEntry(delay: DSAnimations.stagger(6)),
                DSSpacing.hXl,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: DSTypography.label().copyWith(
        fontSize: DSTypography.sizeMd,
        fontWeight: FontWeight.w600,
        color: isDark ? DSColors.labelPrimaryDark : DSColors.labelPrimary,
      ),
    );
  }
}
