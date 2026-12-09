import 'package:flutter/material.dart';

import '../config/app_brand_config.dart';
import '../config/d05_lawyer_portrait_map.dart';
import '../config/supabase_client_config.dart';
import '../services/public_image_url_resolver.dart';
import '../state/session_scope.dart';

const Set<String> _bundledLawyerPortraitAssets = <String>{
  'images/lawyer2.png',
  'images/lawyer3.png',
  'images/lawyer4.jpg',
  'images/lawyer5.png',
  'images/lawyer6.png',
  'images/lawyer7.jpg',
  'images/lawyer8.jpg',
  'images/lawyer9.jpg',
  'images/lawyer10.jpg',
};

String? _bundledLawyerPortraitAsset(String? value) {
  final asset = (value ?? '').trim();
  return _bundledLawyerPortraitAssets.contains(asset) ? asset : null;
}

String? _configuredSupabaseUrl(BuildContext context, String? overrideUrl) =>
    overrideUrl ??
    SessionScope.maybeRead(context)?.repository.realtimeUrl ??
    SupabaseClientConfig.environment.url;

/// Neutral identity avatar derived from a person's name instead of a hardcoded
/// stock photograph of another person.
///
/// [imageUrl] may be a canonical `https://` image URL or a safe public Supabase
/// Storage `<bucket>/<object>` key. `http://`, bundled stock paths (for example
/// `images/lawyer2.png`), private buckets and traversal are rejected by
/// [resolvePublicImageUrl]; missing or failed images leave brand initials.
class UserInitialsAvatar extends StatelessWidget {
  const UserInitialsAvatar({
    super.key,
    required this.name,
    this.imageUrl,
    this.radius = 24,
    this.supabaseUrl,
  });

  final String name;
  final String? imageUrl;
  final double radius;

  /// Optional explicit project URL for isolated tests/previews; defaults to the
  /// validated shared session repository URL, then compiled configuration.
  final String? supabaseUrl;

  static String initialsFor(String value) {
    final parts =
        value
            .trim()
            .split(RegExp(r'\s+'))
            .where((part) => part.isNotEmpty)
            .toList();
    if (parts.isEmpty) return 'SL';
    if (parts.length == 1) {
      final runes = parts.first.runes.toList(growable: false);
      if (runes.isEmpty) return 'SL';
      return String.fromCharCodes(runes.take(2)).toUpperCase();
    }
    final first = parts.first.runes;
    final second = parts[1].runes;
    if (first.isEmpty || second.isEmpty) return 'SL';
    return (String.fromCharCode(first.first) +
            String.fromCharCode(second.first))
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final resolvedUrl = resolvePublicImageUrl(
      supabaseUrl: _configuredSupabaseUrl(context, supabaseUrl),
      rawValue: imageUrl,
    );
    // Exact D-05 PROD `<media_id>_<sha16>` pairs use their byte-identical
    // bundled 250x350 twin directly (instant/offline); every other value keeps
    // the strict HTTPS/Storage network path.
    final verifiedAsset = d05VerifiedLawyerPortraitAsset(imageUrl);
    final ImageProvider? portraitImage =
        verifiedAsset != null
            ? AssetImage(verifiedAsset)
            : (resolvedUrl == null ? null : NetworkImage(resolvedUrl));
    final initials = initialsFor(name);
    return CircleAvatar(
      key: const ValueKey('user-initials-avatar'),
      radius: radius,
      backgroundColor: AppBrandConfig.navy,
      foregroundImage: portraitImage,
      // CircleAvatar keeps [child] (initials) painted if foreground decoding
      // fails; handling the error avoids an uncaught image exception.
      onForegroundImageError: portraitImage == null ? null : (_, _) {},
      child: Text(
        initials,
        key: const ValueKey('user-initials-text'),
        maxLines: 1,
        style: TextStyle(
          color: AppBrandConfig.gold,
          fontSize: radius * 0.72,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Rectangular/card lawyer portrait with safe network URLs, exact bundled
/// lawyer-asset paths, and the brand initials fallback.
///
/// Used by lawyer cards, lawyer detail, favorites, popular/top lists and booking
/// history. Arbitrary bundled paths and insecure `http://` portraits remain
/// rejected. Bundled files load only when the data names an allowlisted asset.
class PublicInitialsPortrait extends StatelessWidget {
  const PublicInitialsPortrait({
    super.key,
    required this.name,
    this.rawImage,
    this.width = double.infinity,
    this.height = double.infinity,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.topCenter,
    this.borderRadius,
    this.fontSize,
    this.supabaseUrl,
  });

  final String name;
  final String? rawImage;
  final double width;
  final double height;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final BorderRadius? borderRadius;
  final double? fontSize;
  final String? supabaseUrl;

  Widget _initialsTile(String initials) {
    final shortest =
        width.isFinite && height.isFinite
            ? (width < height ? width : height)
            : 80.0;
    return Container(
      key: const ValueKey('public-portrait-initials'),
      width: width,
      height: height,
      color: AppBrandConfig.navy,
      alignment: Alignment.center,
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              initials,
              maxLines: 1,
              style: TextStyle(
                color: AppBrandConfig.gold,
                fontSize: fontSize ?? (shortest * 0.34).clamp(16.0, 64.0),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final initials = UserInitialsAvatar.initialsFor(name);
    final resolvedUrl = resolvePublicImageUrl(
      supabaseUrl: _configuredSupabaseUrl(context, supabaseUrl),
      rawValue: rawImage,
    );
    final fallback = _initialsTile(initials);
    final verifiedAsset = d05VerifiedLawyerPortraitAsset(rawImage);
    final bundledAsset =
        verifiedAsset ?? _bundledLawyerPortraitAsset(rawImage);
    Widget bundledPortrait() => Image.asset(
      bundledAsset!,
      key: ValueKey(
        verifiedAsset == null
            ? 'public-portrait-bundled-image'
            : 'd05-verified-portrait-asset',
      ),
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => fallback,
    );
    // Decorative beside the lawyer's own name Text: excluding semantics keeps
    // merged card labels from announcing the name (or initials) twice.
    final content =
        resolvedUrl == null
            ? (bundledAsset == null ? fallback : bundledPortrait())
            : Image.network(
              resolvedUrl,
              key: const ValueKey('public-portrait-network-image'),
              width: width,
              height: height,
              fit: fit,
              alignment: alignment,
              excludeFromSemantics: true,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return bundledAsset == null ? fallback : bundledPortrait();
              },
              errorBuilder:
                  (_, _, _) => bundledAsset == null
                      ? fallback
                      : bundledPortrait(),
            );
    final clipped =
        borderRadius == null
            ? content
            : ClipRRect(borderRadius: borderRadius!, child: content);
    return ExcludeSemantics(child: clipped);
  }
}
