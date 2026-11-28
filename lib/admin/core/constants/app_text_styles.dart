// Shared Admin module text styles.
import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Typography tokens for the Admin module.
class AppTextStyles {
  /// Main page heading.
  static const heading = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w700,
    color: AppColors.text,
  );

  /// Card heading.
  static const title = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: AppColors.text,
  );

  /// Body text.
  static const body = TextStyle(fontSize: 14, color: AppColors.text);

  /// Muted body text.
  static const muted = TextStyle(fontSize: 13, color: AppColors.muted);

  /// Small caption.
  static const caption = TextStyle(fontSize: 12, color: AppColors.muted);
}
