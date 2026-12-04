import 'package:flutter_test/flutter_test.dart';
import 'package:stellar_flutter_sdk/stellar_flutter_sdk.dart';
import 'package:stronghold_flutter_sdk/src/core/payment_support.dart';

final String _issuer = KeyPair.random().accountId;

// A route as Horizon reports it, reduced to the fields that matter here.
PathResponse _route(
  String destinationAmount, {
  List<Asset> path = const <Asset>[],
}) {
  return PathResponse(
    destinationAmount,
    'credit_alphanum4',
    'SHX',
    _issuer,
    '10.0000000',
    'native',
    null,
    null,
    path,
    null,
  );
}

void main() {
  group('PaymentSupport.bestPath', () {
    test('picks the route that delivers the most, even if it is last', () {
      final worse = _route('3263.7353470');
      final better = _route('3279.2149461');

      expect(PaymentSupport.bestPath([worse, better]), same(better));
    });

    test('picks the first route when the list is best first', () {
      final better = _route('3279.2149461');
      final worse = _route('3263.7353470');

      expect(PaymentSupport.bestPath([better, worse]), same(better));
    });

    test('compares exact amounts, not text', () {
      // As text, "9.5000000" sorts after "10.0000000".
      final smaller = _route('9.5000000');
      final larger = _route('10.0000000');

      expect(PaymentSupport.bestPath([smaller, larger]), same(larger));
    });

    test('skips routes with an amount that is not valid or is zero', () {
      final zero = _route('0.0000000');
      final broken = _route('abc');
      final good = _route('1.0000000');

      expect(PaymentSupport.bestPath([zero, broken, good]), same(good));
    });

    test('returns null when there are no routes', () {
      expect(PaymentSupport.bestPath(const <PathResponse>[]), isNull);
    });

    test('returns null when no route has a valid amount', () {
      expect(
        PaymentSupport.bestPath([_route('0.0000000'), _route('abc')]),
        isNull,
      );
    });

    test('keeps the first route when two deliver the same amount', () {
      final first = _route('5.0000000', path: [Asset.NATIVE]);
      final second = _route('5.0000000');

      expect(PaymentSupport.bestPath([first, second]), same(first));
    });
  });
}
