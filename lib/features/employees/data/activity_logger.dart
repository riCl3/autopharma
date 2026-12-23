import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/database/app_database.dart';

/// Shared accountability helper used across repositories to append immutable
/// audit rows inside or outside database transactions (§11).
abstract final class ActivityLogger {
  static const _uuid = Uuid();

  static Future<void> record(
    AppDatabase db, {
    Employee? actor,
    String? employeeId,
    String? employeeName,
    String? employeeRole,
    required String action,
    required String entityType,
    String? entityId,
    required String summary,
    String? details,
  }) async {
    final resolvedId = actor?.id ?? employeeId;
    final resolvedName = (actor?.name ?? employeeName)?.trim();
    final resolvedRole = actor?.role ?? employeeRole;

    await db.into(db.activityLogs).insert(
      ActivityLogsCompanion.insert(
        id: _uuid.v4(),
        employeeId: Value(resolvedId),
        employeeName:
            (resolvedName == null || resolvedName.isEmpty) ? 'System' : resolvedName,
        employeeRole: Value(resolvedRole),
        action: action,
        entityType: entityType,
        entityId: Value(entityId),
        summary: summary,
        details: Value(details),
      ),
    );
  }
}
