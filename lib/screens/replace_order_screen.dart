import 'package:flutter/material.dart';

import '../models/menu_item.dart';
import '../models/order.dart';
import '../services/app_scope.dart';
import '../services/firebase_errors.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'order_confirmation_screen.dart';

/// Allows a student to replace an active `placed` order with another available
/// item from the live menu, cancelling the old order and creating the new one.
class ReplaceOrderScreen extends StatefulWidget {
  final Order? order;

  const ReplaceOrderScreen({super.key, this.order});

  @override
  State<ReplaceOrderScreen> createState() => _ReplaceOrderScreenState();
}

class _ReplaceOrderScreenState extends State<ReplaceOrderScreen> {
  bool _isReplacing = false;

  Future<void> _replaceWith(Order currentOrder, MenuItem replacement) async {
    if (_isReplacing) return;
    final diff = replacement.price - currentOrder.total;
    final diffText = diff == 0
        ? 'No price difference.'
        : diff < 0
            ? 'Refund of ₹${diff.abs()} will be processed.'
            : 'Extra ₹$diff payable for the replacement.';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Replacement'),
        content: Text(
          'Cancel ${currentOrder.id} and replace with 1 × ${replacement.name} '
          '(₹${replacement.price})?\n\n$diffText',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Current'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Replace Order'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isReplacing = true);
    final ordersController = AppScope.of(context).ordersController;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      final newOrder = Order(
        id: Order.generateDisplayId(),
        total: replacement.price,
        placedAt: DateTime.now(),
        paymentMethod: currentOrder.paymentMethod ?? 'upi',
        paymentStatus: 'pending_gateway',
        pickupCode: Order.generatePickupCode(),
        items: [
          OrderItem(
            name: replacement.name,
            quantity: 1,
            unitPrice: replacement.price,
          ),
        ],
      );
      final saved = await ordersController.replaceOrder(currentOrder, newOrder);
      if (!mounted) return;
      navigator.pushReplacement(
        MaterialPageRoute(
          builder: (_) => OrderConfirmationScreen(order: saved),
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _isReplacing = false);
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
    final services = AppScope.of(context);
    final ordersController = services.ordersController;
    final menuController = services.menuController;

    return Scaffold(
      backgroundColor: AppColors.surfaceGray,
      body: Column(
        children: [
          const _ReplaceHeader(),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([ordersController, menuController]),
              builder: (context, _) {
                final currentOrder = widget.order ?? ordersController.activeOrder;
                if (currentOrder == null || !currentOrder.isActive) {
                  return const _EmptyReplaceState(
                    title: 'No active order to replace',
                    subtitle: 'Place an order first before requesting a replacement.',
                  );
                }
                if (currentOrder.status != OrderStatus.placed) {
                  return _EmptyReplaceState(
                    title: 'Order cannot be replaced',
                    subtitle:
                        'Order ${currentOrder.id} is already ${currentOrder.status.name}. Only orders in Placed status can be replaced.',
                  );
                }

                final replacements = menuController.items
                    .where((item) => item.available)
                    .toList();

                return ListView(
                  padding: const EdgeInsets.all(AppSpacing.marginMobile),
                  children: [
                    const _SectionLabel('Current Order'),
                    const SizedBox(height: AppSpacing.xs),
                    _CurrentOrderCard(order: currentOrder),
                    const SizedBox(height: AppSpacing.lg),
                    const _SectionLabel('Replace with'),
                    const SizedBox(height: AppSpacing.sm),
                    for (final item in replacements)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: _ReplacementCard(
                          currentTotal: currentOrder.total,
                          item: item,
                          isBusy: _isReplacing,
                          onReplace: () => _replaceWith(currentOrder, item),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplaceHeader extends StatelessWidget {
  const _ReplaceHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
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
              'Replace Order',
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
    );
  }
}

class _EmptyReplaceState extends StatelessWidget {
  final String title;
  final String subtitle;

  const _EmptyReplaceState({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.published_with_changes,
              size: 48,
              color: AppColors.secondary,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: AppColors.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 15,
                color: AppColors.secondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 12,
        letterSpacing: 0.6,
        fontWeight: FontWeight.w600,
        color: AppColors.onSurfaceVariant,
      ),
    );
  }
}

class _CurrentOrderCard extends StatelessWidget {
  final Order order;

  const _CurrentOrderCard({required this.order});

  @override
  Widget build(BuildContext context) {
    final summary =
        order.items.map((i) => '${i.name} × ${i.quantity}').join(', ');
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
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.receipt_long,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.id,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.secondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  summary,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onSurface,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '₹${order.total}',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplacementCard extends StatelessWidget {
  final int currentTotal;
  final MenuItem item;
  final bool isBusy;
  final VoidCallback onReplace;

  const _ReplacementCard({
    required this.currentTotal,
    required this.item,
    required this.isBusy,
    required this.onReplace,
  });

  @override
  Widget build(BuildContext context) {
    final diff = item.price - currentTotal;
    final refund = diff < 0;
    final diffAbs = diff.abs();
    final diffLabel = diff == 0
        ? 'Same price'
        : refund
            ? 'Refund: ₹$diffAbs'
            : 'Pay extra: ₹$diffAbs';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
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
          FoodImage(
            asset: item.imageAsset,
            fallbackLabel: item.name,
            width: 80,
            height: 80,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '₹${item.price}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  diffLabel,
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w600,
                    color: diff == 0
                        ? AppColors.secondary
                        : refund
                            ? AppColors.successGreen
                            : AppColors.error,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          SizedBox(
            height: 40,
            child: FilledButton(
              onPressed: isBusy ? null : onReplace,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryContainer,
                foregroundColor: AppColors.onPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text(
                'Replace',
                style: TextStyle(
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
