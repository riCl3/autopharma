import 'package:autopharma/core/exceptions/app_exception.dart';

/// Payment modes accepted when recording a customer payment.
abstract final class CustomerPaymentModes {
  static const String cash = 'cash';
  static const String upi = 'upi';
  static const String card = 'card';
  static const String bank = 'bank';
  static const String cheque = 'cheque';

  static const List<String> all = [cash, upi, card, bank, cheque];

  static String label(String mode) => switch (mode) {
    cash => 'Cash',
    upi => 'UPI',
    card => 'Card',
    bank => 'Bank transfer',
    cheque => 'Cheque',
    _ => mode,
  };
}

/// Validates customer form inputs (including optional Indian 15-char GSTIN).
void validateCustomerFields({
  required String name,
  String? gstin,
  String? email,
}) {
  if (name.trim().isEmpty) {
    throw ValidationException('Customer name is required');
  }
  final cleanGstin = gstin?.trim().toUpperCase() ?? '';
  if (cleanGstin.isNotEmpty &&
      !RegExp(
        r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$',
      ).hasMatch(cleanGstin)) {
    throw ValidationException(
      'Enter a valid 15-character GSTIN, or leave it blank',
    );
  }
  final cleanEmail = email?.trim() ?? '';
  if (cleanEmail.isNotEmpty && !cleanEmail.contains('@')) {
    throw ValidationException('Enter a valid email address');
  }
}
