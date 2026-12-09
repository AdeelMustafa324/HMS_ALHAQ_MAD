// Reusable visual widgets used by every Admin page.
import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_spacing.dart';
import '../constants/app_strings.dart';
import '../constants/app_text_styles.dart';

/// Empty state shown when a supplied collection has no records.
class EmptyState extends StatelessWidget {
  /// Optional message.
  final String message;

  /// Creates an empty state.
  const EmptyState({super.key, this.message = AppStrings.noData});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.inbox_outlined, size: 40, color: AppColors.muted),
          const SizedBox(height: AppSpacing.sm),
          Text(message, style: AppTextStyles.muted),
        ],
      ),
    ),
  );
}

/// Loading state shown while a controller request is pending.
class LoadingView extends StatelessWidget {
  /// Creates a loading state.
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

/// Error state with an optional retry callback.
class ErrorView extends StatelessWidget {
  /// Error text.
  final String message;

  /// Retry callback.
  final VoidCallback? onRetry;

  /// Creates an error state.
  const ErrorView({super.key, required this.message, this.onRetry});
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.error_outline, color: AppColors.danger, size: 40),
        const SizedBox(height: AppSpacing.sm),
        Text(message, style: AppTextStyles.muted),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

/// A page heading card with an action.
class PageHeaderCard extends StatelessWidget {
  /// Page title.
  final String title;

  /// Supporting text.
  final String description;

  /// Action label.
  final String actionLabel;

  /// Action callback.
  final VoidCallback? onAction;

  /// Creates a page header card.
  const PageHeaderCard({
    super.key,
    required this.title,
    required this.description,
    required this.actionLabel,
    this.onAction,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 520;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: AppTextStyles.title),
                    const SizedBox(height: AppSpacing.sm),
                    Text(description, style: AppTextStyles.muted),
                    const SizedBox(height: AppSpacing.md),
                    PrimaryButton(label: actionLabel, onPressed: onAction),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppTextStyles.title),
                          const SizedBox(height: AppSpacing.sm),
                          Text(description, style: AppTextStyles.muted),
                        ],
                      ),
                    ),
                    PrimaryButton(label: actionLabel, onPressed: onAction),
                  ],
                ),
        ),
      );
    },
  );
}

/// Primary action button.
class PrimaryButton extends StatelessWidget {
  /// Button label.
  final String label;

  /// Press callback.
  final VoidCallback? onPressed;

  /// Creates a primary button.
  const PrimaryButton({super.key, required this.label, this.onPressed});
  @override
  Widget build(BuildContext context) =>
      ElevatedButton(onPressed: onPressed, child: Text(label));
}

/// Secondary action button.
class SecondaryButton extends StatelessWidget {
  /// Button label.
  final String label;

  /// Press callback.
  final VoidCallback? onPressed;

  /// Creates a secondary button.
  const SecondaryButton({super.key, required this.label, this.onPressed});
  @override
  Widget build(BuildContext context) =>
      OutlinedButton(onPressed: onPressed, child: Text(label));
}

/// Compact status badge.
class StatusChip extends StatelessWidget {
  /// Status text.
  final String label;

  /// Creates a status chip.
  const StatusChip({super.key, required this.label});
  @override
  Widget build(BuildContext context) {
    final lower = label.toLowerCase();
    final color = lower.contains('active') || lower.contains('available')
        ? AppColors.success
        : lower.contains('pending') || lower.contains('maintenance')
        ? AppColors.warning
        : lower.contains('disabled') || lower.contains('occupied')
        ? AppColors.danger
        : AppColors.muted;
    return Chip(
      label: Text(label),
      side: BorderSide.none,
      backgroundColor: color.withAlpha(25),
      labelStyle: TextStyle(color: color, fontSize: 12),
    );
  }
}

/// Labeled form text field with required validation.
class LabeledTextField extends StatelessWidget {
  /// Field label.
  final String label;

  /// Field controller.
  final TextEditingController controller;

  /// Obscures input.
  final bool obscureText;

  /// Creates a labeled field.
  const LabeledTextField({
    super.key,
    required this.label,
    required this.controller,
    this.obscureText = false,
  });
  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    obscureText: obscureText,
    decoration: InputDecoration(labelText: label),
    validator: (value) =>
        value == null || value.trim().isEmpty ? 'Required' : null,
  );
}

/// Labeled dropdown whose options are supplied by the host.
class LabeledDropdown extends StatelessWidget {
  /// Field label.
  final String label;

  /// Current value.
  final String? value;

  /// Options.
  final List<String> options;

  /// Selection callback.
  final ValueChanged<String?> onChanged;

  /// Creates a dropdown.
  const LabeledDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: options
        .map((item) => DropdownMenuItem(value: item, child: Text(item)))
        .toList(),
    onChanged: onChanged,
    validator: (value) => value == null || value.isEmpty ? 'Required' : null,
  );
}

/// Responsive horizontally scrollable data table.
class AppDataTable extends StatelessWidget {
  /// Column labels.
  final List<String> columns;

  /// Table rows.
  final List<DataRow> rows;
  final String emptyMessage;

  /// Creates a data table.
  const AppDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.emptyMessage = AppStrings.noData,
  });
  @override
  Widget build(BuildContext context) => rows.isEmpty
      ? EmptyState(message: emptyMessage)
      : SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            dataRowMinHeight: 52,
            dataRowMaxHeight: 104,
            columns: columns
                .map((column) => DataColumn(label: Text(column)))
                .toList(),
            rows: rows,
          ),
        );
}

/// Small metric card.
class StatCard extends StatelessWidget {
  /// Card title.
  final String title;

  /// Urdu subtitle.
  final String subtitle;

  /// Main value.
  final String value;

  /// Footer text.
  final String footer;

  /// Accent color.
  final Color color;

  /// Creates a metric card.
  const StatCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.footer,
    required this.color,
  });
  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppSpacing.radius),
      side: const BorderSide(color: AppColors.border),
    ),
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 10, color: color),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(title, style: AppTextStyles.title)),
            ],
          ),
          Text(subtitle, style: AppTextStyles.caption),
          const SizedBox(height: AppSpacing.md),
          Text(value, style: AppTextStyles.heading),
          if (footer.isNotEmpty) Text(footer, style: AppTextStyles.caption),
        ],
      ),
    ),
  );
}

/// Simple dependency-free bar chart placeholder rendering supplied values.
class AppBarChart extends StatelessWidget {
  /// Chart title.
  final String title;

  /// Values to display.
  final List<MapEntry<String, double>> values;

  /// Creates a chart.
  const AppBarChart({super.key, required this.title, required this.values});
  @override
  Widget build(BuildContext context) {
    final maximum = values.fold<double>(
      0,
      (current, entry) => entry.value > current ? entry.value : current,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTextStyles.title),
            const SizedBox(height: AppSpacing.md),
            if (values.isEmpty)
              const EmptyState()
            else
              ...values.map(
                (entry) => Row(
                  children: [
                    SizedBox(
                      width: 100,
                      child: Text(entry.key, style: AppTextStyles.caption),
                    ),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: maximum == 0 ? 0 : entry.value / maximum,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      entry.value.toStringAsFixed(0),
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Side sheet container used by registration forms.
class SideSheetPanel extends StatelessWidget {
  /// Panel title.
  final String title;

  /// Panel content.
  final Widget child;

  /// Creates a side sheet.
  const SideSheetPanel({super.key, required this.title, required this.child});
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    elevation: 3,
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTextStyles.title),
          const SizedBox(height: AppSpacing.md),
          Expanded(child: child),
        ],
      ),
    ),
  );
}

/// Confirmation dialog.
class ConfirmDialog extends StatelessWidget {
  /// Dialog title.
  final String title;

  /// Dialog message.
  final String message;

  /// Creates a confirmation dialog.
  const ConfirmDialog({super.key, required this.title, required this.message});
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(title),
    content: Text(message),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text(AppStrings.cancel),
      ),
      ElevatedButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text(AppStrings.save),
      ),
    ],
  );
}
