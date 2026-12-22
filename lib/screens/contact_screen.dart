import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../config/app_config.dart';
import '../services/app_scope.dart';
import '../services/firebase_errors.dart';
import '../theme/app_theme.dart';

class ContactScreen extends StatefulWidget {
  const ContactScreen({super.key});

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  final _feedbackController = TextEditingController();
  int _rating = 0;
  bool _submitted = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || _submitted) return;
    setState(() => _isSubmitting = true);

    final messenger = ScaffoldMessenger.of(context);
    final supportRepo = AppScope.of(context).supportRepository;

    try {
      await supportRepo.submitFeedback(
        rating: _rating,
        message: _feedbackController.text,
      );
      if (!mounted) return;
      setState(() {
        _submitted = true;
        _isSubmitting = false;
      });
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Feedback submitted. Thank you!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(FirebaseErrors.describe(error)),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _reportProblem(String category) async {
    final services = AppScope.of(context);
    final activeOrders = services.ordersController.activeOrders;
    String? selectedOrderId =
        activeOrders.isNotEmpty ? activeOrders.first.id : null;
    final detailsController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Report: $category'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (activeOrders.length > 1) ...[
                DropdownButtonFormField<String>(
                  initialValue: selectedOrderId,
                  decoration: const InputDecoration(
                    labelText: 'Related order',
                  ),
                  items: [
                    for (final order in activeOrders)
                      DropdownMenuItem(
                        value: order.id,
                        child: Text('${order.id} (₹${order.total})'),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => selectedOrderId = v),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: detailsController,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Describe the issue (optional)...',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Submit Report'),
            ),
          ],
        ),
      ),
    );
    final details = detailsController.text;
    detailsController.dispose();
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);

    try {
      await services.supportRepository.submitIssue(
        category: category,
        description: details,
        orderDisplayId: selectedOrderId,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Issue "$category" submitted to Food Court support.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(FirebaseErrors.describe(error)),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceGray,
      body: Column(
        children: [
          Container(
            color: AppColors.surface,
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top,
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back, color: AppColors.primary),
                ),
                const Expanded(
                  child: Text(
                    'TCE Food Court',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 48),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.marginMobile),
              children: [
                const Text(
                  'Contact Us',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                const Text(
                  "We're here to help. Reach out or leave feedback.",
                  style: TextStyle(fontSize: 14, color: AppColors.secondary),
                ),
                const SizedBox(height: AppSpacing.lg),
                const _ContactNumber(
                  title: 'Food Court Counter',
                  number: AppConfig.foodCourtPhone,
                ),
                const SizedBox(height: AppSpacing.md),
                const _ContactNumber(
                  title: 'Food Court Administration',
                  number: AppConfig.foodCourtAdminPhone,
                ),
                const SizedBox(height: AppSpacing.lg),
                _FeedbackCard(
                  rating: _rating,
                  controller: _feedbackController,
                  submitted: _submitted,
                  isSubmitting: _isSubmitting,
                  onRating: (r) => setState(() => _rating = r),
                  onChanged: () => setState(() {}),
                  onSubmit: _submit,
                ),
                const SizedBox(height: AppSpacing.lg),
                _ProblemCategories(onSelect: _reportProblem),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactNumber extends StatelessWidget {
  final String title;
  final String number;

  const _ContactNumber({required this.title, required this.number});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        Clipboard.setData(ClipboardData(text: number));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Copied $number to clipboard'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.borderSubtle),
          boxShadow: const [
            BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 2)),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12,
                      letterSpacing: 0.6,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onSurface,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.base),
                  Text(
                    number,
                    style: const TextStyle(
                      fontSize: 16,
                      color: AppColors.primaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.call,
              color: AppColors.primaryContainer,
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedbackCard extends StatelessWidget {
  final int rating;
  final TextEditingController controller;
  final bool submitted;
  final bool isSubmitting;
  final ValueChanged<int> onRating;
  final VoidCallback onChanged;
  final VoidCallback onSubmit;

  const _FeedbackCard({
    required this.rating,
    required this.controller,
    required this.submitted,
    required this.isSubmitting,
    required this.onRating,
    required this.onChanged,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderSubtle),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Provide Feedback',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              5,
              (i) => GestureDetector(
                onTap: submitted ? null : () => onRating(i + 1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: AppSpacing.sm,
                  ),
                  child: Icon(
                    i < rating ? Icons.star : Icons.star_border,
                    size: 30,
                    color: i < rating
                        ? AppColors.primaryContainer
                        : AppColors.secondary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Experience details',
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w600,
              color: AppColors.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          TextField(
            controller: controller,
            maxLines: 4,
            enabled: !submitted && !isSubmitting,
            onChanged: (_) => onChanged(),
            decoration: InputDecoration(
              hintText: 'Tell us about your experience...',
              hintStyle: const TextStyle(
                fontSize: 14,
                color: AppColors.secondary,
              ),
              filled: true,
              fillColor: AppColors.surfaceGray,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppColors.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: AppColors.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 1.5,
                ),
              ),
            ),
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              onPressed: submitted ||
                      isSubmitting ||
                      controller.text.trim().isEmpty
                  ? null
                  : onSubmit,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryContainer,
                foregroundColor: AppColors.onPrimary,
                disabledBackgroundColor:
                    AppColors.primaryContainer.withValues(alpha: 0.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.onPrimary,
                      ),
                    )
                  : Text(
                      submitted ? 'Thank you!' : 'Submit Feedback',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProblemCategories extends StatelessWidget {
  final ValueChanged<String> onSelect;

  const _ProblemCategories({required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Report a Problem',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: AppSpacing.md),
        for (final label in const [
          'Wrong item',
          'Missing item',
          'Payment problem',
          'Other',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Material(
              color: AppColors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                onTap: () => onSelect(label),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.borderSubtle),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 16,
                            color: AppColors.onSurface,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right,
                        color: AppColors.secondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
