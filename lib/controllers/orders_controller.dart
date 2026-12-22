import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/foundation.dart';

import '../models/order.dart';
import '../repositories/order_repository.dart';
import '../services/auth_service.dart';

/// Holds the signed-in user's orders.
///
/// Subscribes to [OrderRepository.watchOrders] so kitchen updates reach the
/// student in real time. Every Firebase failure is caught and recorded in
/// [lastError] rather than thrown, except [placeOrder], [cancelOrder], and
/// [replaceOrder], which let the caller react to a failed write.
class OrdersController extends ChangeNotifier {
  OrdersController({required this._repository, required this._authService}) {
    _authSubscription = _authService.authStateChanges.listen((_) => _sync());
  }

  final OrderRepository _repository;
  final AuthService _authService;

  /// Assigned in the constructor body, which `final` fields do not allow.
  late final StreamSubscription<User?> _authSubscription;
  StreamSubscription<List<Order>>? _ordersSubscription;
  List<Order> _orders = const [];
  bool _isLoading = false;
  Object? _lastError;

  /// Orders cancelled on this device during the current session.
  /// Keyed by Firestore `docId` (falling back to display `id`) so two orders
  /// sharing a display id can never hide each other.
  final Set<String> _cancelledIds = <String>{};

  static String orderKey(Order order) => order.docId ?? order.id;

  /// Returns the latest live copy of [target] from [orders], if present.
  Order? findOrder(Order target) {
    final targetKey = orderKey(target);
    for (final existing in _orders) {
      if (orderKey(existing) == targetKey) return existing;
    }
    return null;
  }

  List<Order> get orders => List.unmodifiable(_orders);

  bool get isLoading => _isLoading;

  /// Kept for compatibility; sample orders are no longer injected for real
  /// accounts.
  bool get isUsingSamples => false;

  Object? get lastError => _lastError;

  /// All orders currently being worked on by the kitchen, newest first.
  List<Order> get activeOrders => _orders
      .where(
        (order) => order.isActive && !_cancelledIds.contains(orderKey(order)),
      )
      .toList();

  /// The most recent active order, if any.
  Order? get activeOrder {
    final active = activeOrders;
    return active.isEmpty ? null : active.first;
  }

  /// Completed and cancelled orders, newest first.
  List<Order> get history => _orders
      .where(
        (order) => !order.isActive || _cancelledIds.contains(orderKey(order)),
      )
      .toList();

  /// Item order frequencies computed from this student's non-cancelled orders.
  Map<String, int> get personalItemCounts {
    final counts = <String, int>{};
    for (final order in _orders) {
      if (order.status == OrderStatus.cancelled ||
          _cancelledIds.contains(orderKey(order))) {
        continue;
      }
      for (final item in order.items) {
        counts[item.name] = (counts[item.name] ?? 0) + item.quantity;
      }
    }
    return counts;
  }

  /// Saves [order] to Firestore and updates the local list immediately.
  ///
  /// Rethrows whatever the repository throws so the checkout flow can tell the
  /// user that the order was not saved.
  Future<Order> placeOrder(Order order) async {
    final saved = await _repository.createOrder(order);
    _orders = [
      saved,
      ..._orders.where((existing) => existing.docId != saved.docId),
    ];
    _lastError = null;
    notifyListeners();
    if (_ordersSubscription == null) {
      await load();
    }
    return saved;
  }

  /// Cancels an order.
  ///
  /// Persisted orders are marked [OrderStatus.cancelled] in Firestore and
  /// updated locally immediately.
  Future<void> cancelOrder(Order order) async {
    final key = orderKey(order);
    _cancelledIds.add(key);
    if (order.docId == null) {
      notifyListeners();
      return;
    }
    try {
      await _repository.updateStatus(order, OrderStatus.cancelled);
      _orders = [
        for (final existing in _orders)
          if (existing.docId == order.docId)
            existing.copyWith(status: OrderStatus.cancelled)
          else
            existing,
      ];
      notifyListeners();
    } on Object {
      _cancelledIds.remove(key);
      rethrow;
    }
    if (_ordersSubscription == null) {
      await load();
    }
  }

  /// Atomically replaces a `placed` [oldOrder] with [replacement].
  ///
  /// Throws [StateError] if [oldOrder] is already being prepared or completed.
  Future<Order> replaceOrder(Order oldOrder, Order replacement) async {
    if (oldOrder.status != OrderStatus.placed) {
      throw StateError('Only orders in Placed status can be replaced.');
    }
    final saved = await _repository.replaceOrder(oldOrder, replacement);
    final oldKey = orderKey(oldOrder);
    _cancelledIds.remove(oldKey);
    _orders = [
      saved,
      for (final existing in _orders)
        if (orderKey(existing) == oldKey)
          existing.copyWith(status: OrderStatus.cancelled)
        else if (orderKey(existing) != orderKey(saved))
          existing,
    ];
    _lastError = null;
    notifyListeners();
    if (_ordersSubscription == null) {
      await load();
    }
    return saved;
  }

  /// (Re)subscribes to the signed-in user's live order list.
  ///
  /// The stream emits cached orders first, then every server change, so
  /// staff status updates reach the student without a manual refresh.
  void _sync() {
    _ordersSubscription?.cancel();
    _ordersSubscription = null;

    if (_authService.currentUser == null) {
      _orders = const [];
      _lastError = null;
      _isLoading = false;
      _cancelledIds.clear();
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();

    _ordersSubscription = _repository.watchOrders().listen(
      (orders) {
        _orders = orders;
        _lastError = null;
        _isLoading = false;
        notifyListeners();
      },
      onError: (Object error) {
        _lastError = error;
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  /// Reloads the user's orders from Firestore.
  ///
  /// Used by manual refresh and the app's startup path. The live subscription
  /// keeps the list current after this one-shot refresh.
  Future<void> load() async {
    if (_authService.currentUser == null) {
      _orders = const [];
      _lastError = null;
      notifyListeners();
      return;
    }

    if (_isLoading) return;
    _isLoading = true;
    notifyListeners();

    try {
      final remote = await _repository.fetchOrders();
      _orders = remote;
      _lastError = null;
    } on Object catch (error) {
      _lastError = error;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _authSubscription.cancel();
    _ordersSubscription?.cancel();
    super.dispose();
  }
}
