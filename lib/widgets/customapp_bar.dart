import 'package:flutter/material.dart';

import '../constants/colors.dart';
import 'detailstext1.dart';

class CustomAppBar extends StatelessWidget {
  final String text, text1;
  final Color backgroundColor;
  final Widget? trailing;

  const CustomAppBar({
    super.key,
    required this.text,
    required this.text1,
    this.backgroundColor = AppColors.buttonColor,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = text1.trim();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Color.fromARGB(51, 128, 128, 128),
            spreadRadius: 1,
            blurRadius: 5,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: Colors.white,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              icon: const Icon(
                Icons.arrow_back,
                color: AppColors.buttonColor,
                size: 20,
              ),
              onPressed: () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop();
                }
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text1(
                  text1: text,
                  color: Colors.white,
                  size: 17,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white70,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 40,
            height: 40,
            child: trailing ?? const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
