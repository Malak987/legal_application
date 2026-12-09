import 'package:flutter/material.dart';

import '../../../config/app_brand_config.dart';
import '../../../config/legal_content.dart';
import 'legal_document_screen.dart';

class PrivacyandPolicy extends StatelessWidget {
  const PrivacyandPolicy({super.key});

  @override
  Widget build(BuildContext context) {
    return const LegalDocumentScreen(
      titleEn: 'Privacy Policy',
      titleAr: 'سياسة الخصوصية',
      introEn: LegalContent.privacyIntroEn,
      introAr: LegalContent.privacyIntroAr,
      sections: LegalContent.privacySections,
      webUrl: AppBrandConfig.privacyPolicyUrl,
    );
  }
}
