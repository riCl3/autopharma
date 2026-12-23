import 'package:intl/intl.dart';

/// Supported currency configurations.
class CurrencyOption {
  const CurrencyOption({
    required this.code,
    required this.symbol,
    required this.locale,
    required this.label,
  });

  final String code;
  final String symbol;
  final String locale;
  final String label;
}

/// Currency + number formatting helpers. Keeps locale logic out of widgets.
class CurrencyUtils {
  CurrencyUtils._();

  static const List<CurrencyOption> supported = [
    CurrencyOption(
      code: 'INR',
      symbol: '₹',
      locale: 'en_IN',
      label: 'INR (₹) — Indian Rupee',
    ),
    CurrencyOption(
      code: 'USD',
      symbol: r'$',
      locale: 'en_US',
      label: r'USD ($) — US Dollar',
    ),
    CurrencyOption(
      code: 'EUR',
      symbol: '€',
      locale: 'en_IE',
      label: 'EUR (€) — Euro',
    ),
    CurrencyOption(
      code: 'GBP',
      symbol: '£',
      locale: 'en_GB',
      label: 'GBP (£) — British Pound',
    ),
    CurrencyOption(
      code: 'AED',
      symbol: 'AED ',
      locale: 'en_AE',
      label: 'AED — UAE Dirham',
    ),
  ];

  static String _currencyCode = 'INR';
  static NumberFormat _currency = _buildCurrencyFormat('INR');
  static NumberFormat _plain = NumberFormat('#,##0.##', 'en_IN');

  static String get currentCode => _currencyCode;

  static CurrencyOption optionFor(String code) {
    for (final opt in supported) {
      if (opt.code == code) return opt;
    }
    return supported.first;
  }

  static NumberFormat _buildCurrencyFormat(String code) {
    final opt = optionFor(code);
    return NumberFormat.currency(
      locale: opt.locale,
      symbol: opt.symbol,
      decimalDigits: 2,
    );
  }

  /// Updates the active currency formatting across the app.
  static void configure(String currencyCode) {
    final opt = optionFor(currencyCode);
    _currencyCode = opt.code;
    _currency = _buildCurrencyFormat(opt.code);
    _plain = NumberFormat('#,##0.##', opt.locale);
  }

  /// Format an amount in minor units (e.g. paise) to a display string.
  static String format(int minorUnits) => _currency.format(minorUnits / 100);

  /// Format a decimal amount directly.
  static String formatDecimal(double amount) => _currency.format(amount);

  /// Format a plain number without currency symbol.
  static String formatNumber(num value) => _plain.format(value);
}
