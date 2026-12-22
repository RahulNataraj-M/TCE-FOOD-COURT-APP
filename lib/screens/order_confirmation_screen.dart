import 'package:material_ui/material_ui.dart';
import '../controllers/cart_controller.dart';
import '../models/order.dart';
import '../services/app_scope.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_nav.dart';
import 'orders_screen.dart';

class OrderConfirmationScreen extends StatefulWidget {
  const OrderConfirmationScreen({super.key, this.order});

  /// The order that was just saved to Firestore.
  ///
  /// Null falls back to the signed-in user's active order, which keeps the
  /// screen usable when it is opened without a freshly placed order.
  final Order? order;

  @override
  State<OrderConfirmationScreen> createState() =>
      _OrderConfirmationScreenState();
}

class _OrderConfirmationScreenState extends State<OrderConfirmationScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_order != null) {
        CartController.instance.clear();
      }
    });
  }

  Order? get _order =>
      widget.order ?? AppScope.of(context).ordersController.activeOrder;

  @override
  Widget build(BuildContext context) {
    final order = _order;
    final isReplacement = order?.replacementFee != null;
    if (order == null) {
      return Scaffold(
        backgroundColor: AppColors.surface,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.marginMobile),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.receipt_long_outlined,
                  size: 48,
                  color: AppColors.secondary,
                ),
                const SizedBox(height: AppSpacing.md),
                const Text(
                  'No order details found.',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: () {
                      MainShellScope.maybeOf(context)?.selectTab(0);
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primaryContainer,
                      foregroundColor: AppColors.onPrimary,
                    ),
                    child: const Text('Back to Home'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.marginMobile),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.xl),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.borderSubtle),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black12,
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              children: [
                const _SuccessIcon(),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  isReplacement ? 'Replacement Saved' : 'Payment Successful',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  isReplacement
                      ? order.replacementFee == 0
                            ? 'No replacement fee is due.'
                            : 'Payment is pending. The replacement fee is due at the counter.'
                      : 'Your order has been placed successfully.',
                  style: TextStyle(
                    fontSize: 16,
                    height: 24 / 16,
                    color: AppColors.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xl),
                _OrderDetailsCard(order: order),
                const SizedBox(height: AppSpacing.xl),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: () {
                      // Opens the order history inside the current tab so the
                      // Home/Profile bottom bar stays visible.
                      Navigator.of(context).pushAndRemoveUntil(
                        MaterialPageRoute(builder: (_) => const OrdersScreen()),
                        (route) => route.isFirst,
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primaryContainer,
                      foregroundColor: AppColors.onPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long, size: 18),
                    label: const Text(
                      'View Order',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton(
                    onPressed: () {
                      MainShellScope.maybeOf(context)?.selectTab(0);
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text(
                      'Back to Home',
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
          ),
        ),
      ),
    );
  }
}

class _SuccessIcon extends StatelessWidget {
  const _SuccessIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        color: AppColors.successGreen.withValues(alpha: 0.1),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.check_circle,
        size: 48,
        color: AppColors.successGreen,
        fill: 1,
      ),
    );
  }
}

class _OrderDetailsCard extends StatelessWidget {
  final Order order;

  const _OrderDetailsCard({required this.order});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceGray,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        children: [
          _DetailRow(label: 'Order Number', value: order.id),
          if (order.pickupCode != null) ...[
            const Divider(color: AppColors.borderSubtle, height: AppSpacing.md),
            _DetailRow(label: 'Pickup PIN', value: order.pickupCode!),
          ],
          const Divider(color: AppColors.borderSubtle, height: AppSpacing.md),
          _DetailRow(label: 'Total Amount', value: '₹${order.total}'),
          if (order.replacementFee != null) ...[
            const Divider(color: AppColors.borderSubtle, height: AppSpacing.md),
            _DetailRow(
              label: order.replacementFee == 0
                  ? 'Replacement Fee'
                  : 'Replacement Fee Due',
              value: '₹${order.replacementFee}',
            ),
          ],
          if (order.paymentMethod != null) ...[
            const Divider(color: AppColors.borderSubtle, height: AppSpacing.md),
            _DetailRow(
              label: 'Payment Method',
              value: _paymentMethodLabel(order.paymentMethod!),
            ),
          ],
          const Divider(color: AppColors.borderSubtle, height: AppSpacing.md),
          const _StatusRow(),
        ],
      ),
    );
  }

  String _paymentMethodLabel(String method) {
    switch (method) {
      case 'upi':
        return 'UPI';
      case 'card':
        return 'Credit / Debit Card';
      case 'netBanking':
        return 'Net Banking';
      default:
        return method;
    }
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 14, color: AppColors.secondary),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12,
            letterSpacing: 0.6,
            fontWeight: FontWeight.w600,
            color: AppColors.onSurface,
          ),
        ),
      ],
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Text(
          'Status',
          style: TextStyle(fontSize: 14, color: AppColors.secondary),
        ),
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: AppColors.statusPending,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
            const Text(
              'Order Placed',
              style: TextStyle(
                fontSize: 12,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w600,
                color: AppColors.statusPending,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
