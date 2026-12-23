import 'package:drift/drift.dart';

/// Prescription records (§8): links patient/customer, optional scanned
/// image/PDF, linked sale bill, and pharmacist verification status.
class Prescriptions extends Table {
  TextColumn get id => text()();
  TextColumn get rxNumber => text()();
  TextColumn get customerId => text().nullable()();
  TextColumn get patientName => text()();
  TextColumn get doctorName => text().nullable()();
  DateTimeColumn get rxDate => dateTime().clientDefault(() => DateTime.now())();
  TextColumn get saleId => text().nullable()();
  TextColumn get attachmentPath => text().nullable()();
  TextColumn get notes => text().nullable()();

  BoolColumn get verified => boolean().withDefault(const Constant(false))();
  TextColumn get verifiedBy => text().nullable()();
  DateTimeColumn get verifiedAt => dateTime().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}
