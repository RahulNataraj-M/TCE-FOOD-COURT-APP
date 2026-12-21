import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/app_config.dart';
import '../services/auth_service.dart';

/// Persists student feedback and reported issue tickets to Cloud Firestore.
class SupportRepository {
  SupportRepository({this._firestore, this._authService});

  final FirebaseFirestore? _firestore;
  final AuthService? _authService;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  /// Saves a feedback submission in the `feedback` collection.
  Future<void> submitFeedback({
    required int rating,
    required String message,
  }) async {
    final user = _authService?.currentUser;
    if (user == null) {
      throw StateError('Sign in before submitting feedback.');
    }
    final trimmed = message.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Feedback message cannot be empty.');
    }

    await _db.collection(AppConfig.feedbackCollection).add({
      'userId': user.uid,
      if (user.email != null) 'userEmail': user.email,
      'rating': rating.clamp(0, 5),
      'message': trimmed,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Creates an open issue ticket in `support_tickets`.
  Future<void> submitIssue({
    required String category,
    String description = '',
    String? orderDisplayId,
  }) async {
    final user = _authService?.currentUser;
    if (user == null) {
      throw StateError('Sign in before reporting an issue.');
    }

    await _db.collection(AppConfig.supportTicketsCollection).add({
      'userId': user.uid,
      if (user.email != null) 'userEmail': user.email,
      'category': category.trim(),
      'description': description.trim(),
      if (orderDisplayId != null && orderDisplayId.isNotEmpty)
        'orderDisplayId': orderDisplayId,
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
