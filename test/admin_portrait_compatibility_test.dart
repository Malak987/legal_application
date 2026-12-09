import 'package:flutter_test/flutter_test.dart';
import 'package:legalserviceapp/config/d05_lawyer_portrait_map.dart';
import 'package:legalserviceapp/services/public_image_url_resolver.dart';

void main() {
  test(
    'dashboard portrait keys resolve to the public image, not a bundled old portrait',
    () {
      const key =
          'lawyer-portraits/portraits/0123456789abcdef0123456789abcdef.png';
      expect(
        resolvePublicImageUrl(
          supabaseUrl: 'https://example.supabase.co',
          rawValue: key,
        ),
        'https://example.supabase.co/storage/v1/object/public/$key',
      );
      expect(d05VerifiedLawyerPortraitAsset(key), isNull);
    },
  );
}
