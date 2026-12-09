import 'package:flutter/material.dart';

import '../../../config/app_brand_config.dart';
import '../../../config/legal_content.dart';
import 'legal_document_screen.dart';

class TermsOfServices extends StatelessWidget {
  const TermsOfServices({super.key});

  @override
  Widget build(BuildContext context) {
    return const LegalDocumentScreen(
      titleEn: 'Terms of Service',
      titleAr: 'شروط الخدمة',
      introEn: LegalContent.termsIntroEn,
      introAr: LegalContent.termsIntroAr,
      sections: LegalContent.termsSections,
      webUrl: AppBrandConfig.termsOfServiceUrl,
    );
  }
}
