import 'package:flutter_test/flutter_test.dart';
import 'package:legalserviceapp/services/public_image_url_resolver.dart';

void main() {
  const base = 'https://project-ref.supabase.co';
  const sha = '1021247bbc1c8a694bec5f5272cdcf90f7cbfc62e9f4bca0013d98d04bc80a12';

  group('resolvePublicImageUrl', () {
    test('accepts canonical HTTPS URLs and rejects HTTP, userinfo, empty paths and traversal', () {
      expect(
        resolvePublicImageUrl(
          supabaseUrl: base,
          rawValue: ' https://cdn.example.com/avatars/a.png?w=200 ',
        ),
        'https://cdn.example.com/avatars/a.png?w=200',
      );
      for (final bad in <String>[
        'http://cdn.example.com/a.png',
        'http://localhost:54321/a.png',
        'https://user:pass@cdn.example.com/a.png',
        'https://cdn.example.com/',
        'https://cdn.example.com',
        'https://cdn.example.com/../secret.png',
        'https://cdn.example.com/a b.png',
        'https://cdn.example.com/a.png#fragment',
      ]) {
        expect(
          resolvePublicImageUrl(supabaseUrl: base, rawValue: bad),
          isNull,
          reason: bad,
        );
      }
    });

    test('never resolves stock portraits, bundled assets, or preview-only keys', () {
      for (final stock in <String>[
        'images/lawyer2.png',
        'lawyer2.png',
        'assets/images/samaha/portrait.png',
        'assets/lawyers/a.png',
        'images/avatar.jpg',
        'local-preview-only/generic-layout-avatar.png',
        '',
        '   ',
      ]) {
        expect(
          resolvePublicImageUrl(supabaseUrl: base, rawValue: stock),
          isNull,
          reason: stock,
        );
      }
    });

    test('resolves safe public bucket/object paths against configured URL with encoded segments', () {
      expect(
        resolvePublicImageUrl(
          supabaseUrl: '$base/',
          rawValue: 'lawyer-avatars/uid-1/profile photo.png',
        ),
        '$base/storage/v1/object/public/lawyer-avatars/uid-1/profile%20photo.png',
      );
      for (final bad in <String>[
        'legal-documents/case/contract.pdf',
        'lawyer-avatars',
        'lawyer-avatars/',
        '/lawyer-avatars/a.png',
        'lawyer-avatars//a.png',
        'lawyer-avatars/../secret.png',
        'lawyer-avatars/a/../../secret.png',
        'lawyer-avatars/%2e%2e/secret.png',
        'lawyer-avatars/%2Fetc',
        'lawyer-avatars\\a.png',
        'Bad Bucket/a.png',
        'ftp://example.com/a.png',
      ]) {
        expect(
          resolvePublicImageUrl(supabaseUrl: base, rawValue: bad),
          isNull,
          reason: bad,
        );
      }
      expect(
        resolvePublicImageUrl(
          supabaseUrl: base,
          rawValue: 'other-bucket/a.png',
          allowedBuckets: const {'lawyer-avatars'},
        ),
        isNull,
      );
    });

    test('requires a valid configured Supabase base URL (HTTPS or local loopback only)', () {
      const object = 'lawyer-avatars/a.png';
      expect(
        resolvePublicImageUrl(supabaseUrl: 'http://project-ref.supabase.co', rawValue: object),
        isNull,
      );
      expect(
        resolvePublicImageUrl(supabaseUrl: '$base/rest/v1', rawValue: object),
        isNull,
      );
      expect(
        resolvePublicImageUrl(supabaseUrl: '', rawValue: object),
        isNull,
      );
      expect(
        resolvePublicImageUrl(supabaseUrl: 'http://127.0.0.1:54321', rawValue: object),
        'http://127.0.0.1:54321/storage/v1/object/public/lawyer-avatars/a.png',
      );
    });
  });

  group('resolveSamahaMediaUrl', () {
    const path =
        'published/samaha-local-2026-11-02-visual/media_team_live_7a6664b_1021247bbc1c8a69.png';

    test('accepts only matching dataset, media ID, sha16 and samaha-directory-media bucket', () {
      expect(
        resolveSamahaMediaUrl(
          supabaseUrl: base,
          bucket: samahaMediaBucket,
          objectPath: path,
          datasetId: 'samaha-local-2026-11-02-visual',
          mediaId: 'media_team_live_7a6664b',
          originalSha256: sha,
        ),
        '$base/storage/v1/object/public/$samahaMediaBucket/$path',
      );
      expect(
        resolveSamahaMediaUrl(
          supabaseUrl: base,
          bucket: privateDocumentsBucket,
          objectPath: path,
        ),
        isNull,
      );
      expect(
        resolveSamahaMediaUrl(
          supabaseUrl: base,
          bucket: samahaMediaBucket,
          objectPath: path,
          datasetId: 'other-dataset',
        ),
        isNull,
      );
      expect(
        resolveSamahaMediaUrl(
          supabaseUrl: base,
          bucket: samahaMediaBucket,
          objectPath: path,
          mediaId: 'other_id',
        ),
        isNull,
      );
      expect(
        resolveSamahaMediaUrl(
          supabaseUrl: base,
          bucket: samahaMediaBucket,
          objectPath: path,
          originalSha256: sha.replaceFirst('1', '9'),
        ),
        isNull,
      );
    });
  });
}
