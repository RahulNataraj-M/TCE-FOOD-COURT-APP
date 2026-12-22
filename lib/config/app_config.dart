/// App-wide Firebase and campus food court configuration.
///
/// Keeping these values in one place avoids scattering collection names,
/// contact details, and the allowed student domain through the UI code.
class AppConfig {
  AppConfig._();

  static const String allowedEmailDomain = 'student.tce.edu';
  static const String allowedStaffAdminEmailDomain = 'tce.edu';

  /// Optional OAuth client id for Google Sign-In on web.
  ///
  /// Supply it with `--dart-define=GOOGLE_WEB_CLIENT_ID=...`.
  static const String webGoogleClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );

  /// Firestore collection holding the food court menu.
  static const String menuCollection = 'menu_items';

  /// Firestore collection holding the per-user documents.
  static const String usersCollection = 'users';

  /// Top-level collection holding every order across all users.
  ///
  /// Each document carries a `userId` field so students can read their own
  /// orders while staff read the whole queue.
  static const String ordersCollection = 'orders';

  /// Top-level collection storing student feedback submissions.
  static const String feedbackCollection = 'feedback';

  /// Top-level collection storing reported order/app issues.
  static const String supportTicketsCollection = 'support_tickets';

  /// Firestore collection containing application-wide settings.
  static const String settingsCollection = 'app_settings';

  /// Campus food court helpdesk numbers (configurable for deployment).
  static const String foodCourtPhone = '+91 452 248 2240';
  static const String foodCourtAdminPhone = '+91 452 248 2241';
}
