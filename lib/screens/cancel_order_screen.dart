import 'package:material_ui/material_ui.dart';
import '../controllers/orders_controller.dart';
import '../models/order.dart';
import '../services/app_scope.dart';
import '../services/firebase_errors.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

class CancelOrderScreen extends StatefulWidget {
  final Order? order;

  const CancelOrderScreen({super.key, this.order});

  @override
  State<CancelOrderScreen> createState() => _CancelOrderScreenState();
}

class _CancelOrderScreenState extends State<CancelOrderScreen> {
  String? _cancellingKey;

  Future<void> _confirmAndCancel(Order order) async {
    if (_cancellingKey != null || order.status != OrderStatus.placed) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel ${order.id}?'),
        content: Text(
          'Are you sure you want to cancel this order? This action cannot be '
          'undone and your refund of ₹${order.total} will be processed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Order'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: AppColors.onPrimary,
            ),
            child: const Text('Cancel Order'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _cancel(order, popAfter: false);
  }

  Future<void> _cancel(Order order, {bool popAfter = true}) async {
    if (_cancellingKey != null) return;
    final controller = AppScope.of(context).ordersController;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _cancellingKey = OrdersController.orderKey(order));
    try {
      await controller.cancelOrder(order);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Order ${order.id} has been cancelled. Refund of ₹${order.total} '
            'will be processed.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      if (popAfter) {
        // Return to the previous screen, which now reflects the cancellation.
        navigator.pop();
      } else if (mounted) {
        setState(() => _cancellingKey = null);
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _cancellingKey = null);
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
    final controller = AppScope.of(context).ordersController;
    return Scaffold(
      backgroundColor: AppColors.surfaceGray,
      body: Column(
        children: [
          _Header(onBack: () => Navigator.of(context).pop()),
          Expanded(
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final target = widget.order;
                if (target != null) {
                  final live = controller.findOrder(target) ?? target;
                  if (!live.isActive) {
                    return const _NoActiveOrder();
                  }
                  return _CancelBody(
                    order: live,
                    isCancelling:
                        _cancellingKey == OrdersController.orderKey(live),
                    onKeep: () => Navigator.of(context).pop(),
                    onCancel: () => _cancel(live),
                  );
                }

                final activeOrders = controller.activeOrders;
                if (activeOrders.isEmpty) {
                  return const _NoActiveOrder();
                }
                if (activeOrders.length == 1) {
                  final single = activeOrders.single;
                  return _CancelBody(
                    order: single,
                    isCancelling:
                        _cancellingKey == OrdersController.orderKey(single),
                    onKeep: () => Navigator.of(context).pop(),
                    onCancel: () => _cancel(single),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(AppSpacing.marginMobile),
                  itemCount: activeOrders.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: Text(
                          'You have ${activeOrders.length} active orders. '
                          'Choose which order to cancel.',
                          style: const TextStyle(
                            fontSize: 15,
                            color: AppColors.secondary,
                          ),
                        ),
                      );
                    }
                    final order = activeOrders[index - 1];
                    final key = OrdersController.orderKey(order);
                    final isCancellingThis = _cancellingKey == key;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _CancelableOrderCard(
                        order: order,
                        isCancelling: isCancellingThis,
                        isBusy: _cancellingKey != null,
                        onCancel: () => _confirmAndCancel(order),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final VoidCallback onBack;

  const _Header({required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
      child: Row(
        children: [
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back, color: AppColors.primary),
          ),
          const Expanded(
            child: Text(
              'Cancel Order',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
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

class _NoActiveOrder extends StatelessWidget {
  const _NoActiveOrder();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_circle_outline,
              size: 48,
              color: AppColors.successGreen,
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'No active order to cancel',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: AppColors.onSurface,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'You have no order in progress right now.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                height: 24 / 16,
                color: AppColors.secondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CancelBody extends StatelessWidget {
  final Order order;
  final bool isCancelling;
  final VoidCallback onKeep;
  final VoidCallback onCancel;

  const _CancelBody({
    required this.order,
    required this.isCancelling,
    required this.onKeep,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.marginMobile),
      child: Column(
        children: [
          _OrderSummaryCard(order: order),
          const SizedBox(height: AppSpacing.xl),
          const Icon(
            Icons.error,
            size: 40,
            color: AppColors.error,
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Cancel this order?',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: AppColors.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            'Are you sure you want to cancel this order? This action '
            'cannot be undone and your refund will be processed to the '
            'original payment method.',
            style: TextStyle(
              fontSize: 16,
              height: 24 / 16,
              color: AppColors.secondary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              onPressed: isCancelling ? null : onKeep,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryContainer,
                foregroundColor: AppColors.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text(
                'Keep Order',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton(
              onPressed: isCancelling || order.status != OrderStatus.placed
                  ? null
                  : onCancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: const BorderSide(color: AppColors.error, width: 2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: isCancelling
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.error,
                      ),
                    )
                  : const Text(
                      'Cancel Order',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
          if (order.status != OrderStatus.placed) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This order is already ${order.status.name} and can no longer be cancelled.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CancelableOrderCard extends StatelessWidget {
  final Order order;
  final bool isCancelling;
  final bool isBusy;
  final VoidCallback onCancel;

  const _CancelableOrderCard({
    required this.order,
    required this.isCancelling,
    required this.isBusy,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final canCancel = order.status == OrderStatus.placed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OrderSummaryCard(order: order),
        const SizedBox(height: AppSpacing.xs),
        SizedBox(
          height: 44,
          child: OutlinedButton(
            onPressed: isBusy || !canCancel ? null : onCancel,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              side: BorderSide(
                color: canCancel ? AppColors.error : AppColors.borderSubtle,
                width: 1.5,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: isCancelling
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.error,
                    ),
                  )
                : const Text(
                    'Cancel Order',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ),
        if (!canCancel) ...[
          const SizedBox(height: 4),
          Text(
            'This order is already ${order.status.name} and can no longer be cancelled.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.error,
            ),
          ),
        ],
      ],
    );
  }
}

class _OrderSummaryCard extends StatelessWidget {
  final Order order;

  const _OrderSummaryCard({required this.order});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ORDER REFERENCE',
                    style: TextStyle(
                      fontSize: 12,
                      letterSpacing: 0.6,
                      fontWeight: FontWeight.w600,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.base),
                  Text(
                    order.id,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onSurface,
                    ),
                  ),
                ],
              ),
              OrderStatusBadge(status: order.status),
            ],
          ),
          const Divider(color: AppColors.borderSubtle, height: AppSpacing.lg),
          for (final item in order.items)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Row(
                children: [
                  Text(
                    item.name,
                    style: const TextStyle(
                      fontSize: 16,
                      color: AppColors.onSurface,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'x ${item.quantity}',
                    style: const TextStyle(
                      fontSize: 12,
                      letterSpacing: 0.6,
                      fontWeight: FontWeight.w600,
                      color: AppColors.secondary,
                    ),
                  ),
                ],
              ),
            ),
          const Divider(color: AppColors.borderSubtle, height: AppSpacing.lg),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Total Refund',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: AppColors.onSurface,
                ),
              ),
              Text(
                '₹${order.total}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryContainer,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
