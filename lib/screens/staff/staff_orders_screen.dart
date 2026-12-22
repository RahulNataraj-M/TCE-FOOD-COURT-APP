import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../models/order.dart';
import '../../services/app_scope.dart';
import '../../services/firebase_errors.dart';
import '../../theme/app_theme.dart';

/// Staff dashboard showing recent orders across all students.
///
/// Orders can be filtered by status or searched by order ID / email, and
/// advanced with one tap: Placed → Preparing → Ready → Completed (or
/// Cancelled after confirmation).
class StaffOrdersScreen extends StatefulWidget {
  const StaffOrdersScreen({super.key});

  @override
  State<StaffOrdersScreen> createState() => _StaffOrdersScreenState();
}

class _StaffOrdersScreenState extends State<StaffOrdersScreen> {
  List<Order> _orders = const [];
  bool _isLoading = true;
  Object? _error;
  bool _showHistory = false;
  OrderStatus? _statusFilter;
  String _search = '';
  final _searchController = TextEditingController();
  bool _didSubscribe = false;
  StreamSubscription<List<Order>>? _subscription;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didSubscribe) return;
    _didSubscribe = true;
    _subscribe();
  }

  /// Subscribes to the live order queue. New orders placed by students appear
  /// automatically, and status changes made here are reflected everywhere.
  void _subscribe() {
    _subscription?.cancel();
    setState(() {
      _isLoading = true;
      _error = null;
    });
    _subscription =
        AppScope.of(context).orderRepository.watchAllOrders().listen(
      (orders) {
        if (!mounted) return;
        setState(() {
          _orders = orders;
          _isLoading = false;
          _error = null;
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _error = error;
          _isLoading = false;
        });
      },
    );
  }

  Future<void> _updateStatus(Order order, OrderStatus status) async {
    if (status == OrderStatus.cancelled) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cancel Order'),
          content: Text('Cancel ${order.id}? This cannot be undone.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: AppColors.onError,
              ),
              child: const Text('Cancel Order'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final messenger = ScaffoldMessenger.of(context);
    try {
      await AppScope.of(context).orderRepository.updateStatus(order, status);
    } on Object catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Failed to update order: ${FirebaseErrors.describe(error)}',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  List<Order> get _filteredOrders {
    final q = _search.trim().toLowerCase();
    return _orders.where((o) {
      if (_statusFilter != null && o.status != _statusFilter) return false;
      if (q.isEmpty) return true;
      return o.id.toLowerCase().contains(q) ||
          (o.userEmail?.toLowerCase().contains(q) ?? false) ||
          (o.pickupCode?.contains(q) ?? false);
    }).toList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredOrders;
    final hasSearch = _search.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: AppColors.surfaceGray,
      body: Column(
        children: [
          _StaffHeader(
            orderCount: _orders.where((o) => o.isActive).length,
            selectedFilter: _statusFilter,
            searchController: _searchController,
            onFilterChanged: (status) => setState(() => _statusFilter = status),
            onSearchChanged: (v) => setState(() => _search = v),
            onClearSearch: () {
              _searchController.clear();
              setState(() => _search = '');
            },
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _ErrorView(error: _error!, onRetry: _subscribe)
                    : _OrderQueue(
                        orders: filtered,
                        showHistory:
                            _showHistory || _statusFilter != null || hasSearch,
                        onToggleHistory: () =>
                            setState(() => _showHistory = !_showHistory),
                        onUpdateStatus: _updateStatus,
                      ),
          ),
        ],
      ),
    );
  }
}

class _StaffHeader extends StatelessWidget {
  final int orderCount;
  final OrderStatus? selectedFilter;
  final TextEditingController searchController;
  final ValueChanged<OrderStatus?> onFilterChanged;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;

  const _StaffHeader({
    required this.orderCount,
    required this.selectedFilter,
    required this.searchController,
    required this.onFilterChanged,
    required this.onSearchChanged,
    required this.onClearSearch,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.marginMobile,
          AppSpacing.md,
          AppSpacing.marginMobile,
          AppSpacing.sm,
        ),
        child: Column(
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Incoming Orders',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                if (orderCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      '$orderCount active',
                      style: const TextStyle(
                        color: AppColors.onPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: searchController,
              onChanged: onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Search by order #, PIN, or email...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: onClearSearch,
                        icon: const Icon(Icons.close, size: 18),
                      ),
                isDense: true,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _FilterChip(
                    label: 'All',
                    selected: selectedFilter == null,
                    onTap: () => onFilterChanged(null),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  for (final status in OrderStatus.values) ...[
                    _FilterChip(
                      label: status.name[0].toUpperCase() +
                          status.name.substring(1),
                      selected: selectedFilter == status,
                      onTap: () => onFilterChanged(status),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}

class _OrderQueue extends StatelessWidget {
  final List<Order> orders;
  final bool showHistory;
  final VoidCallback onToggleHistory;
  final void Function(Order, OrderStatus) onUpdateStatus;

  const _OrderQueue({
    required this.orders,
    required this.showHistory,
    required this.onToggleHistory,
    required this.onUpdateStatus,
  });

  @override
  Widget build(BuildContext context) {
    final active = orders.where((o) => o.isActive).toList();
    final closed = orders.where((o) => !o.isActive).toList();
    final visibleClosed =
        showHistory ? closed.take(50).toList() : const <Order>[];

    return CustomScrollView(
      slivers: [
        if (active.isEmpty && closed.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.all(AppSpacing.marginMobile),
            sliver: SliverToBoxAdapter(child: _EmptyState()),
          ),
        if (active.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.marginMobile,
              AppSpacing.marginMobile,
              AppSpacing.marginMobile,
              0,
            ),
            sliver: SliverList.builder(
              itemCount: active.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _StaffOrderCard(
                  order: active[index],
                  onUpdateStatus: onUpdateStatus,
                ),
              ),
            ),
          ),
        if (closed.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.marginMobile,
              active.isNotEmpty ? AppSpacing.lg : AppSpacing.marginMobile,
              AppSpacing.marginMobile,
              showHistory ? 0 : AppSpacing.marginMobile,
            ),
            sliver: SliverToBoxAdapter(
              child: InkWell(
                onTap: onToggleHistory,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Completed & Cancelled (${closed.length})',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.onSurface,
                          ),
                        ),
                      ),
                      Icon(
                        showHistory ? Icons.expand_less : Icons.expand_more,
                        color: AppColors.secondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (visibleClosed.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.marginMobile,
              0,
              AppSpacing.marginMobile,
              AppSpacing.marginMobile,
            ),
            sliver: SliverList.builder(
              itemCount: visibleClosed.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: _StaffOrderCard(
                  order: visibleClosed[index],
                  onUpdateStatus: onUpdateStatus,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StaffOrderCard extends StatelessWidget {
  final Order order;
  final void Function(Order, OrderStatus) onUpdateStatus;

  const _StaffOrderCard({required this.order, required this.onUpdateStatus});

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (order.status) {
      OrderStatus.placed => AppColors.statusPending,
      OrderStatus.preparing => AppColors.tertiary,
      OrderStatus.ready => AppColors.successGreen,
      OrderStatus.completed => AppColors.secondary,
      OrderStatus.cancelled => AppColors.error,
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderSubtle),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                order.id,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.onSurface,
                ),
              ),
              if (order.pickupCode != null) ...[
                const SizedBox(width: AppSpacing.xs),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'PIN: ${order.pickupCode}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  order.status.name.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          if (order.userEmail != null) ...[
            const SizedBox(height: 2),
            Text(
              '${order.userEmail!} · ${_formatStaffTime(order.placedAt)}',
              style: const TextStyle(fontSize: 12, color: AppColors.secondary),
            ),
          ] else ...[
            const SizedBox(height: 2),
            Text(
              _formatStaffTime(order.placedAt),
              style: const TextStyle(fontSize: 12, color: AppColors.secondary),
            ),
          ],
          const SizedBox(height: AppSpacing.xs),
          for (final item in order.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '${item.quantity} × ${item.name}',
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.onSurface,
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Text(
                '₹${order.total}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
              const Spacer(),
              if (order.isActive)
                _StatusButtons(order: order, onUpdateStatus: onUpdateStatus),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusButtons extends StatelessWidget {
  final Order order;
  final void Function(Order, OrderStatus) onUpdateStatus;

  const _StatusButtons({required this.order, required this.onUpdateStatus});

  @override
  Widget build(BuildContext context) {
    final buttons = switch (order.status) {
      OrderStatus.placed => [
          (label: 'Start Preparing', status: OrderStatus.preparing),
          (label: 'Cancel', status: OrderStatus.cancelled),
        ],
      OrderStatus.preparing => [
          (label: 'Mark Ready', status: OrderStatus.ready),
          (label: 'Cancel', status: OrderStatus.cancelled),
        ],
      OrderStatus.ready => [
          (label: 'Complete', status: OrderStatus.completed),
          (label: 'Cancel', status: OrderStatus.cancelled),
        ],
      _ => const <({String label, OrderStatus status})>[],
    };

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final button in buttons)
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: SizedBox(
              height: 32,
              child: button.status == OrderStatus.cancelled
                  ? OutlinedButton(
                      onPressed: () => onUpdateStatus(order, button.status),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: const BorderSide(color: AppColors.error),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                        ),
                      ),
                      child: Text(
                        button.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                    )
                  : FilledButton(
                      onPressed: () => onUpdateStatus(order, button.status),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primaryContainer,
                        foregroundColor: AppColors.onPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                        ),
                      ),
                      child: Text(
                        button.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl * 3),
      child: Column(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 64,
            color: AppColors.secondary.withValues(alpha: 0.4),
          ),
          const SizedBox(height: AppSpacing.md),
          const Text(
            'No active orders',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: AppColors.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            'New orders will appear here in real time.',
            style: TextStyle(fontSize: 14, color: AppColors.secondary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const _ErrorView({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: AppColors.error),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Could not load orders.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              FirebaseErrors.describe(error),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.secondary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryContainer,
                foregroundColor: AppColors.onPrimary,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatStaffTime(DateTime date) {
  final local = date.toLocal();
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour < 12 ? 'AM' : 'PM';
  return '$hour:$minute $period';
}
