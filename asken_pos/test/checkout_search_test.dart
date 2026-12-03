import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asken_pos/app/core/database/AppDatabase.dart';
import 'package:asken_pos/app/core/features/checkout/application/CheckoutController.dart';
import 'package:asken_pos/app/core/features/checkout/data/AppProviders.dart';
import 'package:asken_pos/app/core/features/checkout/data/ProductsService.dart';
import 'package:asken_pos/app/core/features/checkout/data/session/CheckoutSessionService.dart';

class TestCheckoutSessionService extends CheckoutSessionService {
  const TestCheckoutSessionService();

  @override
  Future<Map<String, dynamic>?> LoadSession() async => null;
}

void main() {
  late AppDatabase Database;

  setUp(() {
    Database = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await Database.close();
  });

  test('debounces checkout search until the user pauses typing', () async {
    final ProductID = await Database.into(
      Database.products,
    ).insert(ProductsCompanion.insert(ProductName: 'Ballpen'));
    await Database.into(Database.productVariants).insert(
      ProductVariantsCompanion.insert(
        ProductID: ProductID,
        Unit: 'pc',
        PriceInCents: 600,
      ),
    );

    final Container = ProviderContainer(
      overrides: [
        AppDatabaseProvider.overrideWithValue(Database),
        ProductsServiceProvider.overrideWithValue(
          ProductsService(Database: Database),
        ),
        CheckoutSessionServiceProvider.overrideWithValue(
          const TestCheckoutSessionService(),
        ),
      ],
    );
    addTearDown(Container.dispose);

    final Provider = CheckoutControllerProvider('Ana');
    final Subscription = Container.listen(Provider, (Previous, Next) {});
    addTearDown(Subscription.close);

    await Container.read(Provider.future);
    final Controller = Container.read(Provider.notifier);

    Controller.SetSearchQuery('ball');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(Container.read(Provider).value?.SearchQuery, isEmpty);

    await Future<void>.delayed(SearchDebounceDuration);
    expect(Container.read(Provider).value?.SearchQuery, 'ball');
  });
}
