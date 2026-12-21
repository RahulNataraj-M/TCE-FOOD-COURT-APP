# TCE Food Court App — Technical Audit, Architecture, Security, Scalability & Testing Report

**Repository:** `TCE-FOOD-COURT-APP` (`tce_foodcourt_app` v1.0.0+1)  
**Audit Date:** December 9, 2026  
**Stack:** Flutter (Dart `^3.13.2`), Firebase Auth, Cloud Firestore, Google Sign-In, SQLite (`sqflite`), Node.js provisioning scripts  

---

## 1. Executive Summary

The repository provides a **solid functional base** for a three-role campus food-ordering app (**Student**, **Staff**, **Admin**) built on Flutter + Firebase + SQLite caching. Core flows—authentication, live menu browsing with SQLite cache-first sync, cart management, order creation, live order-status tracking, and staff/admin dashboards—are implemented on the client.

However, the application is **not production-ready** due to:
1. **Critical Security Flaws in `firestore.rules`**: Any authenticated user can self-assign `admin` or `staff` privileges on `users/{uid}` and arbitrarily modify their own `orders/{orderId}` (including `total`, `items`, and `status`).
2. **Incomplete / Stubbed Client Flows**: **Payment** is simulated without a gateway, **Replace Order** is hardcoded and only adds an item to the cart, **Feedback & Issue Reporting** are local-only UI stubs, and several **Profile** links are unwired.
3. **Missing Server-Side Backend**: There are **zero Cloud Functions or custom backend APIs**—price calculation, order status validation, email domain enforcement (`@student.tce.edu`), payment verification, push notifications, and popularity counters (`timesOrdered`) either run unverified on the client or do not exist.
4. **Scalability Bottlenecks**: Unbounded real-time Firestore listeners (`watchAllOrders()`, `watchUsers()`, `watchOrders()`) stream entire collections without pagination or date/status limits.

### Verification Scope & Environment Note
- **Static & Config Verification Executed:** `node --test scripts/static-checks.mjs` via `./scripts/test-pipeline.sh --static-only` ran after final edits and **passed 5/5 checks** (JSON config validation, composite index check, Node script syntax checks, asset path integrity, Firestore rules structure, and Dart test file inventory).
- **Flutter Runtime Tests Not Executed Here:** The `flutter` and `dart` CLIs (and Firebase Local Emulator Suite) are **not installed** in the audit environment, so `flutter analyze` and `flutter test` (`test/widget_test.dart`, `test/local_database_test.dart`, `test/data_sync_test.dart`) could not be run locally during this audit. All Dart functional findings below are established by direct source-code inspection.
- **Working Tree Note:** Uncommitted modifications already exist in `lib/controllers/menu_controller.dart`, `lib/controllers/orders_controller.dart`, `lib/repositories/menu_repository.dart`, `lib/repositories/order_repository.dart`, plus untracked `IMPROVEMENTS.md` and `test/data_sync_test.dart`.

---

## 2. Functional Verification

### 2.1 Functionalities Working Correctly (Verified by Code Inspection)

| Area | Implemented Behavior | Key Files |
| :--- | :--- | :--- |
| **Authentication & Registration** | Email/password sign-in, Google Sign-In (popup on web, `google_sign_in` on mobile), and new student account creation (`firstName`, `lastName`, `phoneNumber`, `email`, `password`) writing `users/{uid}` with `role: 'student'`. | [auth_service.dart](lib/services/auth_service.dart), [login_screen.dart](lib/screens/login_screen.dart) |
| **Role-Based Shell Routing** | `AuthGate` listens to `authStateChanges`; `_RoleGate` reads `users/{uid}.role` and routes to `MainShell` (student), `StaffShell` (staff), or `AdminShell` (admin). | [auth_gate.dart](lib/widgets/auth_gate.dart), [app_role.dart](lib/models/app_role.dart) |
| **Menu Browsing & Filtering** | Search by dish name, category chip filtering (`All`, `Breakfast`, `Rice`, `Snacks`, `Drinks` + dynamic Firestore categories), hiding items with `available == false`. | [menu_screen.dart](lib/screens/menu_screen.dart), [menu_repository.dart](lib/repositories/menu_repository.dart) |
| **Cache-First Offline Sync (Menu & Orders)** | Uncommitted patch wires `MenuRepository.watchMenu()` and `OrderRepository.watchOrders()` to emit SQLite cached data first, then live Firestore snapshots, writing snapshots back to `tce_foodcourt.db` (mobile/desktop; disabled on web). | [local_database.dart](lib/services/local_database.dart), [menu_repository.dart](lib/repositories/menu_repository.dart), [order_repository.dart](lib/repositories/order_repository.dart) |
| **Cart Operations** | Add, increment, decrement, remove item, clear cart, subtotal/total computation, and "Order Again" cart population from past orders. | [cart_controller.dart](lib/controllers/cart_controller.dart), [cart_screen.dart](lib/screens/cart_screen.dart) |
| **Order Creation & Confirmation** | Persists order document to Firestore `orders` collection (`displayId`, `total`, `status: 'placed'`, `placedAt`, `userId`, `userEmail`, `items`) and caches locally before showing confirmation. | [payment_screen.dart](lib/screens/payment_screen.dart), [order_confirmation_screen.dart](lib/screens/order_confirmation_screen.dart) |
| **Real-Time Order Tracking & Cancellation** | Student `OrdersScreen` subscribes via `OrdersController.watchOrders()` and updates the 4-step status timeline (`Placed` → `Preparing` → `Ready` → `Completed`). `CancelOrderScreen` updates Firestore status to `cancelled`. | [orders_screen.dart](lib/screens/orders_screen.dart), [cancel_order_screen.dart](lib/screens/cancel_order_screen.dart), [order_detail_screen.dart](lib/screens/order_detail_screen.dart) |
| **Staff Incoming Order Queue** | Live `watchAllOrders()` stream, active count badge, one-tap status progression (`Start Preparing` → `Mark Ready` → `Complete` / `Cancel`), and collapsible completed/cancelled history (top 20). | [staff_orders_screen.dart](lib/screens/staff/staff_orders_screen.dart) |
| **Admin Menu & User Management** | Live `watchAllMenu()`, availability switch toggle, add/edit/delete menu items, live `watchUsers()`, user search, and role switching (`Student` / `Food Court Staff` / `Administrator`). | [admin_menu_screen.dart](lib/screens/admin/admin_menu_screen.dart), [admin_menu_edit_screen.dart](lib/screens/admin/admin_menu_edit_screen.dart), [admin_users_screen.dart](lib/screens/admin/admin_users_screen.dart) |

---

### 2.2 Functionalities NOT Working Correctly (Bugs & Broken Flows)

1. **Order Replacement Flow is a Non-Functional Stub (`lib/screens/replace_order_screen.dart`)**
   - `currentItem` is hardcoded to `Chicken Rice` at `₹80` (lines 11–17) instead of reading the user's `activeOrder`.
   - `replacements` is hardcoded to 3 static items (`Veg Rice`, `Chicken Noodles`, `Veg Noodles`, lines 21–43) instead of reading live `MenuController.items`.
   - Clicking **Replace** (lines 253–264) only calls `CartController.instance.add(item)` and pushes `CartScreen`. It does **not** replace/cancel the active order, nor does it handle price difference refunds or extra charges.

2. **Payment Processing is Simulated (`lib/screens/payment_screen.dart`)**
   - Selecting `UPI`, `Credit / Debit Card`, or `Net Banking` only updates a local enum `_selected` (lines 19, 114–133).
   - `_pay()` (lines 27–69) performs **no payment gateway transaction**, collects no UPI ID/card/bank details, and stores no `paymentMethod`, `paymentStatus`, or `transactionId` on the `Order`. Tapping `Pay ₹...` immediately records the order as placed.

3. **Feedback & Problem Reporting Do Not Persist Data (`lib/screens/contact_screen.dart`)**
   - `_submit()` (lines 22–24) only sets `_submitted = true` in widget state; the rating and comment are discarded.
   - `TextField` in `_FeedbackCard` (lines 226–257) has no `onChanged` callback, so `controller.text.trim().isEmpty` (line 264) does not re-evaluate when typing unless the user taps a star rating.
   - `_ProblemCategories` (lines 315–322) only shows a `SnackBar('Reporting: $label')` without creating a support ticket or linking an order.
   - Contact phone numbers are US dummy placeholders (`+1 (555) 123-4567` and `+1 (555) 987-6543`, lines 78 & 83) and tapping the call icon does not launch a dialer (`tel:` URI).

4. **Dead & Misrouted Buttons on Profile Screen (`lib/screens/profile_screen.dart`)**
   - **Header Cart Icon** (lines 81–87) pushes `MenuScreen()` instead of `CartScreen()`.
   - **Frequent Items** list tile (lines 182–185) has no `onTap` handler (unresponsive).
   - **Feedback** list tile (lines 197–200) has no `onTap` handler (does not navigate to `ContactScreen`).

5. **Stale Cart Badge on Menu Screen (`lib/screens/menu_screen.dart`)**
   - In `_MenuHeader` (line 208), `CartBadge(count: cart.itemCount)` is **not** wrapped in a `ListenableBuilder` (unlike `HomeScreen` and `ProfileScreen`). Adding/removing items on `MenuScreen` updates the bottom floating cart bar, but the top-right header badge stays stale until the widget rebuilds from search/filter changes.

6. **Role Gate Flash & Re-authentication Edge Case (`lib/widgets/auth_gate.dart`)**
   - While `_roleFuture` resolves (`!snapshot.hasData`, line 61), `_RoleGate` renders `MainShell()` (student UI). Staff and Admin users briefly flash the student home screen on startup and trigger student data streams before swapping shells.
   - `_RoleGate` has no `Key(user.uid)` and caches `_roleFuture ??= ...` in `didChangeDependencies()`, risking stale role state if the `User` object changes without unmounting `_RoleGate`.

7. **`timesOrdered` & `rating` Never Update; "Frequent Items" is Global, Not Per-User**
   - Placing an order never increments `timesOrdered` on `menu_items`, and item ratings cannot be submitted by students. Both `HomeScreen` ("Most Ordered") and `ProfileScreen` ("Frequent Items") display static numbers from `scripts/seed-menu.js` or `MenuCatalog`.

8. **Cart & Order Integrity Bugs**
   - **Cart Keyed by `name` Only (`lib/controllers/cart_controller.dart`, lines 21, 34, 44):** Items are matched by `item.name` rather than `docId`, and `available` is never re-checked at checkout.
   - **"Order Again" Uses Stale Historical Prices (`cart_controller.dart`, lines 54–71):** `addOrder(order)` builds a synthetic `MenuItem` using `item.unitPrice` from the old order (`docId: null`, `imageAsset: ''`) instead of looking up the current price and availability from `MenuController`.
   - **Colliding Display IDs (`lib/models/order.dart`, lines 92–96):** `generateDisplayId()` computes `1000 + (DateTime.now().millisecondsSinceEpoch % 9000)`—only 9,000 possible IDs, wrapping every 9 seconds.
   - **Fake Sample Orders Shown to Signed-In Students (`lib/controllers/orders_controller.dart`, lines 46–67):** When a real student has 0 orders, `OrdersScreen` and `CancelOrderScreen` display hardcoded `SampleOrders` (`#TCE1024`), which looks like a real active order.
   - **Single Active Order Assumption (`orders_controller.dart`, line 46–54):** `activeOrder` returns only the first active order; a student placing 2 concurrent orders cannot see or cancel the second one until the first closes.
   - **Redundant `load()` After Mutations (`orders_controller.dart`, lines 75, 100):** `placeOrder()` and `cancelOrder()` call `await load()` despite an active `watchOrders()` listener, and `load()` early-returns if `_isLoading` is already `true`.

9. **SQLite & Stream Error-Handling Bugs**
   - **Lost `docId` in SQLite Menu Cache (`lib/services/local_database.dart`, lines 67–76, 224–235):** `menu_items` table uses `name TEXT PRIMARY KEY` and omits `docId`, so cached `MenuItem` objects return with `docId: null`.
   - **Lost `userId` & `userEmail` in SQLite Order Cache (`local_database.dart`, lines 256–287):** `_orderFromRow` omits `userId` and `userEmail` (column not stored in SQLite `orders` table).
   - **Permanent Stream Termination on Error (`menu_repository.dart:90–93`, `order_repository.dart:113–116`):** Both `watchMenu()` and `watchOrders()` close their `StreamController` on any Firestore stream error when offline or on transient failures, permanently halting real-time updates until app restart or auth change.
   - **Empty Live Menu Falls Back to Hardcoded Catalog (`menu_controller.dart:71–73`):** If an admin intentionally disables/deletes all items (`items.isEmpty`), the student app reverts to `MenuCatalog.items` instead of showing an empty/closed menu state.

10. **Admin & Staff Bugs**
    - **Category Dropdown Crash (`lib/screens/admin/admin_menu_edit_screen.dart`, lines 39, 153–160):** If an item in Firestore has a category not in `MenuCatalog.categories`, `DropdownButtonFormField(initialValue: _category)` will throw a Flutter assertion error (`There should be exactly one item with [DropdownButton]'s value`).
    - **Raw Exception Leak (`staff_orders_screen.dart:464`, `admin_menu_screen.dart:174`, `admin_users_screen.dart:140`):** Admin and Staff screens render `'$_error'` directly instead of using `FirebaseErrors.describe(error)`.
    - **Admin Self-Demotion & Missing Phone Display (`admin_users_screen.dart`):** `UserProfile` omits `phoneNumber`, and an admin can demote their own account without confirmation.
    - **Hardcoded Greeting (`home_screen.dart:126`):** Displays `"Good evening 👋"` regardless of local time.

11. **Documentation Drift (`README.md`)**
    - `README.md` (lines 27–33) states *"The menu is readable by everyone"* and *"Orders are stored at `users/{uid}/orders/{orderId}`"*. In the actual implementation, `firestore.rules` requires `request.auth != null` to read `menu_items`, and orders are stored in the top-level `orders/{orderId}` collection.

---

### 2.3 Missing / Yet-to-Be-Added Functionalities

| Priority | Missing Functionality | Description |
| :--- | :--- | :--- |
| **P0** | **Real Payment Gateway & Verification** | Razorpay / Cashfree / UPI SDK integration, server-side payment signature verification, webhook reconciliation, and `paymentStatus` / `transactionId` fields on `Order`. |
| **P0** | **Server-Side Order Validation & Token Counter** | Backend price lookup from `menu_items`, availability checks, atomic sequential daily token numbers (e.g., `#TCE-20261209-001`), and state-machine enforcement for order transitions. |
| **P0** | **Order Pickup Verification (QR / OTP)** | Unique pickup QR code or 4-digit PIN per ready order so staff can verify handoff at the counter before marking `Completed`. |
| **P1** | **Push Notifications (FCM)** | Firebase Cloud Messaging triggers when an order transitions to `Preparing`, `Ready`, or `Cancelled`. |
| **P1** | **Real Order Replacement & Refund Ledger** | Cancel/modify active order atomically (only while status is `placed`), adjust payment/refund delta, and track refund status. |
| **P1** | **Feedback & Issue Ticket Persistence** | Firestore `feedback` / `support_tickets` collections + repository + Admin/Staff resolution UI, plus working `tel:` launch for real food court numbers. |
| **P1** | **Media Upload in Admin Menu** | `image_picker` + Firebase Storage upload in `AdminMenuEditScreen` (replacing local asset-path strings so new menu items don't require an app rebuild). |
| **P1** | **Multi-Active-Order & Order Search/Filter** | Display all active orders on `OrdersScreen` / `CancelOrderScreen`; add status tabs, search, and date filters on `StaffOrdersScreen`. |
| **P2** | **Dynamic Item Popularity & Ratings** | Server-side increment of `timesOrdered` on order completion, per-user frequent-items computation from past orders, and post-order dish rating updates. |
| **P2** | **Account Management & Operating Hours** | Password reset ("Forgot Password"), email verification enforcement, profile editing (`firstName`, `lastName`, `phoneNumber`), food court open/closed schedule, and item stock limits. |
| **P2** | **Admin Analytics Dashboard** | Daily/weekly revenue, top-selling dishes, cancellation rate, and peak-hour metrics. |

---

## 3. System Architecture & API Verification

### 3.1 Current Client Architecture

```mermaid
flowchart TD
    UI["Screens & Shells (Student / Staff / Admin)"] --> Scope["AppScope (InheritedWidget) & CartController (Singleton)"]
    Scope --> Ctrls["Controllers: MenuController, OrdersController"]
    Ctrls --> Repos["Repositories: MenuRepository, OrderRepository, UserRepository"]
    UI -.->|"Direct subscription (bypasses controllers)"| Repos
    Repos --> Auth["FirebaseAuthService (FirebaseAuth + GoogleSignIn)"]
    Repos --> FS["Cloud Firestore SDK"]
    Repos --> SQLite["LocalDatabase (sqflite / tce_foodcourt.db)"]
```

### 3.2 Architecture Findings
- **Strengths:** Clean dependency injection via `AppServices` (`lib/services/app_scope.dart`) makes the student UI testable with `MockAuthService` and `FakeFirebaseFirestore`. `MenuRepository` and `OrderRepository` share a consistent cache-first `StreamController` pattern.
- **Inconsistencies & Tech Debt:**
  - `CartController` (`lib/controllers/cart_controller.dart`) is a global singleton (`CartController.instance`) instead of being scoped inside `AppServices`, requiring manual `CartController.instance.clear()` in tests and missing cart clearing on `StaffProfileScreen` / `AdminProfileScreen` sign-out.
  - `FirestoreService` (`lib/services/firestore_service.dart`) is **unused dead code**.
  - **Bypassed Controller Layer:** `AdminMenuScreen`, `AdminUsersScreen`, and `StaffOrdersScreen` manage raw `StreamSubscription`s inside `State` directly against repositories rather than via controllers.
  - **UI Duplication:** `MainShell`, `StaffShell`, and `AdminShell` duplicate bottom-navigation + `IndexedStack` + `PopScope` scaffolding; `AdminProfileScreen` and `StaffProfileScreen` duplicate profile card & sign-out logic.

### 3.3 API & Data Contract Verification

There is **no custom REST/GraphQL API server**. The client communicates directly with Firebase SDKs, and Node scripts use Firebase REST / Admin SDKs:

| Collection / Interface | Schema / Contract | Indexes & Queries | Verification Notes |
| :--- | :--- | :--- | :--- |
| **`menu_items/{itemId}`** | `name`, `description`, `price` (int), `imageAsset`, `category`, `rating` (double), `timesOrdered` (int), `available` (bool) | `orderBy('name')` (automatic single-field index) | Validated. Missing `stock` / `updatedAt` fields. |
| **`users/{uid}`** | `email`, `firstName`, `lastName`, `phoneNumber`, `role` (`student` \| `staff` \| `admin`) | Point `doc(uid)` reads; full collection read by Admin | `UserProfile.fromMap` ignores `phoneNumber`. |
| **`orders/{orderId}`** | `displayId`, `total` (int), `status` (`placed` \| `preparing` \| `ready` \| `completed` \| `cancelled`), `placedAt` (Timestamp), `userId`, `userEmail`, `items: [{name, quantity, unitPrice}]` | Composite index `(userId ASC, placedAt DESC)` in `firestore.indexes.json` matches student query; `orderBy('placedAt', descending: true)` used by staff. | No `paymentMethod`, `paymentStatus`, `transactionId`, or `updatedAt`. |
| **Provisioning CLI (`scripts/`)** | `seed-users.js` (Admin SDK or Identity Toolkit REST + Firestore PATCH); `seed-menu.js` (Identity Toolkit sign-in + Firestore POST) | N/A | Both pass `node --check`. `seed-users.js` REST fallback relies on the insecure user-write rule in `firestore.rules`. |

---

## 4. Backend Services Completeness Assessment

**Verdict: Backend services are NOT fully implemented ("partially returned" as client-side BaaS only).**

| Backend Capability | Status | Evidence |
| :--- | :--- | :--- |
| **Authentication Provider** | Partial | Firebase Auth (Email/Password + Google) enabled on client, but `@student.tce.edu` domain restriction is client-only (no Auth Blocking Cloud Function / Identity Platform trigger). |
| **Database & Rules** | Partial | `menu_items`, `users`, `orders` schemas and `firestore.indexes.json` exist, but `firestore.rules` has critical authorization holes (Section 5). |
| **Cloud Functions / Server API** | **Missing** | No `functions/` folder, no `functions` section in `firebase.json`, no callable/HTTP endpoints. |
| **Payment & Refund Service** | **Missing** | Zero server-side payment order creation, signature verification, or refund API. |
| **Storage / Media Service** | **Missing** | `storageBucket` is declared in `lib/firebase_options.dart`, but `firebase_storage` is not in `pubspec.yaml` and no `storage.rules` exist. |
| **Notifications (FCM)** | **Missing** | No `firebase_messaging` package or server triggers for order status updates. |
| **Feedback / Support Backend** | **Missing** | No Firestore collection, rules, or API for feedback and reported issues. |

---

## 5. Security Audit

### Critical & High Severity Findings

1. **CRITICAL — Arbitrary Role Privilege Escalation (`firestore.rules` lines 18–25)**
   ```text
   allow create: if isOwner(userId)
                 && request.resource.data.email == request.auth.token.email;
   allow update: if isOwner(userId)
                 && request.resource.data.email == resource.data.email
                 || isAdmin();
   ```
   - **Exploit:** On `create`, `role` is unchecked—any new user can register with `role: "admin"`. On `update`, any authenticated student can update their own `users/{uid}` document (keeping `email` unchanged) and set `role: "admin"` or `role: "staff"`. This grants full access to edit/delete the menu, promote/demote any user, and read/modify every order in the system.
   - **Remediation:** Enforce `request.resource.data.role == 'student'` on `create`, and on `update` by `isOwner(userId)` forbid changes to `role` (e.g., `request.resource.data.diff(resource.data).affectedKeys().hasOnly(['firstName', 'lastName', 'phoneNumber'])`). Better yet, store roles in Firebase Auth **Custom Claims** via Admin SDK / Cloud Functions.

2. **CRITICAL — Client-Trusted Order Pricing & Arbitrary Order Mutation (`firestore.rules` lines 30–43)**
   ```text
   allow create: if request.resource.data.userId == request.auth.uid
                 && request.resource.data.total is number
                 && request.resource.data.total > 0
                 && request.resource.data.items is list
                 && request.resource.data.items.size() > 0;
   allow update: if isStaff()
                 || isAdmin()
                 || resource.data.userId == request.auth.uid;
   ```
   - **Exploit 1 (`create`):** A student can submit an order with `total: 1` for ₹500 of items, or set `status: 'ready'` / `'completed'` on creation.
   - **Exploit 2 (`update`):** `resource.data.userId == request.auth.uid` lets the student update **any field** of their order—changing `status` to `'ready'`/`'completed'`, reducing `total`, modifying `items`, or reassigning `userId`!
   - **Remediation:** Move order creation to a **Cloud Function** that reads authoritative prices/availability from `menu_items`, verifies payment, and writes the order with `status: 'placed'`. In `firestore.rules`, disallow direct client order creation (or strictly validate `status == 'placed'`), and restrict student `update` to `status == 'cancelled'` **only when** `resource.data.status == 'placed'` and no other fields change (`affectedKeys().hasOnly(['status'])`).

3. **HIGH — Client-Only Domain Restriction (`@student.tce.edu`)**
   - `AuthService.isAllowedEmail` (`lib/services/auth_service.dart:76–81`) only runs in Dart. Using the public Firebase Web API key, any external attacker can call Firebase Auth REST endpoints with a `@gmail.com` address and gain authenticated access to `menu_items` and `orders`.
   - **Remediation:** Add a Firebase Auth `beforeUserCreated` / `beforeUserSignedIn` blocking function (or enforce `request.auth.token.email.matches('.*@student\\.tce\\.edu$')` in `firestore.rules` for student operations).

4. **HIGH — Unverified Payment Flow**
   - Orders are persisted directly from the client with no payment proof or gateway verification.

### Medium & Low Severity Findings

5. **MEDIUM — Excessive User PII Exposure to Staff (`firestore.rules` line 19)**
   - `allow read: if isOwner(userId) || isStaff() || isAdmin();` exposes all student `users/{uid}` documents (emails, names, phone numbers) to any staff account, even though `StaffOrdersScreen` never queries `users`. Restrict `users` collection reads to `isOwner(userId) || isAdmin()`.
6. **MEDIUM — Raw Error Strings Exposed in Staff & Admin UI**
   - `StaffOrdersScreen`, `AdminMenuScreen`, and `AdminUsersScreen` render `'$error'` directly instead of `FirebaseErrors.describe(error)`.
7. **LOW — Release Signing & Missing App Check (`android/app/build.gradle.kts` lines 22, 39)**
   - Uses `applicationId = "com.example.tce_foodcourt_app"` and debug signing key in `buildTypes.release`. Firebase App Check is not configured.
8. **INFO — Tracked Config Check**
   - Confirmed via `git ls-files` that `lib/firebase_options.dart` and `android/app/google-services.json` are properly gitignored and not committed to git history.

---

## 6. Scalability Audit

| Risk Area | Current Behavior | Impact at Campus Scale (2,000–5,000+ Students) | Recommended Fix |
| :--- | :--- | :--- | :--- |
| **Staff Order Stream (`OrderRepository.watchAllOrders`)** | Streams the **entire `orders` collection** across all time (`orderBy('placedAt', descending: true)` with no `.where()` or `.limit()`). | Every new order triggers re-reading/transferring all historical orders to every open staff tablet → quadratic read costs (`O(N²)`) and UI lag. | Stream only active orders (`where('status', whereIn: ['placed', 'preparing', 'ready'])`) plus a paginated/date-bounded query (e.g., today's orders `.limit(50)`). |
| **Admin Users Stream (`UserRepository.watchUsers`)** | Streams **every `users` document** and sorts in Dart memory. | With 5,000 students, every registration/update sends 5,000 docs to open admin dashboards. | Paginate with `orderBy('email').limit(50)` + `startAfterDocument`, or server-side search. |
| **Student Order History (`OrderRepository.watchOrders`)** | Streams all orders ever placed by `uid` without `.limit()`. | Long-term students accumulate hundreds of order docs synced on every app launch. | Split active orders stream from paginated order history (`limit(20)`). |
| **Firestore Rules `get()` Amplification** | `isStaff()` and `isAdmin()` perform a `get(/databases/.../users/$(request.auth.uid))` per rule evaluation. | Adds 1 extra Firestore document read per protected request and counts toward rule evaluation limits. | Encode `role` in Firebase Auth Custom Claims (`request.auth.token.role`). |
| **Order Display ID Collisions (`Order.generateDisplayId`)** | `1000 + (millisecondsSinceEpoch % 9000)` has only 9,000 values. | High collision rate during lunch rush across concurrent students. | Use atomic Firestore counter / Cloud Function daily sequence or a short hash/UUID suffix. |
| **SQLite Full-Table Replace (`LocalDatabase.cacheMenu` / `cacheOrders`)** | Deletes all rows and re-inserts every item/order on every snapshot emission. | Unnecessary disk I/O on frequent live updates. | Diff or upsert changed rows; move `available == true` filter into Firestore query. |
| **Eager List Rendering in UI** | `MenuScreen`, `OrdersScreen`, `StaffOrdersScreen`, `AdminUsersScreen` build `ListView(children: [for (...) ...])`. | Builds all offscreen widgets upfront; frame drops on large lists. | Migrate to `ListView.builder` / `SliverList`. |

---

## 7. Testing Pipeline Created

A multi-stage automated testing pipeline has been added to the repository:

### 7.1 Pipeline Components
1. **[scripts/static-checks.mjs](scripts/static-checks.mjs)** — Zero-dependency Node (`node:test`) verification suite validating:
   - JSON schema/syntax of `.firebaserc`, `firebase.json`, `firestore.indexes.json` (including the `orders` `(userId, placedAt)` composite index), and `package.json`.
   - Node syntax (`node --check`) for `scripts/seed-menu.js` and `scripts/seed-users.js`.
   - Existence on disk of every non-comment `assets/...` literal referenced across `lib/` and `scripts/seed-menu.js`.
   - Structural presence of `rules_version = '2'` and `menu_items`, `users`, `orders` rules in `firestore.rules`.
   - Presence and entry points (`main()`) of all Dart test suites in `test/`.
2. **[scripts/test-pipeline.sh](scripts/test-pipeline.sh)** — Unified local & CI test runner:
   - Stage 1: `node --test scripts/static-checks.mjs`
   - Stage 2: Ensures `lib/firebase_options.dart` exists (generating a temporary CI stub if absent and cleaning it up on exit), then runs `flutter pub get`
   - Stage 3: `flutter analyze`
   - Stage 4: `flutter test --coverage --reporter expanded`
   - Optional (`--with-build`): `flutter build web --release`
   - Supports `--static-only` when running in environments without the Flutter SDK.
3. **[.github/workflows/ci.yml](.github/workflows/ci.yml)** — GitHub Actions CI workflow running `static-checks` and `flutter-ci` on every push and pull request to `main` (and uploading `coverage/lcov.info`).

### 7.2 Execution Results in Current Environment

| Stage | Command | Result | Notes |
| :--- | :--- | :--- | :--- |
| **Static & Config Pipeline** | `./scripts/test-pipeline.sh --static-only` | **PASS (5/5 tests, 0 failures)** | Executed after creating pipeline files; verified all JSON configs, JS scripts, assets, rules structure, and test files. |
| **Flutter Analyze / Test / Web Build** | `./scripts/test-pipeline.sh --with-build` | **Blocked locally (Exit 127)** | `flutter` CLI is not installed on this machine; configured to run automatically in GitHub Actions CI. |

### 7.3 Recommended Next Additions to the Testing Pipeline
1. **Firestore Security Rules Unit Tests (`@firebase/rules-unit-testing`)** against the Firebase Local Emulator to automatically block privilege-escalation and order-tampering regressions.
2. **Expanded Widget & Unit Tests** covering `AdminMenuScreen`, `AdminMenuEditScreen`, `AdminUsersScreen`, `StaffOrdersScreen` status transitions, `MenuScreen` search/category filters, `OrderDetailScreen`, and `LocalDatabase` schema upgrades.
3. **Integration Tests (`integration_test/`)** targeting Android/Web against Firebase Emulators.

---

## 8. Remediation Status & Remaining Setup

### 8.1 Fixes Applied (Codebase, Rules, Backend Scaffold & Tests)
- **Security Rules (`firestore.rules`):** Locked `users/{userId}` creation to `role == 'student'` and `@student.tce.edu`, blocked self-role escalation on update, removed `isStaff()` PII read access on `users`, locked `orders` creation to `status == 'placed'` and student updates to `placed -> cancelled` only, and added rules for `feedback`, `support_tickets`, and `counters`.
- **Cloud Functions Scaffold (`functions/index.js`, `functions/package.json`, `firebase.json`):** Added `enforceStudentEmailDomain`, `syncUserRoleClaim`, `createVerifiedOrder` (transactional price lookup, atomic daily token, `timesOrdered` increment), and `notifyOrderStatusChange` (FCM push notifications).
- **Student Flows Fixed:**
  - `ReplaceOrderScreen` now loads the real active `placed` order and live menu items, computes price differences, and executes `OrdersController.replaceOrder()`.
  - `ContactScreen` now persists feedback (`feedback` collection) and issue reports (`support_tickets` collection) via `SupportRepository`, enables the submit button dynamically on text input, uses `AppConfig` campus numbers, and copies numbers on tap.
  - `ProfileScreen` header cart routes to `CartScreen`, `Frequent Items` scrolls to the section and computes personal order frequencies, and `Feedback` navigates to `ContactScreen`.
  - `MenuScreen` wraps its header `CartBadge` in `ListenableBuilder`, `HomeScreen` uses dynamic time-of-day greetings and item-specific navigation, `AuthGate` prevents the student-shell flash for Staff/Admin, and `OrdersController` removes fake `SampleOrders` and supports multiple active orders + `pickupCode`.
  - `LocalDatabase` bumped to schema v3 (`docId` on `menu_items`, `userEmail`/`paymentMethod`/`paymentStatus`/`pickupCode` on `orders`).
- **Admin, Staff & Scalability Fixes:**
  - Bounded `watchAllOrders(limit: 100)`, `watchOrders(limit: 50)`, and `watchUsers(limit: 200)` + added `(status, placedAt)` composite index in `firestore.indexes.json`.
  - Added search, status filter chips, `pickupCode` display, and cancel confirmation to `StaffOrdersScreen`.
  - Fixed `AdminMenuEditScreen` custom-category dropdown crash, added image preset picker + preview, prevented admin self-demotion in `AdminUsersScreen`, exposed `phoneNumber`, and replaced raw `$error` leaks with `FirebaseErrors.describe()`.
  - Removed unused `FirestoreService` dead code and expanded `test/widget_test.dart`, `test/local_database_test.dart`, and `scripts/static-checks.mjs`.

### 8.2 Remaining Items (Require New Google Account / Firebase Project)
1. **Create & Link New Firebase Project:** Run `flutterfire configure` (to regenerate `lib/firebase_options.dart`, `android/app/google-services.json`, `.firebaserc`) and enable Email/Password + Google Sign-In in Firebase Console.
2. **Deploy Rules, Indexes & Functions:** Run `firebase deploy --only firestore:rules,firestore:indexes,functions` (requires Blaze plan + Identity Platform enabled for `beforeUserCreated` blocking function).
3. **Provision Staff & Admin Accounts:** Place your new project's service account key at `secrets/serviceAccountKey.json` and run `npm run seed:users` and `npm run seed:menu`.
4. **Live Payment Gateway & FCM App Setup:** Connect Razorpay/Cashfree merchant keys in Cloud Functions and configure `firebase_messaging` + `firebase_storage` in `pubspec.yaml` when ready.
5. **Run Full Flutter Suite:** Run `./scripts/test-pipeline.sh --with-build` in an environment with Flutter SDK installed (or push to GitHub to trigger `.github/workflows/ci.yml`).
