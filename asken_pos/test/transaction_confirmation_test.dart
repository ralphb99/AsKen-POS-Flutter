import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:asken_pos/app/core/database/AppDatabase.dart';
import 'package:asken_pos/app/core/features/checkout/application/TransactionConfirmationNotifier.dart';
import 'package:asken_pos/app/core/features/checkout/data/AppProviders.dart';
import 'package:asken_pos/app/core/features/checkout/data/TransactionService.dart';
import 'package:asken_pos/app/core/features/checkout/domain/Cart.dart';
import 'package:asken_pos/app/core/features/checkout/domain/Product.dart';
import 'package:asken_pos/app/core/features/owner/data/EodSummaryService.dart';

void main() {
  late AppDatabase Database;
  late EodSummaryService EodService;

  setUp(() {
    Database = AppDatabase.forTesting(NativeDatabase.memory());
    EodService = EodSummaryService(Database: Database);
  });

  tearDown(() async {
    await Database.close();
  });

  test('confirms the first sale while the async notifier initializes', () async {
    final ProductID = await Database.into(
      Database.products,
    ).insert(ProductsCompanion.insert(ProductName: 'Ballpen'));
    final ProductVariantID = await Database.into(Database.productVariants)
        .insert(
          ProductVariantsCompanion.insert(
            ProductID: ProductID,
            Unit: 'pc',
            PriceInCents: 600,
          ),
        );
    final Service = TransactionService(
      Database: Database,
      EodService: EodService,
    );
    final Container = ProviderContainer(
      overrides: [TransactionServiceProvider.overrideWithValue(Service)],
    );
    addTearDown(Container.dispose);
    final Subscription = Container.listen(
      TransactionConfirmationProvider,
      (Previous, Next) {},
    );
    addTearDown(Subscription.close);

    final SavedTransaction = await Container
        .read(TransactionConfirmationProvider.notifier)
        .Confirm(
          CashierName: 'Ana',
          CartItems: <CartItem>[
            CartItem(
              CartProduct: ProductDisplayData(
                ProductID: ProductID,
                ProductVariantID: ProductVariantID,
                ProductName: 'Ballpen',
                Unit: 'pc',
                PriceInCents: 600,
              ),
            ),
          ],
          CartTotalInCents: 600,
          PaymentMethod: 'cash',
        );

    expect(SavedTransaction, isNotNull);
    expect(await Database.select(Database.transactions).get(), hasLength(1));
  });
}
