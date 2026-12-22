import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:material_ui/material_ui.dart' hide MenuController;
import 'package:flutter/widgets.dart' as widgets;
import 'package:flutter_test/flutter_test.dart';

import 'package:tce_foodcourt_app/controllers/cart_controller.dart';
import 'package:tce_foodcourt_app/controllers/menu_controller.dart';
import 'package:tce_foodcourt_app/controllers/orders_controller.dart';
import 'package:tce_foodcourt_app/main.dart';
import 'package:tce_foodcourt_app/models/app_role.dart';
import 'package:tce_foodcourt_app/models/menu_item.dart';
import 'package:tce_foodcourt_app/models/order.dart';
import 'package:tce_foodcourt_app/repositories/menu_repository.dart';
import 'package:tce_foodcourt_app/repositories/order_repository.dart';
import 'package:tce_foodcourt_app/repositories/app_settings_repository.dart';
import 'package:tce_foodcourt_app/repositories/support_repository.dart';
import 'package:tce_foodcourt_app/repositories/user_repository.dart';
import 'package:tce_foodcourt_app/screens/cancel_order_screen.dart';
import 'package:tce_foodcourt_app/screens/profile_screen.dart';
import 'package:tce_foodcourt_app/services/app_scope.dart';
import 'package:tce_foodcourt_app/services/auth_service.dart';
import 'package:tce_foodcourt_app/services/firebase_errors.dart';

const _testAdminEmail = 'admin@tce.edu';
const _testAdminPassword = 'password';

/// [AuthService] backed by `firebase_auth_mocks`.
///
/// `MockFirebaseAuth` drives the real `authStateChanges` stream and returns
/// `MockUser` instances, so the widget tree behaves exactly as it does with
/// Firebase Auth without needing a Firebase app or platform channels.
class MockAuthService extends AuthService {
  MockAuthService({MockUser? user})
    : _auth = MockFirebaseAuth(
        mockUser:
            user ??
            MockUser(
              uid: 'test-uid-1',
              email: 'johndoe@student.tce.edu',
              displayName: 'John Doe',
              // Empty so the profile falls back to the bundled avatar and the
              // test does not issue a real image request.
              photoURL: '',
            ),
      );

  final MockFirebaseAuth _auth;

  /// When set, [signInWithGoogle] throws it instead of signing in.
  AuthFailure? failWith;

  /// When set, [currentRole] returns this instead of reading Firestore.
  AppRole? overrideRole;

  @override
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  @override
  User? get currentUser => _auth.currentUser;

  @override
  Future<AppRole> currentRole() async => overrideRole ?? AppRole.student;

  @override
  Future<User> signInWithGoogle() async {
    final failure = failWith;
    if (failure != null) throw failure;
    final result = await _auth.signInWithCredential(null);
    return result.user!;
  }

  @override
  Future<User> signInWithEmailPassword(
    String email,
    String password, {
    AppRole role = AppRole.student,
  }) async {
    final failure = failWith;
    if (failure != null) throw failure;
    final result = await _auth.signInWithCredential(null);
    return result.user!;
  }

  @override
  Future<User> createAccountWithEmailPassword({
    required String firstName,
    required String lastName,
    required String phoneNumber,
    required String email,
    required String password,
  }) async {
    final failure = failWith;
    if (failure != null) throw failure;
    final result = await _auth.signInWithCredential(null);
    return result.user!;
  }

  @override
  Future<void> signOut() => _auth.signOut();
}

/// Services wired to fakes, mirroring [AppServices.production].
({AppServices services, MockAuthService auth}) buildTestServices({
  MockAuthService? authService,
  FakeFirebaseFirestore? firestore,
}) {
  final auth = authService ?? MockAuthService();
  final db = firestore ?? FakeFirebaseFirestore();
  final menuRepository = MenuRepository(firestore: db);
  final orderRepository = OrderRepository(firestore: db, authService: auth);
  final services = AppServices(
    authService: auth,
    settingsRepository: AppSettingsRepository(firestore: db),
    menuRepository: menuRepository,
    orderRepository: orderRepository,
    userRepository: UserRepository(firestore: db),
    supportRepository: SupportRepository(firestore: db, authService: auth),
    menuController: MenuController(
      repository: menuRepository,
      authService: auth,
    ),
    ordersController: OrdersController(
      repository: orderRepository,
      authService: auth,
    ),
  );
  addTearDown(services.dispose);
  return (services: services, auth: auth);
}

void main() {
  setUp(() {
    CartController.instance.clear();
  });

  test('email domains are restricted by role', () {
    expect(AuthService.isAllowedEmail('student@student.tce.edu'), isTrue);
    expect(
      AuthService.isAllowedEmail('admin@tce.edu', role: AppRole.admin),
      isTrue,
    );
    expect(
      AuthService.isAllowedEmail('staff@tce.edu', role: AppRole.staff),
      isTrue,
    );
    expect(
      AuthService.isAllowedEmail('admin@example.com', role: AppRole.admin),
      isFalse,
    );
    expect(
      AuthService.isAllowedEmail('staff@not-tce.edu', role: AppRole.staff),
      isFalse,
    );
    expect(
      AuthService.isAllowedEmail('student@tce.edu', role: AppRole.student),
      isFalse,
    );
  });

  testWidgets('Full ordering flow works end to end', (tester) async {
    final test = buildTestServices();
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));

    // Login screen
    expect(find.text('TCE Food Court'), findsOneWidget);

    // Continue with Google -> Home
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('What are you hungry for?'), findsOneWidget);
    expect(find.text('Most Ordered'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);

    // Go to the menu (Order Food)
    await tester.ensureVisible(find.text('Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order'));
    await tester.pumpAndSettle();

    expect(find.text('Search food...'), findsOneWidget);
    expect(find.text('Chicken Biriyani'), findsOneWidget);

    // Add Chicken Biriyani to cart
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();

    expect(CartController.instance.itemCount, 1);

    // Open cart via the floating bar
    await tester.tap(find.text('View Cart'));
    await tester.pumpAndSettle();

    expect(find.text('Your Cart'), findsOneWidget);
    expect(find.text('Chicken Biriyani'), findsOneWidget);
    expect(find.text('₹150'), findsWidgets);

    // Proceed to payment
    await tester.tap(find.textContaining('Proceed to Payment'));
    await tester.pumpAndSettle();

    expect(find.text('Payment Methods'), findsOneWidget);

    // Complete payment
    await tester.tap(find.text('Pay ₹150'));
    await tester.pumpAndSettle();

    expect(find.text('Payment Successful'), findsOneWidget);
    // The order number now comes from Firestore instead of being hardcoded.
    expect(find.textContaining('#TCE'), findsWidgets);

    // Cart should be cleared after successful payment
    expect(CartController.instance.itemCount, 0);

    // View Order -> Orders tab
    await tester.tap(find.text('View Order'));
    await tester.pumpAndSettle();

    expect(find.text('My Orders'), findsOneWidget);
    expect(find.text('Active Order'), findsOneWidget);
  });

  test('Cart item totals are computed correctly', () {
    const item = MenuItem(
      name: 'Test',
      description: '',
      price: 100,
      imageAsset: '',
      category: '',
    );
    final cartItem = CartItem(item: item, quantity: 3);
    expect(cartItem.total, 300);
  });

  testWidgets('The placed order is stored in Firestore', (tester) async {
    final firestore = FakeFirebaseFirestore();
    final test = buildTestServices(firestore: firestore);

    await tester.pumpWidget(TceFoodCourtApp(services: test.services));

    // Sign in, add an item and check out.
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Proceed to Payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay ₹150'));
    await tester.pumpAndSettle();

    final orders = await firestore.collection('orders').get();

    expect(orders.docs, hasLength(1));
    final data = orders.docs.single.data();
    expect(data['total'], 150);
    expect(data['status'], 'placed');
    expect(data['displayId'], startsWith('#TCE'));
    expect(data['userId'], 'test-uid-1');
  });

  testWidgets(
    'Menu falls back to the bundled catalog when Firestore is empty',
    (tester) async {
      final test = buildTestServices();
      await tester.pumpWidget(TceFoodCourtApp(services: test.services));
      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.text('Chicken Biriyani'), findsWidgets);
      expect(test.services.menuController.isUsingLocalCatalog, isTrue);
    },
  );

  testWidgets('Menu is read from Firestore when documents exist', (
    tester,
  ) async {
    final firestore = FakeFirebaseFirestore();
    await firestore.collection('menu_items').add({
      'name': 'Vada',
      'description': 'Crispy lentil fritter',
      'price': 25,
      'imageAsset': 'assets/images/veg_rice_bowl.jpg',
      'category': 'Snacks',
      'rating': 4.4,
      'timesOrdered': 12,
    });

    final test = buildTestServices(firestore: firestore);
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    // The Firestore menu replaced the bundled catalog.
    expect(find.text('Vada'), findsWidgets);
    expect(find.text('Chicken Biriyani'), findsNothing);
    expect(test.services.menuController.isUsingLocalCatalog, isFalse);

    await tester.ensureVisible(find.text('Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order'));
    await tester.pumpAndSettle();

    expect(find.text('Vada'), findsWidgets);
    expect(find.text('Search food...'), findsOneWidget);
  });

  testWidgets('A failed sign-in keeps the user on the login screen', (
    tester,
  ) async {
    final auth = MockAuthService()
      ..failWith = const AuthFailure(
        AuthFailureReason.network,
        'Cannot reach Google right now. Please try again.',
      );
    final test = buildTestServices(authService: auth);

    await tester.pumpWidget(TceFoodCourtApp(services: test.services));
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('TCE Food Court'), findsOneWidget);
    expect(
      find.text('Cannot reach Google right now. Please try again.'),
      findsOneWidget,
    );
    expect(test.auth.currentUser, isNull);
  });

  testWidgets('Email and password sign-in uses the Firebase auth service', (
    tester,
  ) async {
    final test = buildTestServices();
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));

    await tester.enterText(
      find.byType(TextField).at(0),
      'johndoe@student.tce.edu',
    );
    await tester.enterText(find.byType(TextField).at(1), 'password');
    final emailButton = find.text('Sign in with email');
    await tester.ensureVisible(emailButton);
    await tester.tap(emailButton);
    await tester.pumpAndSettle();

    expect(find.text('What are you hungry for?'), findsOneWidget);
    expect(test.auth.currentUser?.email, 'johndoe@student.tce.edu');
  });

  testWidgets('Student sign-up collects details and creates an account', (
    tester,
  ) async {
    final test = buildTestServices();
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));

    final signUp = find.text('New user? Create an account');
    await tester.ensureVisible(signUp);
    await tester.tap(signUp);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'John');
    await tester.enterText(fields.at(1), 'Doe');
    await tester.enterText(fields.at(2), '9876543210');
    await tester.enterText(fields.at(3), 'johndoe@student.tce.edu');
    await tester.enterText(fields.at(4), 'password');
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(find.text('What are you hungry for?'), findsOneWidget);
    expect(test.auth.currentUser?.email, 'johndoe@student.tce.edu');
  });

  testWidgets('Sign out returns to the login screen', (tester) async {
    final test = buildTestServices();
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(find.text('What are you hungry for?'), findsOneWidget);

    // The Profile tab lives in the persistent Home/Profile bottom navigation,
    // so walk through a real checkout and switch tabs afterwards.
    await tester.ensureVisible(find.text('Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Proceed to Payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay ₹150'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Order'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    // The profile is rendered from the Firebase user, not hardcoded text.
    expect(find.text('John Doe'), findsOneWidget);
    expect(find.text('johndoe@student.tce.edu'), findsOneWidget);

    // The logout button is the last, lazily built item of the profile list.
    await tester.scrollUntilVisible(
      find.text('Log Out'),
      300,
      scrollable: find.descendant(
        of: find.byType(ProfileScreen),
        matching: find.byType(widgets.Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log Out'));
    await tester.pumpAndSettle();

    expect(find.text('TCE Food Court'), findsOneWidget);
    expect(test.auth.currentUser, isNull);
  });

  testWidgets('Cancelling an active order removes it from the orders screen', (
    tester,
  ) async {
    final test = buildTestServices();
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    // Place an order so there is a persisted active order to cancel.
    await tester.ensureVisible(find.text('Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Cart'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Proceed to Payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay ₹150'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Order'));
    await tester.pumpAndSettle();

    expect(find.text('Active Order'), findsOneWidget);
    expect(find.text('No active order right now.'), findsNothing);
    expect(test.services.ordersController.activeOrder, isNotNull);

    // Open the cancel screen and confirm the cancellation.
    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel Order'));
    await tester.pumpAndSettle();

    expect(find.byType(CancelOrderScreen), findsOneWidget);
    final confirmCancel = find.descendant(
      of: find.byType(CancelOrderScreen),
      matching: find.widgetWithText(OutlinedButton, 'Cancel Order'),
    );
    await tester.ensureVisible(confirmCancel);
    await tester.pumpAndSettle();
    await tester.tap(confirmCancel);
    await tester.pumpAndSettle();

    // The order is no longer active and the empty state is shown.
    expect(test.services.ordersController.activeOrder, isNull);
    expect(find.text('No active order right now.'), findsOneWidget);

    // The cancelled order now appears in history with the correct status,
    // not as "Completed".
    expect(find.text('Cancelled'), findsWidgets);
    expect(find.text('Completed'), findsNothing);
  });

  test('Order Again replaces the cart with the past order items', () {
    final cart = CartController.instance;
    cart.add(
      const MenuItem(
        name: 'Leftover Item',
        description: '',
        price: 10,
        imageAsset: '',
        category: '',
      ),
    );

    cart.addOrder(
      Order(
        id: '#TCE1',
        total: 210,
        placedAt: DateTime.now(),
        status: OrderStatus.cancelled,
        items: const [
          OrderItem(name: 'Chicken Biriyani', quantity: 2, unitPrice: 100),
          OrderItem(name: 'Lime Juice', quantity: 1, unitPrice: 10),
        ],
      ),
    );

    expect(cart.itemCount, 3);
    expect(cart.items.first.item.name, 'Chicken Biriyani');
    expect(cart.items.first.quantity, 2);
    expect(cart.items.any((c) => c.item.name == 'Leftover Item'), isFalse);
  });

  testWidgets('Staff sign-in opens the incoming orders dashboard', (
    tester,
  ) async {
    final auth = MockAuthService()..overrideRole = AppRole.staff;
    final test = buildTestServices(authService: auth);
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));

    // Switch to the Staff login; the student-only options disappear.
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    expect(find.text('Staff Login'), findsOneWidget);
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('New user? Create an account'), findsNothing);

    await tester.enterText(find.byType(TextField).at(0), 'staff@tce.edu');
    await tester.enterText(find.byType(TextField).at(1), 'password');
    final signIn = find.text('Sign in');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(find.text('Incoming Orders'), findsOneWidget);
    expect(find.text('No active orders'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('Admin sign-in opens the management dashboard', (tester) async {
    final auth = MockAuthService()..overrideRole = AppRole.admin;
    final firestore = FakeFirebaseFirestore();
    final test = buildTestServices(authService: auth, firestore: firestore);
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));

    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Admin Login'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), _testAdminEmail);
    await tester.enterText(find.byType(TextField).at(1), _testAdminPassword);
    final signIn = find.text('Sign in');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    expect(find.text('Manage Menu'), findsOneWidget);
    expect(find.text('Users'), findsOneWidget);

    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    expect(find.text('Admin Profile'), findsOneWidget);
    final editFee = find.byKey(const Key('edit-replacement-fee'));
    await tester.ensureVisible(editFee);
    await tester.pumpAndSettle();
    await tester.tap(editFee);
    await tester.pumpAndSettle();
    final feeField = find.byKey(const Key('replacement-fee-percent'));
    expect(tester.widget<TextField>(feeField).enabled, isTrue);
    await tester.enterText(feeField, '7.5');
    expect(tester.widget<TextField>(feeField).controller!.text, '7.5');
    await tester.tap(find.byKey(const Key('save-replacement-fee')));
    await tester.pumpAndSettle();

    expect(find.text('Replacement fee updated to 7.5%.'), findsOneWidget);
    final settings = await firestore
        .collection('app_settings')
        .doc('general')
        .get();
    expect(settings.data()?['replacementFeePercent'], 7.5);
  });

  testWidgets('Unavailable menu items are hidden from students', (
    tester,
  ) async {
    final firestore = FakeFirebaseFirestore();
    await firestore.collection('menu_items').add({
      'name': 'Vada',
      'description': 'Crispy lentil fritter',
      'price': 25,
      'imageAsset': 'assets/images/veg_rice_bowl.jpg',
      'category': 'Snacks',
      'rating': 4.4,
      'timesOrdered': 12,
      'available': true,
    });
    await firestore.collection('menu_items').add({
      'name': 'Sold Out Dosa',
      'description': 'Unavailable today',
      'price': 70,
      'imageAsset': 'assets/images.jpeg',
      'category': 'Breakfast',
      'available': false,
    });

    final test = buildTestServices(firestore: firestore);
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));
    await tester.ensureVisible(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Vada'), findsWidgets);
    expect(find.text('Sold Out Dosa'), findsNothing);
  });

  testWidgets(
    'Replacing an order line charges its fee and asks for payment method',
    (tester) async {
      final firestore = FakeFirebaseFirestore();
      final test = buildTestServices(firestore: firestore);
      await tester.pumpWidget(TceFoodCourtApp(services: test.services));
      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      // Place an initial order.
      await tester.ensureVisible(find.text('Order'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Order'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Cart'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Proceed to Payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay ₹150'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Order'));
      await tester.pumpAndSettle();

      // Replace the active order.
      await tester.tap(find.widgetWithText(FilledButton, 'Replace Order'));
      await tester.pumpAndSettle();

      expect(find.text('Replace Order'), findsWidgets);
      await tester.tap(find.text('Chicken Biriyani × 1').last);
      await tester.pumpAndSettle();
      final replaceScrollView = find.byType(widgets.Scrollable).last;
      final chickenRice = find.text('Chicken Rice').last;
      await tester.scrollUntilVisible(
        chickenRice,
        200,
        scrollable: replaceScrollView,
      );
      final chickenRiceCard = find
          .ancestor(of: chickenRice, matching: find.byType(Container))
          .first;
      await tester.tap(
        find
            .descendant(
              of: chickenRiceCard,
              matching: find.widgetWithText(FilledButton, 'Select'),
            )
            .first,
      );
      await tester.pumpAndSettle();

      final replaceButton = find.widgetWithText(
        FilledButton,
        'Replace item • Pay ₹6',
      );
      await tester.scrollUntilVisible(
        find.text('CHOOSE PAYMENT METHOD AGAIN'),
        200,
        scrollable: replaceScrollView,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(replaceButton).onPressed, isNull);
      await tester.scrollUntilVisible(
        find.text('UPI'),
        200,
        scrollable: replaceScrollView,
      );
      await tester.tap(find.text('UPI'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        replaceButton,
        200,
        scrollable: replaceScrollView,
      );
      await tester.tap(replaceButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm • ₹6'));
      await tester.pumpAndSettle();

      expect(find.text('Replacement Saved'), findsOneWidget);
      final orders = await firestore.collection('orders').get();
      expect(orders.docs, hasLength(2));
      expect(
        orders.docs.where((d) => d.data()['status'] == 'cancelled'),
        hasLength(1),
      );
      expect(
        orders.docs.where((d) => d.data()['status'] == 'placed'),
        hasLength(1),
      );
      final replacementOrder = orders.docs
          .singleWhere((doc) => doc.data()['status'] == 'placed')
          .data();
      expect(replacementOrder['total'], 126);
      expect(replacementOrder['replacementFee'], 6);
      expect(replacementOrder['paymentMethod'], 'upi');
      expect(replacementOrder['paymentStatus'], 'pending_gateway');
      expect(replacementOrder['items'], [
        {'name': 'Chicken Rice', 'quantity': 1, 'unitPrice': 120},
      ]);
    },
  );

  testWidgets(
    'Contact screen submits feedback and problem reports to Firestore',
    (tester) async {
      final firestore = FakeFirebaseFirestore();
      final test = buildTestServices(firestore: firestore);
      await tester.pumpWidget(TceFoodCourtApp(services: test.services));
      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Contact Us'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contact Us'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).first,
        'Great biriyani and fast service!',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Submit Feedback'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit Feedback'));
      await tester.pumpAndSettle();

      expect(find.text('Thank you!'), findsOneWidget);
      final feedbackDocs = await firestore.collection('feedback').get();
      expect(feedbackDocs.docs, hasLength(1));
      expect(
        feedbackDocs.docs.single.data()['message'],
        'Great biriyani and fast service!',
      );
    },
  );

  testWidgets(
    'Cancel Order from Home shows both active orders and cancels the previous one',
    (tester) async {
      final firestore = FakeFirebaseFirestore();
      final test = buildTestServices(firestore: firestore);
      await tester.pumpWidget(TceFoodCourtApp(services: test.services));
      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      // Seed two active orders (older first, newer second) for the signed-in student.
      final olderRef = await firestore.collection('orders').add({
        'displayId': '#TCE1001',
        'total': 150,
        'status': 'placed',
        'placedAt': DateTime(2026, 12, 22, 12, 0),
        'userId': 'test-uid-1',
        'items': [
          {'name': 'Chicken Biriyani', 'quantity': 1, 'unitPrice': 150},
        ],
      });
      final newerRef = await firestore.collection('orders').add({
        'displayId': '#TCE1002',
        'total': 70,
        'status': 'placed',
        'placedAt': DateTime(2026, 12, 22, 12, 5),
        'userId': 'test-uid-1',
        'items': [
          {'name': 'Dosa', 'quantity': 1, 'unitPrice': 70},
        ],
      });
      await tester.pumpAndSettle();

      // Open Cancel Order directly from Home quick actions.
      await tester.scrollUntilVisible(
        find.text('Cancel Order'),
        200,
        scrollable: find.byType(widgets.Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel Order'));
      await tester.pumpAndSettle();

      expect(find.byType(CancelOrderScreen), findsOneWidget);
      expect(find.text('#TCE1001'), findsOneWidget);
      expect(find.text('#TCE1002'), findsOneWidget);

      // List is newest-first (#TCE1002 at index 0, #TCE1001 at index 1).
      final cancelButtons = find.descendant(
        of: find.byType(CancelOrderScreen),
        matching: find.widgetWithText(OutlinedButton, 'Cancel Order'),
      );
      expect(cancelButtons, findsNWidgets(2));
      await tester.ensureVisible(cancelButtons.at(1));
      await tester.pumpAndSettle();
      await tester.tap(cancelButtons.at(1));
      await tester.pumpAndSettle();

      // Confirm cancellation in the dialog.
      expect(find.text('Cancel #TCE1001?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel Order'));
      await tester.pumpAndSettle();

      // Previous order is cancelled, newer order remains active and visible.
      expect((await olderRef.get()).data()?['status'], 'cancelled');
      expect((await newerRef.get()).data()?['status'], 'placed');
      expect(find.text('#TCE1002'), findsOneWidget);
      expect(test.services.ordersController.activeOrders, hasLength(1));
      expect(test.services.ordersController.activeOrders.single.id, '#TCE1002');
    },
  );

  testWidgets(
    'Replace Order from Home shows both active orders and replaces the previous one',
    (tester) async {
      final firestore = FakeFirebaseFirestore();
      await firestore.collection('app_settings').doc('general').set({
        'replacementFeePercent': 8,
      });
      final test = buildTestServices(firestore: firestore);
      await tester.pumpWidget(TceFoodCourtApp(services: test.services));
      await tester.ensureVisible(find.text('Continue with Google'));
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      final olderRef = await firestore.collection('orders').add({
        'displayId': '#TCE2001',
        'total': 290,
        'status': 'placed',
        'placedAt': DateTime(2026, 12, 22, 12, 0),
        'userId': 'test-uid-1',
        'items': [
          {'name': 'Chicken Biriyani', 'quantity': 1, 'unitPrice': 150},
          {'name': 'Dosa', 'quantity': 2, 'unitPrice': 70},
        ],
      });
      final newerRef = await firestore.collection('orders').add({
        'displayId': '#TCE2002',
        'total': 70,
        'status': 'placed',
        'placedAt': DateTime(2026, 12, 22, 12, 5),
        'userId': 'test-uid-1',
        'items': [
          {'name': 'Dosa', 'quantity': 1, 'unitPrice': 70},
        ],
      });
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Replace Order'),
        200,
        scrollable: find.byType(widgets.Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace Order'));
      await tester.pumpAndSettle();

      // Both active orders are shown; select the previous one (#TCE2001).
      expect(find.text('#TCE2001'), findsOneWidget);
      expect(find.text('#TCE2002'), findsOneWidget);
      await tester.tap(find.text('#TCE2001'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dosa × 2').last);
      await tester.pumpAndSettle();
      expect(find.text('Chicken Rice'), findsNothing);
      final replaceScrollView = find.byType(widgets.Scrollable).last;
      final vegNoodles = find.text('Veg Noodles');
      await tester.scrollUntilVisible(
        vegNoodles,
        200,
        scrollable: replaceScrollView,
      );
      await tester.tap(vegNoodles);
      await tester.pumpAndSettle();
      expect(find.text('Selected'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('CHOOSE PAYMENT METHOD AGAIN'),
        200,
        scrollable: replaceScrollView,
      );
      expect(find.text('CHOOSE PAYMENT METHOD AGAIN'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('UPI'),
        200,
        scrollable: replaceScrollView,
      );
      await tester.tap(find.text('UPI'));
      await tester.pumpAndSettle();
      final replaceButton = find.widgetWithText(
        FilledButton,
        'Replace item • Pay ₹11',
      );
      await tester.scrollUntilVisible(
        replaceButton,
        200,
        scrollable: replaceScrollView,
      );
      await tester.tap(replaceButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm • ₹11'));
      await tester.pumpAndSettle();

      expect(find.text('Replacement Saved'), findsOneWidget);
      expect((await olderRef.get()).data()?['status'], 'cancelled');
      expect((await newerRef.get()).data()?['status'], 'placed');
      final replacement =
          (await firestore
                  .collection('orders')
                  .where('status', isEqualTo: 'placed')
                  .get())
              .docs
              .singleWhere((doc) => doc.id != newerRef.id)
              .data();
      expect(replacement['total'], 301);
      expect(replacement['replacementFee'], 11);
      expect(replacement['items'], [
        {'name': 'Chicken Biriyani', 'quantity': 1, 'unitPrice': 150},
        {'name': 'Veg Noodles', 'quantity': 2, 'unitPrice': 70},
      ]);
    },
  );

  test(
    'FirebaseErrors prioritizes FirebaseAuthException over FirebaseException',
    () {
      expect(
        FirebaseErrors.describe(
          FirebaseAuthException(code: 'network-request-failed'),
        ),
        'Cannot reach the server. Check your connection.',
      );
      expect(
        FirebaseErrors.describe(
          FirebaseAuthException(
            code: 'account-exists-with-different-credential',
          ),
        ),
        'This account is already registered with another sign-in method.',
      );
    },
  );

  testWidgets('Login screen does not overflow on narrow viewports', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1.0;

    final test = buildTestServices();
    await tester.pumpWidget(TceFoodCourtApp(services: test.services));

    for (final width in [156.0, 280.0, 320.0, 390.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'overflow at width $width',
      );
    }
  });
}
