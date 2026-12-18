import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/brand_identity.dart';
import '../../config/supabase_client_config.dart';
import '../../services/samaha_repository.dart';
import '../../state/samaha_controller.dart';
import '../../state/session_scope.dart';
import 'samaha_pages.dart';
import 'samaha_strings.dart';
import 'samaha_widgets.dart';

/// Public, Supabase-published directory route. It never reads bundled JSON,
/// creates an authenticated session, or opens operational account screens.
/// Public reads use the validated shared [ApiClient] when inside [SessionScope]
/// (or an owned anon-only repository outside it) and remain subject to the
/// published-release contract on the server.
class SamahaPublicDirectory extends StatefulWidget {
  const SamahaPublicDirectory({super.key, this.language, this.repository});

  final String? language;
  final SamahaRepository? repository;

  static const String routeName = '/samaha/directory';

  @override
  State<SamahaPublicDirectory> createState() => _SamahaPublicDirectoryState();
}

class _SamahaPublicDirectoryState extends State<SamahaPublicDirectory> {
  SamahaRepository? _ownedRepository;
  SamahaController? _controller;

  String get _effectiveLanguage =>
      widget.language ??
      WidgetsBinding.instance.platformDispatcher.locale.languageCode;

  void _createController() {
    final repository =
        widget.repository ??
        (_ownedRepository = SamahaRepository(
          apiClient: SessionScope.maybeRead(context)?.repository.apiClient,
        ));
    final controller = SamahaController(
      loader: repository.fetchCatalog,
      language: _effectiveLanguage,
    );
    _controller = controller;
    unawaited(controller.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!BrandIdentity.editorialDirectoryEnabled) return;
    final controller = _controller;
    if (controller == null) {
      _createController();
    } else if (widget.language == null) {
      controller.setLanguage(_effectiveLanguage);
    }
  }

  @override
  void didUpdateWidget(covariant SamahaPublicDirectory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!BrandIdentity.editorialDirectoryEnabled) return;
    if (!identical(widget.repository, oldWidget.repository)) {
      _controller?.dispose();
      _ownedRepository?.dispose();
      _ownedRepository = null;
      _createController();
      return;
    }
    if (widget.language != oldWidget.language) {
      _controller?.setLanguage(_effectiveLanguage);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _ownedRepository?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return SamahaDirectoryPage(controller: controller);
  }
}

/// Public directory entry for signed-out visitors. There is no offline bundle
/// fallback: if compiled Supabase configuration is invalid, no directory route
/// is offered (the configuration screen explains how to rebuild).
class SamahaDirectoryEntryButton extends StatelessWidget {
  const SamahaDirectoryEntryButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (!BrandIdentity.editorialDirectoryEnabled) return const SizedBox.shrink();
    final api = SessionScope.maybeRead(context)?.repository.apiClient;
    final config = api?.config ?? SupabaseClientConfig.environment;
    if (!config.isValid) return const SizedBox.shrink();

    final language =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'ar'
            ? 'ar'
            : 'en';
    final s = SamahaStrings(language);
    return SamahaLocale(
      language: language,
      child: OutlinedButton.icon(
        key: const ValueKey('samaha-public-entry'),
        onPressed:
            () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                settings: const RouteSettings(
                  name: SamahaPublicDirectory.routeName,
                ),
                builder:
                    (_) => SamahaPublicDirectory(
                      language: language,
                      repository:
                          api == null ? null : SamahaRepository(apiClient: api),
                    ),
              ),
            ),
        icon: const Icon(Icons.business_outlined),
        label: Text(s.browseDirectory, textAlign: TextAlign.center),
      ),
    );
  }
}
