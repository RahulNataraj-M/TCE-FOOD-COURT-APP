import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/app_config.dart';
import '../models/menu_item.dart';
import '../services/local_database.dart';

/// Reads and writes the food court menu in Cloud Firestore, backed by a local
/// SQLite cache.
///
/// The collection lives at `menu_items/{id}` with the fields of
/// [MenuItem.toMap]. `imageAsset` holds an asset path (for example
/// `assets/images/dosa.jpg`) so the existing `Image.asset` based widgets keep
/// working unchanged.
///
/// [fetchMenu] filters out unavailable items (for the student-facing screens);
/// [fetchAllMenu] returns everything including unavailable items (for the admin
/// panel). [createItem], [updateItem] and [deleteItem] are used by the admin
/// panel to manage the menu.
class MenuRepository {
  MenuRepository({this._firestore, this._localDatabase});

  final FirebaseFirestore? _firestore;
  final LocalDatabase? _localDatabase;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _menu =>
      _db.collection(AppConfig.menuCollection);

  /// Loads the menu ordered by name, excluding unavailable items.
  ///
  /// Used by the student-facing screens. Falls back to the cached menu when
  /// the Firestore read fails; throws a [FirebaseException] only when there is
  /// no cache either, so the caller can fall back to the bundled catalog.
  Future<List<MenuItem>> fetchMenu() async {
    try {
      final snapshot = await _menu.orderBy('name').get();
      final items = _availableItems(snapshot);
      if (snapshot.docs.isNotEmpty) {
        await _localDatabase?.cacheMenu(items);
      }
      return items;
    } on Object {
      final cached = await _readAvailableCachedMenu();
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  /// Loads every menu item ordered by name, including unavailable ones.
  ///
  /// Used by the admin panel. Throws a [FirebaseException] if the read fails.
  Future<List<MenuItem>> fetchAllMenu() async {
    final snapshot = await _menu.orderBy('name').get();
    return _allItems(snapshot);
  }

  /// Streams the available menu ordered by name, re-emitting whenever the
  /// `menu_items` collection changes. Used by the student-facing screens so
  /// admin edits show up without a manual refresh.
  ///
  /// The last cached menu is emitted first so a cold start or an offline launch
  /// renders immediately instead of waiting for Firestore. Every successful
  /// snapshot refreshes that cache (including clearing it when an admin marks
  /// all items unavailable), and a stream failure keeps the cached menu instead
  /// of discarding it.
  Stream<List<MenuItem>> watchMenu() {
    return watchMenuState().map((state) => state.items);
  }

  /// Like [watchMenu], but also reports whether Firestore contains any
  /// `menu_items` documents (`hasRemoteDocs`) so callers can distinguish an
  /// unseeded database from a menu where all items are currently unavailable.
  Stream<({List<MenuItem> items, bool hasRemoteDocs})> watchMenuState() {
    late StreamController<({List<MenuItem> items, bool hasRemoteDocs})>
        controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? serverSubscription;
    var cached = const <MenuItem>[];
    var cancelled = false;

    Future<void> start() async {
      cached = await _readAvailableCachedMenu();
      if (cancelled) return;
      if (cached.isNotEmpty) {
        controller.add((items: cached, hasRemoteDocs: true));
      }

      serverSubscription = _menu
          .orderBy('name')
          .snapshots()
          .listen(
            (snapshot) async {
              final items = _availableItems(snapshot);
              final hasRemoteDocs = snapshot.docs.isNotEmpty;
              if (hasRemoteDocs) {
                await _localDatabase?.cacheMenu(items);
              }
              if (!cancelled) {
                controller.add((items: items, hasRemoteDocs: hasRemoteDocs));
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              if (!controller.isClosed && cached.isEmpty) {
                controller.addError(error, stackTrace);
              }
            },
            onDone: () {
              if (!controller.isClosed) controller.close();
            },
          );
    }

    controller =
        StreamController<({List<MenuItem> items, bool hasRemoteDocs})>(
      onListen: () => unawaited(start()),
      onCancel: () {
        cancelled = true;
        serverSubscription?.cancel();
      },
    );

    return controller.stream;
  }

  /// Streams every menu item ordered by name, including unavailable ones.
  /// Used by the admin panel so its list stays in sync in real time.
  Stream<List<MenuItem>> watchAllMenu() {
    return _menu.orderBy('name').snapshots().map(_allItems);
  }

  List<MenuItem> _availableItems(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final items = <MenuItem>[];
    for (final doc in snapshot.docs) {
      final item = MenuItem.fromMap(doc.data(), docId: doc.id);
      if (item.isValid && item.available) items.add(item);
    }
    return items;
  }

  List<MenuItem> _allItems(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final items = <MenuItem>[];
    for (final doc in snapshot.docs) {
      final item = MenuItem.fromMap(doc.data(), docId: doc.id);
      if (item.isValid) items.add(item);
    }
    return items;
  }

  Future<List<MenuItem>> _readAvailableCachedMenu() async {
    final cached = await _localDatabase?.readMenu() ?? const <MenuItem>[];
    return cached.where((item) => item.available).toList();
  }

  /// Creates a new menu item and returns it with its Firestore document id.
  Future<MenuItem> createItem(MenuItem item) async {
    final doc = await _menu.add(item.toMap());
    return item.copyWith(docId: doc.id);
  }

  /// Updates an existing menu item. The item must have a [MenuItem.docId].
  Future<MenuItem> updateItem(MenuItem item) async {
    final docId = item.docId;
    if (docId == null) {
      throw StateError('Cannot update a menu item without a document id.');
    }
    await _menu.doc(docId).update(item.toMap());
    return item;
  }

  /// Deletes a menu item by its Firestore document id.
  Future<void> deleteItem(String docId) async {
    await _menu.doc(docId).delete();
  }
}
