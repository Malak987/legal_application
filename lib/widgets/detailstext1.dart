import 'package:flutter/material.dart';

import '../constants/colors.dart';


class Text1 extends StatelessWidget {
  final String text1;
  final Color color;
  final double size;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  const Text1({
    super.key,
    required this.text1,
    this.color = AppColors.text1Color,
    this.size = 14,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    return Text(
      text1,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      style: TextStyle(
        color: color,
        fontWeight: FontWeight.w500,
        fontSize: size,
      ),
    );
  }
}
