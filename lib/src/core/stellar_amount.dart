/// Exact handling of Stellar amounts.
library;

/// Validates and converts Stellar amounts without losing precision.
///
/// Stellar stores an amount as a signed 64-bit integer scaled by ten
/// million (the smallest unit is a stroop, 0.0000001), which gives seven
/// decimals and a maximum of 922337203685.4775807. A `double` cannot hold
/// 19 significant digits, so an amount is parsed from text into a
/// `BigInt` instead.
///
/// See: https://developers.stellar.org/docs/learn/fundamentals/stellar-data-structures/assets#amount-precision
class StellarAmount {
  StellarAmount._();

  static final RegExp _pattern = RegExp(r'^(\d+)(?:\.(\d{1,7}))?$');
  static final BigInt _stroopsPerUnit = BigInt.from(10000000);
  static final BigInt _maxStroops = BigInt.parse('9223372036854775807');

  /// Converts [amount] to stroops, or returns null if it is not valid.
  ///
  /// Valid means a plain decimal with up to 7 decimals (such as `'10'` or
  /// `'10.5'`), above zero and at most 922337203685.4775807. Forms like
  /// `'.5'`, `'1.'`, `'1e3'`, signs, spaces, and non-ASCII digits are
  /// not valid.
  static BigInt? tryParseStroops(String amount) {
    final match = _pattern.firstMatch(amount);
    if (match == null) {
      return null;
    }
    // Exact arithmetic in stroops: the fraction is padded to 7 digits.
    final whole = BigInt.parse(match.group(1)!);
    final fraction = BigInt.parse((match.group(2) ?? '').padRight(7, '0'));
    final stroops = whole * _stroopsPerUnit + fraction;
    if (stroops <= BigInt.zero || stroops > _maxStroops) {
      return null;
    }
    return stroops;
  }

  /// Whether [amount] is a valid Stellar amount (see [tryParseStroops]).
  static bool isValid(String amount) => tryParseStroops(amount) != null;

  /// Formats [stroops], which must not be negative, as a decimal amount
  /// with seven decimals (for example `32792149461` gives
  /// `'3279.2149461'`).
  static String fromStroops(BigInt stroops) {
    final whole = stroops ~/ _stroopsPerUnit;
    final fraction = (stroops % _stroopsPerUnit).toString().padLeft(7, '0');
    return '$whole.$fraction';
  }
}
