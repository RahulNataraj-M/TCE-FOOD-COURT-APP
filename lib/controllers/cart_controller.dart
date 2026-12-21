import 'package:flutter/foundation.dart';
import '../models/menu_item.dart';
import '../models/order.dart';

class CartController extends ChangeNotifier {
  CartController._();
  static final CartController instance = CartController._();

  final List<CartItem> _items = [];

  List<CartItem> get items => List.unmodifiable(_items);

  int get itemCount => _items.fold(0, (sum, i) => sum + i.quantity);

  int get subtotal => _items.fold(0, (sum, i) => sum + i.total);

  int get total => subtotal;

  bool _sameItem(MenuItem a, MenuItem b) {
    if (a.docId != null && b.docId != null) {
      return a.docId == b.docId;
    }
    return a.name == b.name;
  }

  void add(MenuItem item, {int quantity = 1}) {
    if (!item.available || quantity <= 0) return;
    final existing = _items.where((c) => _sameItem(c.item, item)).firstOrNull;
    if (existing != null) {
      existing.quantity += quantity;
    } else {
      _items.add(CartItem(item: item, quantity: quantity));
    }
    notifyListeners();
  }

  void increment(MenuItem item) => add(item);

  void decrement(MenuItem item) {
    final existing = _items.where((c) => _sameItem(c.item, item)).firstOrNull;
    if (existing == null) return;
    existing.quantity -= 1;
    if (existing.quantity <= 0) {
      _items.remove(existing);
    }
    notifyListeners();
  }

  void removeItem(MenuItem item) {
    _items.removeWhere((c) => _sameItem(c.item, item));
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }

  /// Replaces the cart with the items from a past [order] ("Order Again").
  ///
  /// When [currentMenu] is provided, each item is matched against the live
  /// menu to use up-to-date prices and skip items that are no longer available.
  /// Returns the names of any skipped items.
  List<String> addOrder(Order order, {List<MenuItem>? currentMenu}) {
    _items.clear();
    final skipped = <String>[];

    for (final orderItem in order.items) {
      if (currentMenu != null && currentMenu.isNotEmpty) {
        final live = currentMenu
            .where((m) => m.name.toLowerCase() == orderItem.name.toLowerCase())
            .firstOrNull;
        if (live == null || !live.available) {
          skipped.add(orderItem.name);
          continue;
        }
        _items.add(CartItem(item: live, quantity: orderItem.quantity));
      } else {
        _items.add(
          CartItem(
            item: MenuItem(
              name: orderItem.name,
              description: '',
              price: orderItem.unitPrice,
              imageAsset: '',
              category: '',
            ),
            quantity: orderItem.quantity,
          ),
        );
      }
    }

    notifyListeners();
    return skipped;
  }
}

extension FirstOrNullExtension<T> on Iterable<T> {
  T? get firstOrNull {
    final it = iterator;
    return it.moveNext() ? it.current : null;
  }
}
