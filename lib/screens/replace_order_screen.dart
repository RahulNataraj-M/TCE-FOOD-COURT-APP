import 'package:material_ui/material_ui.dart';

import '../controllers/orders_controller.dart';
import '../models/menu_item.dart';
import '../models/order.dart';
import '../services/app_scope.dart';
import '../services/firebase_errors.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'order_confirmation_screen.dart';

/// Allows a student to replace one line in an active order with an available
/// menu item within that line's recorded value.
class ReplaceOrderScreen extends StatefulWidget {
  final Order? order;

  const ReplaceOrderScreen({super.key, this.order});

  @override
  State<ReplaceOrderScreen> createState() => _ReplaceOrderScreenState();
}

class _ReplaceOrderScreenState extends State<ReplaceOrderScreen> {
  bool _isReplacing = false;
  String? _selectedOrderKey;
  int? _selectedItemIndex;
  MenuItem? _selectedReplacement;
  String? _selectedPaymentMethod;
  Stream<double>? _replacementFeePercentStream;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _replacementFeePercentStream ??= AppScope.of(
      context,
    ).settingsRepository.watchReplacementFeePercent();
  }

  int _replacementFee(int replacementLineTotal, double percent) {
    if (percent == 0) return 0;
    final roundedFee = (replacementLineTotal * percent / 100).round();
    return roundedFee == 0 ? 1 : roundedFee;
  }

  String _formatPercent(double percent) {
    return percent == percent.roundToDouble()
        ? percent.toStringAsFixed(0)
        : percent.toString();
  }

  bool _isSameMenuItem(MenuItem first, MenuItem second) {
    if (first.docId != null && second.docId != null) {
      return first.docId == second.docId;
    }
    return first.name == second.name && first.category == second.category;
  }

  Future<void> _confirmReplacement(
    Order currentOrder,
    double feePercent,
  ) async {
    if (_isReplacing) return;
    final selectedIndex = _selectedItemIndex;
    final selectedReplacement = _selectedReplacement;
    final paymentMethod = _selectedPaymentMethod;
    if (selectedIndex == null ||
        selectedReplacement == null ||
        paymentMethod == null ||
        selectedIndex < 0 ||
        selectedIndex >= currentOrder.items.length) {
      return;
    }

    MenuItem? replacement;
    for (final item in AppScope.of(context).menuController.items) {
      if (item.available &&
          item.price > 0 &&
          _isSameMenuItem(item, selectedReplacement)) {
        replacement = item;
        break;
      }
    }
    final eligibleReplacement = replacement;
    if (eligibleReplacement == null) {
      setState(() {
        _selectedReplacement = null;
        _selectedPaymentMethod = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'That replacement is no longer available. Choose another.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final originalLine = currentOrder.items[selectedIndex];
    final replacementLineTotal =
        eligibleReplacement.price * originalLine.quantity;
    if (replacementLineTotal > originalLine.total) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The replacement exceeds the selected item’s total.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (currentOrder.total < originalLine.total) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The selected item total is inconsistent with the order.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final fee = _replacementFee(replacementLineTotal, feePercent);
    final newTotal =
        currentOrder.total - originalLine.total + replacementLineTotal + fee;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm Item Replacement'),
        content: Text(
          'Replace ${originalLine.name} × ${originalLine.quantity} with '
          '${eligibleReplacement.name} × ${originalLine.quantity}?\n\n'
          'Replacement total: ₹$replacementLineTotal '
          '(within the recorded ₹${originalLine.total} line total)\n'
          '${_formatPercent(feePercent)}% replacement fee: ₹$fee\n'
          '${fee == 0 ? 'No replacement fee is due.' : 'Fee due now: ₹$fee via ${_paymentMethodLabel(paymentMethod)}.'}\n\n'
          '${fee == 0 ? 'No gateway payment is due.' : 'Payment remains pending until a payment gateway is configured.'}',
        ),
        actions: [
          TextButton(
            onPressed: _isReplacing ? null : () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Item'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Confirm • ₹$fee'),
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
        total: newTotal,
        placedAt: DateTime.now(),
        paymentMethod: paymentMethod,
        paymentStatus: fee == 0 ? 'no_fee' : 'pending_gateway',
        replacementFee: fee,
        pickupCode: Order.generatePickupCode(),
        items: List<OrderItem>.of(currentOrder.items)
          ..[selectedIndex] = OrderItem(
            name: eligibleReplacement.name,
            quantity: originalLine.quantity,
            unitPrice: eligibleReplacement.price,
          ),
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
            child: StreamBuilder<double>(
              stream: _replacementFeePercentStream,
              builder: (context, feeSnapshot) {
                if (feeSnapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.marginMobile),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            FirebaseErrors.describe(feeSnapshot.error!),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          FilledButton(
                            onPressed: () => setState(() {
                              _replacementFeePercentStream = AppScope.of(
                                context,
                              ).settingsRepository.watchReplacementFeePercent();
                            }),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                if (!feeSnapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final feePercent = feeSnapshot.data!;
                return ListenableBuilder(
                  listenable: Listenable.merge([
                    ordersController,
                    menuController,
                  ]),
                  builder: (context, _) {
                    final explicitOrder = widget.order;
                    final activeOrders = ordersController.activeOrders;

                    Order? currentOrder;
                    final showPicker =
                        explicitOrder == null && activeOrders.length > 1;
                    if (explicitOrder != null) {
                      currentOrder =
                          ordersController.findOrder(explicitOrder) ??
                          explicitOrder;
                    } else if (activeOrders.isNotEmpty) {
                      final selectedKey = _selectedOrderKey;
                      currentOrder = activeOrders.firstWhere(
                        (o) => OrdersController.orderKey(o) == selectedKey,
                        orElse: () => activeOrders.firstWhere(
                          (o) => o.status == OrderStatus.placed,
                          orElse: () => activeOrders.first,
                        ),
                      );
                    }

                    if (currentOrder == null || !currentOrder.isActive) {
                      return const _EmptyReplaceState(
                        title: 'No active order to replace',
                        subtitle:
                            'Place an order first before requesting a replacement.',
                      );
                    }

                    final targetOrder = currentOrder;

                    if (targetOrder.status != OrderStatus.placed) {
                      return _EmptyReplaceState(
                        title: 'Order cannot be replaced',
                        subtitle:
                            'Order ${targetOrder.id} is already ${targetOrder.status.name}. Only orders in Placed status can be replaced.',
                      );
                    }

                    final selectedIndex = _selectedItemIndex;
                    final selectedLine =
                        selectedIndex != null &&
                            selectedIndex >= 0 &&
                            selectedIndex < targetOrder.items.length
                        ? targetOrder.items[selectedIndex]
                        : null;
                    final replacements = selectedLine == null
                        ? const <MenuItem>[]
                        : menuController.items
                              .where(
                                (item) =>
                                    item.available &&
                                    item.price > 0 &&
                                    item.name != selectedLine.name &&
                                    item.price * selectedLine.quantity <=
                                        selectedLine.total,
                              )
                              .toList();
                    MenuItem? replacement;
                    final selectedReplacement = _selectedReplacement;
                    if (selectedReplacement != null) {
                      for (final item in replacements) {
                        if (_isSameMenuItem(item, selectedReplacement)) {
                          replacement = item;
                          break;
                        }
                      }
                    }
                    final replacementTotal =
                        selectedLine == null || replacement == null
                        ? 0
                        : replacement.price * selectedLine.quantity;
                    final fee = replacement == null
                        ? 0
                        : _replacementFee(replacementTotal, feePercent);

                    return ListView(
                      padding: const EdgeInsets.all(AppSpacing.marginMobile),
                      children: [
                        if (showPicker) ...[
                          _SectionLabel(
                            'Select Order to Replace (${activeOrders.length})',
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          for (final order in activeOrders)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              child: _CurrentOrderCard(
                                order: order,
                                selectable: true,
                                selected:
                                    OrdersController.orderKey(order) ==
                                    OrdersController.orderKey(targetOrder),
                                onTap: order.status != OrderStatus.placed
                                    ? null
                                    : () => setState(() {
                                        _selectedOrderKey =
                                            OrdersController.orderKey(order);
                                        _selectedItemIndex = null;
                                        _selectedReplacement = null;
                                        _selectedPaymentMethod = null;
                                      }),
                              ),
                            ),
                          const SizedBox(height: AppSpacing.md),
                        ] else ...[
                          const _SectionLabel('Current Order'),
                          const SizedBox(height: AppSpacing.xs),
                          _CurrentOrderCard(order: targetOrder),
                          const SizedBox(height: AppSpacing.lg),
                        ],
                        const _SectionLabel('Choose the item to replace'),
                        const SizedBox(height: AppSpacing.sm),
                        for (
                          var index = 0;
                          index < targetOrder.items.length;
                          index++
                        )
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.sm,
                            ),
                            child: _OrderLineCard(
                              line: targetOrder.items[index],
                              selected: selectedIndex == index,
                              onTap: () => setState(() {
                                _selectedItemIndex = index;
                                _selectedReplacement = null;
                                _selectedPaymentMethod = null;
                              }),
                            ),
                          ),
                        if (selectedLine != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          _SectionLabel(
                            'Replacement options within ₹${selectedLine.total}',
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          if (replacements.isEmpty)
                            const Text(
                              'No available menu items fit within this item’s recorded total.',
                              style: TextStyle(
                                fontSize: 14,
                                color: AppColors.secondary,
                              ),
                            ),
                          for (final item in replacements)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.sm,
                              ),
                              child: _ReplacementCard(
                                quantity: selectedLine.quantity,
                                fee: _replacementFee(
                                  item.price * selectedLine.quantity,
                                  feePercent,
                                ),
                                item: item,
                                selected: replacement == item,
                                isBusy: _isReplacing,
                                onSelect: () => setState(() {
                                  _selectedReplacement = item;
                                  _selectedPaymentMethod = null;
                                }),
                              ),
                            ),
                        ],
                        if (replacement != null && selectedLine != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          const _SectionLabel('Choose payment method again'),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Replacement fee: ₹$fee (${_formatPercent(feePercent)}%, rounded to the nearest rupee${feePercent == 0 ? '' : '; minimum ₹1'}).',
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.onSurface,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Wrap(
                            spacing: AppSpacing.sm,
                            children: [
                              for (final method in const [
                                ('upi', 'UPI'),
                                ('card', 'Credit / Debit Card'),
                                ('netBanking', 'Net Banking'),
                              ])
                                ChoiceChip(
                                  label: Text(method.$2),
                                  selected: _selectedPaymentMethod == method.$1,
                                  onSelected: _isReplacing
                                      ? null
                                      : (selected) => setState(
                                          () => _selectedPaymentMethod =
                                              selected ? method.$1 : null,
                                        ),
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          const Text(
                            'Payment is not processed in-app yet. The selected method is saved; any fee remains pending for counter payment.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.secondary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed:
                                  _isReplacing || _selectedPaymentMethod == null
                                  ? null
                                  : () => _confirmReplacement(
                                      targetOrder,
                                      feePercent,
                                    ),
                              child: _isReplacing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text('Replace item • Pay ₹$fee'),
                            ),
                          ),
                        ],
                      ],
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

class _ReplaceHeader extends StatelessWidget {
  const _ReplaceHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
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
              style: const TextStyle(fontSize: 15, color: AppColors.secondary),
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
  final bool selectable;
  final bool selected;
  final VoidCallback? onTap;

  const _CurrentOrderCard({
    required this.order,
    this.selectable = false,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final summary = order.items
        .map((i) => '${i.name} × ${i.quantity}')
        .join(', ');
    final card = Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? AppColors.primary : AppColors.borderSubtle,
          width: selected ? 2 : 1,
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Row(
        children: [
          if (selectable) ...[
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? AppColors.primary : AppColors.secondary,
            ),
            const SizedBox(width: AppSpacing.sm),
          ] else ...[
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.receipt_long, color: AppColors.primary),
            ),
            const SizedBox(width: AppSpacing.md),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      order.id,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.secondary,
                      ),
                    ),
                    OrderStatusBadge(status: order.status),
                  ],
                ),
                const SizedBox(height: 4),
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
          const SizedBox(width: AppSpacing.xs),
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
    if (!selectable || onTap == null) return card;
    return GestureDetector(onTap: onTap, child: card);
  }
}

class _OrderLineCard extends StatelessWidget {
  final OrderItem line;
  final bool selected;
  final VoidCallback onTap;

  const _OrderLineCard({
    required this.line,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.borderSubtle,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? AppColors.primary : AppColors.secondary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${line.name} × ${line.quantity}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Recorded line total: ₹${line.total}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.secondary,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '₹${line.total}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReplacementCard extends StatelessWidget {
  final int quantity;
  final int fee;
  final MenuItem item;
  final bool selected;
  final bool isBusy;
  final VoidCallback onSelect;

  const _ReplacementCard({
    required this.quantity,
    required this.fee,
    required this.item,
    required this.selected,
    required this.isBusy,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final lineTotal = item.price * quantity;

    return InkWell(
      onTap: isBusy ? null : onSelect,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.borderSubtle,
            width: selected ? 2 : 1,
          ),
          boxShadow: const [
            BoxShadow(
              color: Colors.black12,
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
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
                    '₹${item.price} × $quantity = ₹$lineTotal',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '5% fee: ₹$fee',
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
            const SizedBox(width: AppSpacing.xs),
            SizedBox(
              height: 40,
              child: FilledButton(
                onPressed: isBusy ? null : onSelect,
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
                child: Text(
                  selected ? 'Selected' : 'Select',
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
      ),
    );
  }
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
