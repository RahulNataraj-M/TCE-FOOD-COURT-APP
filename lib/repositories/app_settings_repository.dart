import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/app_config.dart';

class AppSettingsRepository {
  AppSettingsRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  static const double defaultReplacementFeePercent = 5;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> get _settingsDocument =>
      _firestore.collection(AppConfig.settingsCollection).doc('general');

  Stream<double> watchReplacementFeePercent() {
    return _settingsDocument.snapshots().map((snapshot) {
      if (!snapshot.exists) return defaultReplacementFeePercent;

      final value = snapshot.data()?['replacementFeePercent'];
      if (value is num && value.isFinite && value >= 0 && value <= 100) {
        return value.toDouble();
      }

      throw StateError('The replacement fee setting is invalid.');
    });
  }

  Future<void> setReplacementFeePercent(double percent) async {
    if (!percent.isFinite || percent < 0 || percent > 100) {
      throw ArgumentError.value(
        percent,
        'percent',
        'Must be a number from 0 to 100.',
      );
    }

    await _settingsDocument.set({
      'replacementFeePercent': percent,
    }, SetOptions(merge: true));
  }
}
