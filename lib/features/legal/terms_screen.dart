// DOCS: docs/development-standards.md
// DOCS: docs/features/legal.md — update that file when you edit this one.

// =============================================================================
// terms_screen.dart
// =============================================================================
//
// Purpose:
//   Displays the Terms & Conditions that couriers must accept before using
//   the app for the first time (or after the backend's Terms content changes).
//
//   Content is fetched from GET /terms-and-conditions (backend-managed) and
//   cached in SharedPreferences. A bundled `assets/legal/terms.md` copy is
//   used as an offline fallback ONLY when there's no cache yet and no
//   network — the acceptance gate must never fully strand a brand-new
//   courier with no connectivity.
//
//   Re-acceptance is driven by the API's `last_updated` field rather than a
//   hardcoded version constant: the accepted value is compared against the
//   most recently known `last_updated`, so the legal team can force every
//   courier to re-accept just by updating the policy on the web.
//
//   When [viewOnly] is false (default), an "Accept" button is shown pinned
//   to the bottom. It becomes active only after the user has scrolled to the
//   end.
//
//   When [viewOnly] is true (accessed via /terms?mode=view from the profile),
//   no accept button is shown.
//
// Routes:
//   /terms            — first-time / re-acceptance gate
//   /terms?mode=view  — read-only (from Profile → Legal section)
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fsi_courier_app/core/api/api_client.dart';
import 'package:fsi_courier_app/core/constants.dart';
import 'package:fsi_courier_app/shared/helpers/api_payload_helper.dart';
import 'package:fsi_courier_app/design_system/design_system.dart';
import 'package:fsi_courier_app/shared/widgets/app_header_bar.dart';

/// The bundled `assets/legal/terms.md` fallback's own effective date. Keep in
/// sync by hand whenever that file's content is updated.
const kBundledTermsLastUpdated = 'April 2026';

const _kTermsCacheKey = 'terms_content_cache_v1';
const _kTermsAcceptedKey = 'terms_accepted_last_updated';

/// Legacy flag from before Terms moved to the API — kept only to migrate
/// existing installs once without forcing a needless mass re-prompt.
const _kLegacyTermsAcceptedVersionKey = 'terms_accepted_version';
const _kLegacyTermsVersion = 'v1';

/// The `last_updated` value the app currently knows about: whatever's cached
/// from the last successful `/terms-and-conditions` fetch, else the bundled
/// fallback's own date. Used by both this screen and the router's
/// acceptance-gate redirect so they always agree.
Future<String> currentTermsLastUpdated() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_kTermsCacheKey);
  if (raw != null) {
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final lastUpdated = decoded['last_updated'] as String?;
      if (lastUpdated != null && lastUpdated.isNotEmpty) return lastUpdated;
    } catch (_) {
      // Corrupt cache entry — fall through to the bundled fallback.
    }
  }
  return kBundledTermsLastUpdated;
}

/// Fetches `/terms-and-conditions` and writes the result to the local cache
/// on success. Best-effort — silently does nothing on any failure (offline,
/// malformed response, etc.), so callers never need their own error
/// handling. Returns the fresh content/last_updated on success, or `null`
/// otherwise.
///
/// Single source of truth for the fetch-and-cache-write step: called both by
/// [_TermsScreenState._loadContent] (to update the screen's own UI state)
/// and by `splash_screen.dart` at every app boot (cache-write only, so the
/// router's re-acceptance gate reflects an admin's content change without
/// the courier needing to have already visited this screen).
Future<({String content, String lastUpdated})?> refreshTermsCache(
  ApiClient api,
) async {
  final result = await api.get<Map<String, dynamic>>(
    '/terms-and-conditions',
    parser: parseApiMap,
  );
  if (result is! ApiSuccess<Map<String, dynamic>>) return null;

  try {
    final body = mapFromKey(result.data, 'data');
    final freshContent = (body['content'] as String?) ?? '';
    final freshLastUpdated =
        (body['last_updated'] as String?) ?? kBundledTermsLastUpdated;
    if (freshContent.isEmpty) return null;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kTermsCacheKey,
      jsonEncode({'content': freshContent, 'last_updated': freshLastUpdated}),
    );

    return (content: freshContent, lastUpdated: freshLastUpdated);
  } catch (_) {
    return null;
  }
}

/// The `last_updated` value the courier has accepted, or `null` if they have
/// never accepted anything yet.
///
/// One-time migration: installs that accepted under the old
/// [_kLegacyTermsAcceptedVersionKey] flag are treated as having accepted the
/// bundled fallback content (what they actually saw at the time), so this
/// refactor alone doesn't force everyone to re-accept.
Future<String?> readAcceptedTermsLastUpdated() async {
  final prefs = await SharedPreferences.getInstance();
  final accepted = prefs.getString(_kTermsAcceptedKey);
  if (accepted != null) return accepted;

  if (prefs.getString(_kLegacyTermsAcceptedVersionKey) ==
      _kLegacyTermsVersion) {
    await prefs.setString(_kTermsAcceptedKey, kBundledTermsLastUpdated);
    return kBundledTermsLastUpdated;
  }
  return null;
}

class TermsScreen extends ConsumerStatefulWidget {
  const TermsScreen({super.key, this.viewOnly = false});

  final bool viewOnly;

  @override
  ConsumerState<TermsScreen> createState() => _TermsScreenState();
}

class _TermsScreenState extends ConsumerState<TermsScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _scrolledToEnd = false;
  bool _accepting = false;
  bool _isFetching = false;
  String _content = '';
  String _lastUpdated = kBundledTermsLastUpdated;

  @override
  void initState() {
    super.initState();
    _loadContent();
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadContent() async {
    if (_isFetching) return;
    _isFetching = true;

    try {
      if (_content.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        final cachedRaw = prefs.getString(_kTermsCacheKey);
        String? cachedContent;
        String? cachedLastUpdated;
        if (cachedRaw != null) {
          try {
            final decoded = jsonDecode(cachedRaw) as Map<String, dynamic>;
            cachedContent = decoded['content'] as String?;
            cachedLastUpdated = decoded['last_updated'] as String?;
          } catch (_) {
            // Corrupt cache entry — ignore and fall through to the asset.
          }
        }

        if (cachedContent != null && cachedContent.isNotEmpty) {
          if (mounted) {
            setState(() {
              _content = cachedContent!;
              _lastUpdated = cachedLastUpdated ?? kBundledTermsLastUpdated;
            });
          }
        } else {
          final raw = await rootBundle.loadString(AppAssets.legalTerms);
          if (mounted) {
            setState(() {
              _content = raw;
              _lastUpdated = kBundledTermsLastUpdated;
            });
          }
        }
      }

      final fresh = await refreshTermsCache(ref.read(apiClientProvider));
      if (!mounted || fresh == null) return;

      // Any failure (offline, malformed response, etc.) leaves `fresh` null
      // above — keep whatever is already displayed (cache or bundled asset),
      // never leave the gate stuck.
      final contentChanged = fresh.content != _content;
      setState(() {
        _content = fresh.content;
        _lastUpdated = fresh.lastUpdated;
        // The old scroll position doesn't count for new text — make the
        // courier scroll the updated Terms before Accept re-enables.
        if (contentChanged) _scrolledToEnd = false;
      });
    } finally {
      _isFetching = false;
    }
  }

  void _onScroll() {
    if (_scrolledToEnd) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 50) {
      setState(() => _scrolledToEnd = true);
    }
  }

  Future<void> _accept() async {
    setState(() => _accepting = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTermsAcceptedKey, _lastUpdated);
    if (!mounted) return;
    setState(() => _accepting = false);
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? DSColors.labelSecondaryDark : DSColors.labelTertiary;

    // AppHeaderBar must be Scaffold.appBar (PreferredSize). Putting it in a
    // Column gives unbounded height → DSGlassChrome / AppBar Stack layout crash.
    return Scaffold(
      backgroundColor: DSColors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppHeaderBar(
        title: 'Terms & Conditions',
        leading: widget.viewOnly ? null : const SizedBox.shrink(),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const DsBrandBackdrop(variant: DsBackdrop.gate),
          Column(
            children: [
              // Clear status bar + chrome so content sits below glass header.
              SizedBox(
                height:
                    MediaQuery.paddingOf(context).top + DSGlass.chromeHeight,
              ),
              Expanded(
                child: _content.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(
                          DSSpacing.md,
                          DSSpacing.sm,
                          DSSpacing.md,
                          DSSpacing.sm,
                        ),
                        child: DSGlassCard(
                          padding: EdgeInsets.zero,
                          child: SingleChildScrollView(
                            controller: _scrollCtrl,
                            padding: const EdgeInsets.all(DSSpacing.lg),
                            child: LegalMarkdownText(
                              content: _content,
                              isDark: isDark,
                            ),
                          ),
                        ),
                      ),
              ),
              if (!widget.viewOnly)
                SafeArea(
                  top: false,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(
                      DSSpacing.lg,
                      DSSpacing.sm,
                      DSSpacing.lg,
                      DSSpacing.md,
                    ),
                    child: Column(
                      children: [
                        if (!_scrolledToEnd)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: DSSpacing.sm,
                            ),
                            child: Text(
                              'Please scroll to the bottom to continue',
                              style: DSTypography.caption(
                                color: muted,
                              ).copyWith(fontSize: DSTypography.sizeSm),
                            ),
                          ),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton(
                            onPressed: (_scrolledToEnd && !_accepting)
                                ? _accept
                                : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: DSColors.primary,
                              foregroundColor: DSColors.white,
                              disabledBackgroundColor: isDark
                                  ? DSColors.separatorDark
                                  : DSColors.separatorLight,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  DSStyles.radiusXL,
                                ),
                              ),
                            ),
                            child: _accepting
                                ? const SizedBox(
                                    width: DSIconSize.lg,
                                    height: DSIconSize.lg,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: DSColors.white,
                                    ),
                                  )
                                : Text(
                                    'I accept the terms',
                                    style: DSTypography.button(
                                      color: DSColors.white,
                                    ).copyWith(fontWeight: FontWeight.w600),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Simple markdown-like renderer ─────────────────────────────────────────────
// Renders h1/h2/h3 headings, bold, and paragraphs without external packages.
// Public so privacy_screen.dart can reuse it.

class LegalMarkdownText extends StatelessWidget {
  const LegalMarkdownText({
    super.key,
    required this.content,
    required this.isDark,
  });

  final String content;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final baseColor = isDark
        ? DSColors.labelPrimaryDark
        : DSColors.labelPrimary;
    final mutedColor = isDark
        ? DSColors.labelSecondaryDark
        : DSColors.labelSecondary;

    final lines = content.split('\n');
    final widgets = <Widget>[];

    for (final line in lines) {
      if (line.startsWith('# ')) {
        widgets.add(
          Text(
            line.substring(2),
            style: DSTypography.heading(color: baseColor).copyWith(
              fontSize: DSTypography.sizeLg,
              fontWeight: FontWeight.w800,
            ),
          ),
        );
        widgets.add(DSSpacing.hSm);
      } else if (line.startsWith('## ')) {
        widgets.add(DSSpacing.hMd);
        widgets.add(
          Text(
            line.substring(3),
            style: DSTypography.title(color: baseColor).copyWith(
              fontSize: DSTypography.sizeMd,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
        widgets.add(DSSpacing.hSm);
      } else if (line.startsWith('### ')) {
        widgets.add(DSSpacing.hSm);
        widgets.add(
          Text(
            line.substring(4),
            style: DSTypography.subTitle(color: baseColor).copyWith(
              fontSize: DSTypography.sizeMd,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        widgets.add(DSSpacing.hXs);
      } else if (line.startsWith('---')) {
        widgets.add(DSSpacing.hSm);
        widgets.add(
          Divider(
            color: isDark
                ? DSColors.white.withValues(alpha: DSStyles.alphaSubtle)
                : DSColors.separatorLight,
          ),
        );
        widgets.add(DSSpacing.hSm);
      } else if (line.startsWith('- ')) {
        widgets.add(
          Padding(
            padding: EdgeInsets.only(left: DSSpacing.sm, bottom: DSSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ', style: DSTypography.body(color: DSColors.primary)),
                Expanded(child: _buildInlineText(line.substring(2), baseColor)),
              ],
            ),
          ),
        );
      } else if (line.trim().isEmpty) {
        widgets.add(DSSpacing.hSm);
      } else if (line.startsWith('*')) {
        widgets.add(
          Padding(
            padding: EdgeInsets.only(bottom: DSSpacing.xs),
            child: Text(
              line.replaceAll('*', '').trim(),
              style: DSTypography.caption(color: mutedColor).copyWith(
                fontSize: DSTypography.sizeSm,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        );
      } else {
        widgets.add(
          Padding(
            padding: EdgeInsets.only(bottom: DSSpacing.xs),
            child: _buildInlineText(line, baseColor),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  Widget _buildInlineText(String line, Color baseColor) {
    // Handle **bold** inline formatting.
    final boldPattern = RegExp(r'\*\*(.+?)\*\*');
    if (!boldPattern.hasMatch(line)) {
      return Text(
        line,
        style: DSTypography.body(color: baseColor).copyWith(
          fontSize: DSTypography.sizeMd,
          height: DSStyles.heightRelaxed,
        ),
      );
    }

    final spans = <TextSpan>[];
    int lastEnd = 0;
    for (final match in boldPattern.allMatches(line)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(text: line.substring(lastEnd, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: DSTypography.body().copyWith(fontWeight: FontWeight.w700),
        ),
      );
      lastEnd = match.end;
    }
    if (lastEnd < line.length) {
      spans.add(TextSpan(text: line.substring(lastEnd)));
    }

    return RichText(
      text: TextSpan(
        style: DSTypography.body(
          color: baseColor,
        ).copyWith(fontSize: 13.5, height: DSStyles.heightRelaxed),
        children: spans,
      ),
    );
  }
}
