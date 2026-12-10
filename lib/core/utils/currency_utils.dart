import 'package:intl/intl.dart';

/// Currency + number formatting helpers. Keeps locale logic out of widgets.
class CurrencyUtils {
  CurrencyUtils._();

  static final NumberFormat _currency = NumberFormat.simpleCurrency(
    locale: 'en_US',
    name: 'USD',
    decimalDigits: 2,
  );

  static final NumberFormat _plain = NumberFormat('#,##0.##', 'en_US');

  /// Format an amount in minor units (cents) to a display string, e.g. $12.50.
  static String format(int minorUnits) => _currency.format(minorUnits / 100);

  /// Format a decimal amount directly.
  static String formatDecimal(double amount) => _currency.format(amount);

  /// Format a plain number without currency symbol.
  static String formatNumber(num value) => _plain.format(value);
}
