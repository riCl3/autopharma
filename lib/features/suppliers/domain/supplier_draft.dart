import 'package:autopharma/core/database/app_database.dart';
import 'package:autopharma/core/exceptions/app_exception.dart';

/// Form state for creating/editing a supplier (plan S3).
class SupplierDraft {
  final String id;
  final String name;
  final String contactPerson;
  final String phone;
  final String email;
  final String address;
  final String gstin;
  final int? creditLimitCents;
  final int paymentTermsDays;
  final int openingBalanceCents;
  final bool isActive;

  const SupplierDraft({
    this.id = '',
    this.name = '',
    this.contactPerson = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.gstin = '',
    this.creditLimitCents,
    this.paymentTermsDays = 30,
    this.openingBalanceCents = 0,
    this.isActive = true,
  });

  bool get isNew => id.isEmpty;

  factory SupplierDraft.fromSupplier(Supplier supplier) => SupplierDraft(
    id: supplier.id,
    name: supplier.name,
    contactPerson: supplier.contactPerson ?? '',
    phone: supplier.phone ?? '',
    email: supplier.email ?? '',
    address: supplier.address ?? '',
    gstin: supplier.gstin ?? '',
    creditLimitCents: supplier.creditLimitCents,
    paymentTermsDays: supplier.paymentTermsDays,
    openingBalanceCents: supplier.openingBalanceCents,
    isActive: supplier.isActive,
  );

  Supplier toSupplier({
    required String id,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) {
    String? blankToNull(String v) => v.trim().isEmpty ? null : v.trim();
    return Supplier(
      id: id,
      name: name.trim(),
      contactPerson: blankToNull(contactPerson),
      phone: blankToNull(phone),
      email: blankToNull(email),
      address: blankToNull(address),
      gstin: blankToNull(gstin.toUpperCase()),
      creditLimitCents: creditLimitCents,
      paymentTermsDays: paymentTermsDays,
      openingBalanceCents: openingBalanceCents,
      isActive: isActive,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

/// Validates a draft that is about to be saved. Throws
/// [ValidationException] with a user-facing message on the first problem.
void validateSupplierDraft(SupplierDraft draft) {
  if (draft.name.trim().isEmpty) {
    throw ValidationException('Supplier name is required');
  }
  final gstin = draft.gstin.trim().toUpperCase();
  if (gstin.isNotEmpty &&
      !RegExp(
        r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$',
      ).hasMatch(gstin)) {
    throw ValidationException(
      'Enter a valid 15-character GSTIN, or leave it blank',
    );
  }
  final email = draft.email.trim();
  if (email.isNotEmpty && !email.contains('@')) {
    throw ValidationException('Enter a valid email address');
  }
  if ((draft.creditLimitCents ?? 0) < 0) {
    throw ValidationException('Credit limit cannot be negative');
  }
  if (draft.openingBalanceCents < 0) {
    throw ValidationException('Opening balance cannot be negative');
  }
  if (draft.paymentTermsDays < 0) {
    throw ValidationException('Payment terms cannot be negative');
  }
}

/// Payment modes offered in the UI (plan S5).
abstract final class SupplierPaymentModes {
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
