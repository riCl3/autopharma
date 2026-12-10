/// Base exception for the app. Carries a user-facing message.
class AppException implements Exception {
  final String message;
  final dynamic original;

  AppException(this.message, [this.original]);

  @override
  String toString() => 'AppException: $message';
}

/// Thrown when a database operation fails.
class DatabaseException extends AppException {
  DatabaseException(super.message, [super.original]);
}

/// Thrown when business validation fails (e.g. insufficient stock).
class ValidationException extends AppException {
  ValidationException(super.message, [super.original]);
}
