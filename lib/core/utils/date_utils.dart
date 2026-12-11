import 'package:intl/intl.dart';

/// Date formatting helpers. Keeps locale logic out of widgets.
class DateUtils {
  DateUtils._();

  static final _display = DateFormat('MMM d, yyyy');
  static final _full = DateFormat('EEEE, MMM d, yyyy');
  static final _displayTime = DateFormat('MMM d, yyyy • h:mm a');
  static final _short = DateFormat('MMM d');
  static final _iso = DateFormat('yyyy-MM-dd');

  static String fullDay(DateTime date) => _full.format(date);
  static String display(DateTime date) => _display.format(date);
  static String displayTime(DateTime date) => _displayTime.format(date);
  static String short(DateTime date) => _short.format(date);
  static String iso(DateTime date) => _iso.format(date);

  /// Start of day (00:00:00.000).
  static DateTime startOfDay(DateTime date) => DateTime(date.year, date.month, date.day);

  /// True if [a] and [b] are the same calendar day.
  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
