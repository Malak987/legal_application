import 'package:flutter/material.dart';

import '../../../config/app_brand_config.dart';
import '../../../config/legal_content.dart';
import '../../../constants/colors.dart';
import '../../../widgets/customapp_bar.dart';

/// Bilingual (English / Arabic) in-app reader for Samaha Legal's Privacy Policy
/// and Terms of Service, readable offline and mirrored on the public web pages.
class LegalDocumentScreen extends StatefulWidget {
  const LegalDocumentScreen({
    super.key,
    required this.titleEn,
    required this.titleAr,
    required this.introEn,
    required this.introAr,
    required this.sections,
    required this.webUrl,
  });

  final String titleEn;
  final String titleAr;
  final String introEn;
  final String introAr;
  final List<LegalSection> sections;
  final String webUrl;

  @override
  State<LegalDocumentScreen> createState() => _LegalDocumentScreenState();
}

class _LegalDocumentScreenState extends State<LegalDocumentScreen> {
  bool? _arabicOverride;

  @override
  Widget build(BuildContext context) {
    final isArabic = _arabicOverride ??
        Localizations.localeOf(context).languageCode == 'ar';
    final textDirection = isArabic ? TextDirection.rtl : TextDirection.ltr;
    final title = isArabic ? widget.titleAr : widget.titleEn;

    return Directionality(
      textDirection: textDirection,
      child: Scaffold(
        backgroundColor: AppColors.bgColor,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 12,
                ),
                child: Column(
                  children: [
                    CustomAppBar(
                      text: title,
                      text1: isArabic ? widget.titleEn : widget.titleAr,
                      trailing: IconButton(
                        tooltip: isArabic ? 'English' : 'العربية',
                        onPressed: () =>
                            setState(() => _arabicOverride = !isArabic),
                        icon: const Icon(Icons.language, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: SelectionArea(
                        child: ListView(
                          padding: const EdgeInsets.only(bottom: 16),
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isArabic
                                        ? 'آخر تحديث: ${AppBrandConfig.effectiveDateAr}'
                                        : 'Last updated: ${AppBrandConfig.effectiveDate}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppColors.text2Color,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    isArabic
                                        ? widget.introAr
                                        : widget.introEn,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      height: 1.6,
                                      color: AppColors.text1Color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            for (final section in widget.sections) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isArabic
                                          ? section.titleAr
                                          : section.titleEn,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: AppBrandConfig.navy,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      isArabic
                                          ? section.bodyAr
                                          : section.bodyEn,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        height: 1.65,
                                        color: AppColors.text1Color,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => AppBrandConfig.openExternal(
                                    context,
                                    Uri.parse(widget.webUrl),
                                  ),
                                  icon: const Icon(Icons.open_in_new, size: 18),
                                  label: Text(
                                    isArabic
                                        ? 'فتح النسخة على الويب'
                                        : 'Open web version',
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => AppBrandConfig.emailSupport(
                                    context,
                                    subject:
                                        'Samaha Legal — ${widget.titleEn}',
                                  ),
                                  icon: const Icon(
                                    Icons.mail_outline,
                                    size: 18,
                                  ),
                                  label: Text(
                                    isArabic ? 'تواصل معنا' : 'Contact us',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
