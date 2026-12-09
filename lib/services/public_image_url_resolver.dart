/// Pure-Dart HTTPS / public Supabase Storage image URL resolution shared by
/// registered-lawyer avatars and the Samaha Group public directory.
///
/// Never returns a bundled stock portrait (notably `images/lawyer2.png`), an
/// insecure `http://` image URL, a credential-bearing URL, a traversal path, or
/// a public URL for the private PDF-only `legal-documents` bucket. Callers fall
/// back to neutral initials/placeholders whenever this returns `null`.
library;

const String samahaMediaBucket = 'samaha-directory-media';
const String privateDocumentsBucket = 'legal-documents';

final RegExp _bucketPattern = RegExp(
  r'^(?:[a-z0-9]|[a-z0-9][a-z0-9._-]{0,61}[a-z0-9])$',
);
final RegExp _unsafeCharacters = RegExp(r'[\s\\\u0000-\u001f\u007f]');
final RegExp _controlOrBackslash = RegExp(r'[\\\u0000-\u001f\u007f]');
final RegExp _encodedDot = RegExp(r'%2e|%00|%2f|%5c', caseSensitive: false);
final RegExp _samahaObjectPattern = RegExp(
  r'^published/([a-z0-9][a-z0-9._-]{2,120})/([A-Za-z0-9_-]{1,200})_([0-9a-f]{16})[.](png|jpg|webp)$',
);

/// Normalizes a configured Supabase project base URL using the same transport
/// rule as `SupabaseClientConfig`: HTTPS everywhere, HTTP only on loopback /
/// local emulator hosts, and no path/query/fragment/credentials.
String? normalizeSupabaseBaseUrl(String? rawBaseUrl) {
  final raw = (rawBaseUrl ?? '').trim();
  if (raw.isEmpty || _unsafeCharacters.hasMatch(raw)) return null;
  final trimmed = raw.replaceFirst(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    return null;
  }
  if (uri.scheme == 'https') return trimmed;
  if (uri.scheme == 'http' &&
      const {'localhost', '127.0.0.1', '::1', '10.0.2.2'}.contains(uri.host)) {
    return trimmed;
  }
  return null;
}

/// Resolves either:
///   * an absolute `https://` image URL (returned as canonical HTTPS), or
///   * `<public-bucket>/<object/path>` resolved under
///     `<supabaseUrl>/storage/v1/object/public/<bucket>/<encoded path>`.
///
/// When [allowedBuckets] is non-empty, relative Storage values must name one of
/// those buckets. [privateDocumentsBucket] is always rejected because its
/// contents are private PDFs delivered only through guarded signed URLs.
String? resolvePublicImageUrl({
  required String? supabaseUrl,
  String? rawValue,
  Set<String> allowedBuckets = const <String>{},
}) {
  final value = (rawValue ?? '').trim();
  if (value.isEmpty || value.contains(_controlOrBackslash)) return null;
  if (value.contains(_encodedDot)) return null;

  final lower = value.toLowerCase();
  if (lower.startsWith('http://')) return null;
  if (lower.startsWith('https://')) {
    // Absolute URLs reject any whitespace; check the raw path before Uri.parse
    // normalizes away dot segments such as `/../secret.png`.
    if (_unsafeCharacters.hasMatch(value) || !_hasSafeRawUrlPath(value)) {
      return null;
    }
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.path.length <= 1 ||
        !uri.path.startsWith('/') ||
        !_safeSegments(uri.path.substring(1))) {
      return null;
    }
    return uri.toString();
  }

  // Bundled assets, stock portraits and preview-only keys are never remote IDs.
  if (lower.startsWith('assets/') ||
      lower.startsWith('images/') ||
      lower.startsWith('local-preview-only/') ||
      lower == 'lawyer2.png' ||
      value.startsWith('/') ||
      value.contains(':')) {
    return null;
  }

  final slash = value.indexOf('/');
  if (slash <= 0 || slash == value.length - 1) return null;
  final bucket = value.substring(0, slash);
  final objectPath = value.substring(slash + 1);
  if (bucket == privateDocumentsBucket ||
      !_bucketPattern.hasMatch(bucket) ||
      (allowedBuckets.isNotEmpty && !allowedBuckets.contains(bucket)) ||
      !_safeSegments(objectPath)) {
    return null;
  }

  final base = normalizeSupabaseBaseUrl(supabaseUrl);
  if (base == null) return null;
  final encodedPath = objectPath.split('/').map(Uri.encodeComponent).join('/');
  return '$base/storage/v1/object/public/$bucket/$encodedPath';
}

/// Strict resolver for Samaha directory media emitted by
/// `public.rpc_samaha_directory_snapshot` / `rpc_samaha_directory_entry`.
/// Cross-checks dataset ID, media ID, and the first 16 hex chars of SHA-256
/// whenever supplied, so a mismatched object key fails closed to initials.
String? resolveSamahaMediaUrl({
  required String? supabaseUrl,
  required String bucket,
  required String objectPath,
  String? datasetId,
  String? mediaId,
  String? originalSha256,
}) {
  if (bucket != samahaMediaBucket) return null;
  final match = _samahaObjectPattern.firstMatch(objectPath);
  if (match == null) return null;
  if (datasetId != null && match.group(1) != datasetId) return null;
  if (mediaId != null && match.group(2) != mediaId) return null;
  if (originalSha256 != null &&
      (!RegExp(r'^[0-9a-f]{64}$').hasMatch(originalSha256) ||
          match.group(3) != originalSha256.substring(0, 16))) {
    return null;
  }
  return resolvePublicImageUrl(
    supabaseUrl: supabaseUrl,
    rawValue: '$bucket/$objectPath',
    allowedBuckets: const <String>{samahaMediaBucket},
  );
}

bool _hasSafeRawUrlPath(String url) {
  final authorityStart = url.indexOf('://') + 3;
  if (authorityStart < 3) return false;
  var pathStart = url.length;
  for (var i = authorityStart; i < url.length; i++) {
    final char = url[i];
    if (char == '/' || char == '?' || char == '#') {
      pathStart = i;
      break;
    }
  }
  if (pathStart >= url.length || url[pathStart] != '/') return false;
  var pathEnd = url.length;
  for (var i = pathStart; i < url.length; i++) {
    final char = url[i];
    if (char == '?' || char == '#') {
      pathEnd = i;
      break;
    }
  }
  return _safeSegments(url.substring(pathStart + 1, pathEnd));
}

bool _safeSegments(String path) {
  if (path.isEmpty || path.startsWith('/') || path.endsWith('/')) return false;
  for (final segment in path.split('/')) {
    // Internal spaces in relative object names are encoded as %20, while
    // empty/dot segments and padded segments stay rejected.
    if (segment.isEmpty ||
        segment == '.' ||
        segment == '..' ||
        segment.trim() != segment) {
      return false;
    }
  }
  return true;
}
