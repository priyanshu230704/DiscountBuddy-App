/// UK mobile number checks for table bookings.
///
/// Mirrors `restaurants/booking_rules.py` on the backend: a UK mobile is
/// 07 followed by 9 digits (10 digits after the leading 0). Accepts
/// 07123 456789, +44 7123 456789, 0044 7123 456789 and 7123456789.
class UkPhone {
  UkPhone._();

  /// Grey placeholder text shown in the empty phone field.
  static const String hint = 'Enter a valid 10-digit mobile number.';

  static const String error =
      'Enter a valid 10-digit UK mobile number, e.g. 07123 456789.';

  /// Returns the number as "07xxx xxxxxx", or null when it is not a UK mobile.
  static String? normalise(String? raw) {
    if (raw == null) return null;
    var digits = raw.replaceAll(RegExp(r'[\s\-().]'), '');
    if (digits.startsWith('+')) {
      digits = digits.substring(1);
      if (!digits.startsWith('44')) return null;
    }
    if (!RegExp(r'^\d+$').hasMatch(digits)) return null;
    if (digits.startsWith('0044')) {
      digits = digits.substring(4);
    } else if (digits.startsWith('44') && (digits.length == 12 || digits.length == 13)) {
      digits = digits.substring(2);
    }
    // National 07..., or the "+44 (0)7..." style.
    if (digits.startsWith('0')) digits = digits.substring(1);
    if (!RegExp(r'^7\d{9}$').hasMatch(digits)) return null;
    return '0${digits.substring(0, 4)} ${digits.substring(4)}';
  }

  /// Form validator: null when valid.
  static String? validate(String? value) {
    if (value == null || value.trim().isEmpty) return hint;
    return normalise(value) == null ? error : null;
  }
}
