class PaymentMethodCatalog {
  static const String Cash = 'cash';
  static const String Card = 'card';
  static const String DigitalPayment = 'digital_payment';
  static const String BankTransfer = 'bank_transfer';
  static const String Other = 'other';

  static const List<String> Values = <String>[
    Cash,
    Card,
    DigitalPayment,
    BankTransfer,
    Other,
  ];

  const PaymentMethodCatalog._();

  static String DisplayName(String Value) {
    switch (Value) {
      case Cash:
        return 'Cash';
      case Card:
        return 'Card';
      case DigitalPayment:
        return 'Digital Payment';
      case BankTransfer:
        return 'Bank Transfer';
      case Other:
        return 'Other';
      default:
        return Value.trim().isEmpty ? 'Unknown' : Value;
    }
  }

  static bool IsSupported(String Value) => Values.contains(Value);
}
