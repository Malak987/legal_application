/// D-05 verified lawyer portrait lookup (16 exact rebind pairs only).
///
/// Live PROD `public.lawyers.image` and `public.users.avatar` were rebound to
/// these content-addressed `samaha-directory-media` objects by the sealed
/// `d05_rebind_verified_portraits.up.sql` (commit request
/// `dc8b9203-a9d6-4e34-b9c4-0239da9347bb`) after remote `26/26` + `16/16`
/// byte/SHA-256 verification.
///
/// Network URL loading stays primary in `PublicInitialsPortrait`; this map only
/// supplies an instant/offline bundled rendering of the *same* reviewed 250x350
/// bytes when the object key already carries its verified `<media_id>_<sha16>`.
/// It never matches by display name, never accepts arbitrary bundled paths, and
/// contains neither withheld portrait (`team_live_e97bf38`, `team_live_a1af742`)
/// nor any of the 4 unverified/excluded live lawyers.
library;

const String d05ProdSupabaseHost = 'qqfzbecwhewswkyxgebu.supabase.co';
const String d05MediaBucket = 'samaha-directory-media';
const String _publicPrefix = '/storage/v1/object/public/$d05MediaBucket/';
const String _relativePrefix = '$d05MediaBucket/';

final RegExp _d05ObjectPattern = RegExp(
  r'^published/samaha-local-2026-11-02-visual/'
  r'media_(team_[a-z0-9_]+)_([0-9a-f]{16})[.](png|jpg)$',
);
final RegExp _unsafe = RegExp(r'[\s\\\u0000-\u001f\u007f%]');

/// Exact `published/<dataset>/<media_id>_<sha16>.<ext>` -> bundled twin asset.
const Map<String, String> d05VerifiedPortraitAssets = <String, String>{
  // Haitham AlNahas (e8393ff1-c1c0-4dc3-9622-97665fbba646) — verified D-05 pair, sha16=80799362f7fa4e77.
  'published/samaha-local-2026-11-02-visual/media_team_8b74019898bbf1_80799362f7fa4e77.jpg':
      'assets/images/samaha/portrait_team_8b74019898bbf1.jpg',
  // Magdy Abdulghany (3804b345-ce21-4ce1-9100-c97d7894e2d0) — verified D-05 pair, sha16=c99eb78fe1687061.
  'published/samaha-local-2026-11-02-visual/media_team_9c0752d0df0c38_c99eb78fe1687061.png':
      'assets/images/samaha/portrait_team_9c0752d0df0c38.png',
  // Chakya Hadunge (6c5319d6-5258-4059-81ac-d473307489ee) — verified D-05 pair, sha16=7183e29543787296.
  'published/samaha-local-2026-11-02-visual/media_team_aa0ea1b96ff5e9_7183e29543787296.png':
      'assets/images/samaha/portrait_team_aa0ea1b96ff5e9.png',
  // Yazan Al Bakheet (c0820692-8a6b-439a-8c33-65641b460677) — verified D-05 pair, sha16=157d4dca3dac814d.
  'published/samaha-local-2026-11-02-visual/media_team_ac6ff7a2d5ac93_157d4dca3dac814d.jpg':
      'assets/images/samaha/portrait_team_ac6ff7a2d5ac93.jpg',
  // Islam Atris (d0cca589-3dfd-4b60-9806-3e9da553fbe1) — verified D-05 pair, sha16=ed286d2d12c184de.
  'published/samaha-local-2026-11-02-visual/media_team_aead4ae569f1a0_ed286d2d12c184de.jpg':
      'assets/images/samaha/portrait_team_aead4ae569f1a0.jpg',
  // Ahmed Medwar (8efc0e9b-b191-4409-88e1-583dd24d01dc) — verified D-05 pair, sha16=366a90f4466abd41.
  'published/samaha-local-2026-11-02-visual/media_team_b744b98a293e3b_366a90f4466abd41.jpg':
      'assets/images/samaha/portrait_team_b744b98a293e3b.jpg',
  // Ahmed Nagdy (caf28b56-bd74-4fdd-8ac6-1b825cbfcba0) — verified D-05 pair, sha16=9484e38997107d8b.
  'published/samaha-local-2026-11-02-visual/media_team_c45334a8d40516_9484e38997107d8b.jpg':
      'assets/images/samaha/portrait_team_c45334a8d40516.jpg',
  // Amani Emara (5363de0b-2e6f-4db2-942b-2aca98e17827) — verified D-05 pair, sha16=87d21283b35a8f76.
  'published/samaha-local-2026-11-02-visual/media_team_live_0049e36_87d21283b35a8f76.png':
      'assets/images/samaha/portrait_team_live_0049e36.png',
  // Ahmed Al-Tarras (b3ad1021-4c20-4fb6-9dea-f0fd315789fa) — verified D-05 pair, sha16=7ce09cc0c9ac2c91.
  'published/samaha-local-2026-11-02-visual/media_team_live_2617466_7ce09cc0c9ac2c91.jpg':
      'assets/images/samaha/portrait_team_live_2617466.jpg',
  // Jenna Kadhum (25ee7ed0-1b00-4270-8b4b-4b0eaea634ef) — verified D-05 pair, sha16=d7887a89735a914d.
  'published/samaha-local-2026-11-02-visual/media_team_live_6869347_d7887a89735a914d.png':
      'assets/images/samaha/portrait_team_live_6869347.png',
  // Mohammed Asif Abdulla (5c777864-4ab6-4d0c-a42f-109d679d3a1e) — verified D-05 pair, sha16=0e888aa3566b28e4.
  'published/samaha-local-2026-11-02-visual/media_team_live_8907264_0e888aa3566b28e4.jpg':
      'assets/images/samaha/portrait_team_live_8907264.jpg',
  // Nouf Awlaqi (8e0faf3c-25c6-429a-a7e9-785c7d848d77) — verified D-05 pair, sha16=11dc1aaa9fc26d0f.
  'published/samaha-local-2026-11-02-visual/media_team_live_9c188eb_11dc1aaa9fc26d0f.jpg':
      'assets/images/samaha/portrait_team_live_9c188eb.jpg',
  // Jassim Al-Balushi (60d36f64-1885-465e-a4f4-05cb8a46ed7b) — verified D-05 pair, sha16=4111431378f8c8d1.
  'published/samaha-local-2026-11-02-visual/media_team_live_a97f12c_4111431378f8c8d1.jpg':
      'assets/images/samaha/portrait_team_live_a97f12c.jpg',
  // Ikrami Abdel-Jalil (29fe2710-fede-43d5-944b-b81a8d04ee2a) — verified D-05 pair, sha16=435f9e6d6a85f53f.
  'published/samaha-local-2026-11-02-visual/media_team_live_db36764_435f9e6d6a85f53f.png':
      'assets/images/samaha/portrait_team_live_db36764.png',
  // Emad Al-Shaer (2b8e4cbd-2ad5-41d2-aec3-911156ec5f02) — verified D-05 pair, sha16=c551c9c30eb80d2b.
  'published/samaha-local-2026-11-02-visual/media_team_live_e0a49c8_c551c9c30eb80d2b.jpg':
      'assets/images/samaha/portrait_team_live_e0a49c8.jpg',
  // Saeed Ali (5efff3e9-ac2d-41cc-b36a-6a2c82b77f2e) — verified D-05 pair, sha16=98a2112f4c7a47da.
  'published/samaha-local-2026-11-02-visual/media_team_live_ff0ed86_98a2112f4c7a47da.jpg':
      'assets/images/samaha/portrait_team_live_ff0ed86.jpg',
};

/// Returns the bundled twin asset ONLY for an exact canonical D-05 PROD HTTPS
/// URL or `samaha-directory-media/published/...` key present in
/// [d05VerifiedPortraitAssets]. Everything else returns `null` so the shared
/// initials fallback and [resolvePublicImageUrl] rules stay unchanged.
String? d05VerifiedLawyerPortraitAsset(String? rawValue) {
  final value = (rawValue ?? '').trim();
  if (value.isEmpty || _unsafe.hasMatch(value) || value.contains('..')) {
    return null;
  }
  String objectPath;
  if (value.startsWith('https://')) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != d05ProdSupabaseHost ||
        (uri.hasPort && uri.port != 443) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.path.startsWith(_publicPrefix)) {
      return null;
    }
    objectPath = uri.path.substring(_publicPrefix.length);
  } else if (value.startsWith(_relativePrefix)) {
    objectPath = value.substring(_relativePrefix.length);
  } else {
    return null;
  }
  final asset = d05VerifiedPortraitAssets[objectPath];
  if (asset == null) return null;
  final match = _d05ObjectPattern.firstMatch(objectPath);
  if (match == null) return null;
  final entryId = match.group(1)!;
  final sha16 = match.group(2)!;
  final ext = match.group(3)!;
  final canonicalObject =
      'published/samaha-local-2026-11-02-visual/media_${entryId}_${sha16}.$ext';
  final expectedAsset = 'assets/images/samaha/portrait_$entryId.$ext';
  return objectPath == canonicalObject && asset == expectedAsset
      ? asset
      : null;
}
