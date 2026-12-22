import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:tce_foodcourt_app/controllers/orders_controller.dart';
import 'package:tce_foodcourt_app/models/app_role.dart';
import 'package:tce_foodcourt_app/models/menu_item.dart';
import 'package:tce_foodcourt_app/models/order.dart';
import 'package:tce_foodcourt_app/repositories/menu_repository.dart';
import 'package:tce_foodcourt_app/repositories/order_repository.dart';
import 'package:tce_foodcourt_app/services/auth_service.dart';
import 'package:tce_foodcourt_app/services/local_database.dart';

/// Minimal [AuthService] that only exposes a signed-in user.
class _FakeAuthService extends AuthService {
  _FakeAuthService(this.user);

  final User? user;

  @override
  Stream<User?> get authStateChanges => Stream<User?>.value(user);

  @override
  User? get currentUser => user;

  @override
  Future<AppRole> currentRole() async => AppRole.student;

  @override
  Future<User> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<User> signInWithEmailPassword(
    String email,
    String password, {
    AppRole role = AppRole.student,
  }) => throw UnimplementedError();

  @override
  Future<User> createAccountWithEmailPassword({
    required String firstName,
    required String lastName,
    required String phoneNumber,
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

Future<void> _waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for the stream to update.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  LocalDatabase openDatabase() =>
      LocalDatabase(factory: databaseFactoryFfi, path: inMemoryDatabasePath);

  test(
    'watchMenu emits the cache first and refreshes it from Firestore',
    () async {
      final db = openDatabase();
      addTearDown(db.close);
      await db.cacheMenu(const [
        MenuItem(
          name: 'Cached Dosa',
          description: 'From the last successful read',
          price: 60,
          imageAsset: 'assets/images.jpeg',
          category: 'Breakfast',
        ),
      ]);

      final firestore = FakeFirebaseFirestore();
      await firestore.collection('menu_items').add({
        'name': 'Remote Vada',
        'description': 'Fresh from Firestore',
        'price': 25,
        'imageAsset': 'assets/images/veg_rice_bowl.jpg',
        'category': 'Snacks',
        'available': true,
      });

      final repository = MenuRepository(
        firestore: firestore,
        localDatabase: db,
      );
      final emissions = <List<MenuItem>>[];
      final subscription = repository.watchMenu().listen(emissions.add);
      addTearDown(subscription.cancel);

      await _waitFor(() => emissions.length >= 2);

      expect(emissions.first.map((item) => item.name), contains('Cached Dosa'));
      expect(emissions.last.map((item) => item.name), contains('Remote Vada'));

      final cached = await db.readMenu();
      expect(cached.map((item) => item.name), contains('Remote Vada'));
    },
  );

  test(
    'watchOrders emits the cache first and caches Firestore snapshots',
    () async {
      final db = openDatabase();
      addTearDown(db.close);

      await db.cacheOrder(
        Order(
          id: '#TCE-CACHED',
          docId: 'cached-order',
          total: 60,
          placedAt: DateTime.parse('2026-01-01T10:00:00Z'),
          items: const [
            OrderItem(name: 'Veg Rice', quantity: 1, unitPrice: 60),
          ],
        ),
        userId: 'uid-1',
      );

      final firestore = FakeFirebaseFirestore();
      await firestore.collection('orders').doc('remote-order').set({
        'displayId': '#TCE-REMOTE',
        'userId': 'uid-1',
        'total': 126,
        'status': 'preparing',
        'replacementFee': 6,
        'placedAt': Timestamp.fromDate(DateTime.parse('2026-01-02T10:00:00Z')),
        'items': [
          {'name': 'Chicken Rice', 'quantity': 1, 'unitPrice': 120},
        ],
      });

      final auth = _FakeAuthService(
        MockUser(uid: 'uid-1', email: 'johndoe@student.tce.edu'),
      );
      final repository = OrderRepository(
        firestore: firestore,
        authService: auth,
        localDatabase: db,
      );
      final emissions = <List<Order>>[];
      final subscription = repository.watchOrders().listen(emissions.add);
      addTearDown(subscription.cancel);

      await _waitFor(() => emissions.length >= 2);

      expect(emissions.first.single.id, '#TCE-CACHED');
      expect(emissions.last.single.id, '#TCE-REMOTE');
      expect(emissions.last.single.replacementFee, 6);

      final cached = await db.readOrders('uid-1');
      expect(cached.single.id, '#TCE-REMOTE');
      expect(cached.single.replacementFee, 6);
    },
  );

  test(
    'OrdersController reflects status updates without calling load()',
    () async {
      final firestore = FakeFirebaseFirestore();
      await firestore.collection('orders').doc('order-1').set({
        'displayId': '#TCE1001',
        'userId': 'uid-1',
        'total': 150,
        'status': 'placed',
        'placedAt': Timestamp.fromDate(DateTime.parse('2026-01-03T10:00:00Z')),
        'items': [
          {'name': 'Chicken Biriyani', 'quantity': 1, 'unitPrice': 150},
        ],
      });

      final auth = _FakeAuthService(
        MockUser(uid: 'uid-1', email: 'johndoe@student.tce.edu'),
      );
      final repository = OrderRepository(
        firestore: firestore,
        authService: auth,
      );
      final controller = OrdersController(
        repository: repository,
        authService: auth,
      );
      addTearDown(controller.dispose);

      await _waitFor(() => controller.orders.isNotEmpty);
      expect(controller.orders.single.status, OrderStatus.placed);

      await repository.updateStatus(
        controller.orders.single,
        OrderStatus.preparing,
      );

      await _waitFor(
        () => controller.orders.single.status == OrderStatus.preparing,
      );
      expect(controller.orders.single.status, OrderStatus.preparing);
    },
  );
}
