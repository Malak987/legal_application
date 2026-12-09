import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/app_brand_config.dart';
import '../../constants/colors.dart';
import '../authentication/login_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  OnboardingScreenState createState() => OnboardingScreenState();
}

class OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;

  static const List<Map<String, String>> _pages = <Map<String, String>>[
    <String, String>{
      'image': 'images/o1.png',
      'title': 'Expert Legal Guidance',
      'description':
          'Explore Samaha Group divisions and registered platform lawyers in one place.',
    },
    <String, String>{
      'image': 'images/o2.jpg',
      'title': 'Simple Consultation Booking',
      'description':
          'Request consultations, follow your bookings, and stay updated on your cases.',
    },
    <String, String>{
      'image': 'images/o3.jpg',
      'title': 'Private & Confidential',
      'description':
          'Your messages and documents are protected with strict access controls.',
    },
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToLogin() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompactHeight = constraints.maxHeight < 560;
            final imageSize = math.min(
              300.0,
              math.max(120.0, constraints.maxHeight * (isCompactHeight ? 0.5 : 0.42)),
            );
            final page = _pages[_currentIndex];
            final isLast = _currentIndex == _pages.length - 1;

            return Column(
              children: [
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: _goToLogin,
                    child: const Text(
                      'Skip',
                      style: TextStyle(
                        color: AppColors.buttonColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(height: 8),
                        ClipOval(
                          child: Image.asset(
                            page['image']!,
                            width: imageSize,
                            height: imageSize,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          page['title']!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                            color: AppBrandConfig.navy,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: Text(
                            page['description']!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.5,
                              color: Colors.grey[700],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(_pages.length, (index) {
                            final selected = _currentIndex == index;
                            return GestureDetector(
                              onTap: () => setState(() => _currentIndex = index),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                width: selected ? 22 : 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  color: selected
                                      ? AppColors.buttonColor
                                      : Colors.grey.shade400,
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Row(
                      children: [
                        if (_currentIndex > 0) ...[
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(96, 48),
                            ),
                            onPressed: () =>
                                setState(() => _currentIndex--),
                            child: const Text('Back'),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.buttonColor,
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () {
                              if (isLast) {
                                _goToLogin();
                              } else {
                                setState(() => _currentIndex++);
                              }
                            },
                            child: Text(
                              isLast ? 'Get Started' : 'Next',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
