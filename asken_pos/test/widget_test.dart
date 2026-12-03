import 'package:flutter_test/flutter_test.dart';
import 'package:asken_pos/app/core/features/checkout/domain/PaymentMethod.dart';

void main() {
  test('exposes generic cashier payment methods', () {
    expect(PaymentMethodCatalog.Values, contains(PaymentMethodCatalog.Cash));
    expect(
      PaymentMethodCatalog.Values,
      contains(PaymentMethodCatalog.DigitalPayment),
    );
    expect(
      PaymentMethodCatalog.DisplayName(PaymentMethodCatalog.DigitalPayment),
      'Digital Payment',
    );
  });
}
