import 'package:flutter/material.dart';

import '../constants/colors.dart';

class CustomTextField extends StatefulWidget {
  final String label;
  final IconData? icon, icon2;
  final double height;
  final bool obscureText;
  final bool readOnly;
  final TextEditingController? controller;
  final void Function(String)? onChanged;
  final void Function(String)? onSubmitted;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;

  const CustomTextField({
    super.key,
    required this.label,
    this.icon,
    this.icon2,
    this.height = 50,
    this.obscureText = false,
    this.readOnly = false,
    this.controller,
    this.onChanged,
    this.onSubmitted,
    this.keyboardType,
    this.autofillHints,
    this.textInputAction,
  });

  @override
  State<CustomTextField> createState() => _CustomTextFieldState();
}

class _CustomTextFieldState extends State<CustomTextField> {
  late FocusNode _focusNode;
  late bool _obscured;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _obscured = widget.obscureText;
  }

  @override
  void didUpdateWidget(covariant CustomTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obscureText != widget.obscureText) {
      _obscured = widget.obscureText;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showToggle = widget.obscureText || widget.icon2 != null;
    return Container(
      constraints: BoxConstraints(minHeight: widget.height < 48 ? 48 : widget.height),
      margin: const EdgeInsets.symmetric(vertical: 5),
      width: double.infinity,
      decoration: BoxDecoration(
        color: widget.readOnly ? Colors.grey.shade100 : Colors.white,
        border: Border.all(color: AppColors.textFormFieldBorderColor),
        borderRadius: BorderRadius.circular(8.0),
      ),
      child: TextFormField(
        controller: widget.controller,
        onChanged: widget.onChanged,
        onFieldSubmitted: widget.onSubmitted,
        focusNode: _focusNode,
        readOnly: widget.readOnly,
        obscureText: _obscured,
        keyboardType: widget.keyboardType,
        autofillHints: widget.autofillHints,
        textInputAction: widget.textInputAction,
        autocorrect: !widget.obscureText,
        enableSuggestions: !widget.obscureText,
        style: const TextStyle(
          color: Colors.black87,
          fontSize: 16,
          fontWeight: FontWeight.w400,
        ),
        decoration: InputDecoration(
          border: InputBorder.none,
          hintText: widget.label,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 14,
          ),
          hintStyle: const TextStyle(
            color: Colors.black54,
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ),
          prefixIcon: widget.icon == null
              ? null
              : Icon(widget.icon, size: 20, color: Colors.black54),
          suffixIcon: showToggle
              ? IconButton(
                  tooltip: _obscured ? 'Show password' : 'Hide password',
                  onPressed: widget.obscureText
                      ? () => setState(() => _obscured = !_obscured)
                      : null,
                  icon: Icon(
                    widget.obscureText
                        ? (_obscured ? Icons.visibility_off : Icons.visibility)
                        : widget.icon2,
                    size: 20,
                    color: Colors.black54,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}
