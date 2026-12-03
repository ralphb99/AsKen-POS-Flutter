import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:asken_pos/app/core/features/checkout/data/AppProviders.dart';
import 'package:asken_pos/app/core/features/checkout/data/TransactionService.dart';
import 'package:asken_pos/app/core/features/checkout/domain/Cart.dart';

final TransactionConfirmationProvider =
    AsyncNotifierProvider.autoDispose<
      TransactionConfirmationNotifier,
      SavedTransaction?
    >(TransactionConfirmationNotifier.new);

class TransactionConfirmationNotifier extends AsyncNotifier<SavedTransaction?> {
  bool IsConfirming = false;

  @override
  Future<SavedTransaction?> build() async => null;

  Future<SavedTransaction?> Confirm({
    required String CashierName,
    required List<CartItem> CartItems,
    required int CartTotalInCents,
    required String PaymentMethod,
    String? PaymentReference,
  }) async {
    if (IsConfirming) {
      return null;
    }

    IsConfirming = true;
    state = const AsyncLoading();
    try {
      final Result = await ref
          .read(TransactionServiceProvider)
          .SaveTransaction(
            CashierName: CashierName,
            CartItems: CartItems,
            CartTotalInCents: CartTotalInCents,
            PaymentMethod: PaymentMethod,
            PaymentReference: PaymentReference,
          );
      state = AsyncData(Result);
      return Result;
    } catch (Error, StackTrace) {
      state = AsyncError(Error, StackTrace);
      rethrow;
    } finally {
      IsConfirming = false;
    }
  }
}
