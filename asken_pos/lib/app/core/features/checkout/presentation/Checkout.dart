import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:asken_pos/app/core/features/checkout/application/CheckoutController.dart';
import 'package:asken_pos/app/core/features/checkout/data/AppProviders.dart';
import 'package:asken_pos/app/core/features/checkout/domain/Cart.dart';
import 'package:asken_pos/app/core/features/checkout/domain/Product.dart';
import 'package:asken_pos/app/core/features/checkout/presentation/TransactionPreview.dart';
import 'package:asken_pos/app/core/features/printing/application/TransactionPrintNotifier.dart';
import 'package:asken_pos/app/core/features/printing/domain/ReceiptData.dart';
import 'package:asken_pos/app/routes/AppRoutes.dart';

String formatPeso(int Cents) => '\u20B1${(Cents / 100).toStringAsFixed(2)}';

class CheckoutPage extends ConsumerWidget {
  final String CashierName;

  const CheckoutPage({super.key, required this.CashierName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Checkout = ref.watch(CheckoutControllerProvider(CashierName));
    final PendingPrintJobs = ref.watch(PendingPrintJobsProvider);
    final PrintState = ref.watch(TransactionPrintProvider);

    return Checkout.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (Error, StackTrace) => Scaffold(
        body: Center(child: Text('Unable to load checkout data: $Error')),
      ),
      data: (State) => _CheckoutContent(
        State: State,
        PendingPrintJobs: PendingPrintJobs.value ?? const <PendingPrintJob>[],
        IsPrintLoading: PrintState.isLoading,
        OnRetryPrint: (TransactionID) => ref
            .read(TransactionPrintProvider.notifier)
            .PrintTransaction(TransactionID: TransactionID),
        OnLogout: () async {
          await ref
              .read(CheckoutControllerProvider(CashierName).notifier)
              .ClearCheckoutSession();
          await ref.read(CashierSessionServiceProvider).ClearCashierName();
          ref.invalidate(ActiveCashierProvider);

          if (!context.mounted) {
            return;
          }

          Navigator.pushNamedAndRemoveUntil(
            context,
            AppRoutes.login,
            (Route<dynamic> Route) => false,
          );
        },
        OnClearTransaction: () async {
          if (State.CartItems.isEmpty) {
            return;
          }

          final ShouldClear = await showDialog<bool>(
            context: context,
            builder: (Context) => AlertDialog(
              title: const Text('Clear transaction?'),
              content: const Text(
                'This removes the current unsaved transaction. It will not be added to EOD.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(Context, false),
                  child: const Text('Keep transaction'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(Context, true),
                  child: const Text('Clear transaction'),
                ),
              ],
            ),
          );

          if (ShouldClear != true || !context.mounted) {
            return;
          }

          await ref
              .read(CheckoutControllerProvider(CashierName).notifier)
              .ClearCheckoutSession();
        },
        OnSearchChanged: (Query) => ref
            .read(CheckoutControllerProvider(CashierName).notifier)
            .SetSearchQuery(Query),
        OnAddProduct: (Product) => ref
            .read(CheckoutControllerProvider(CashierName).notifier)
            .AddToCart(Product),
        OnChangeQuantity: (Index, Amount) => ref
            .read(CheckoutControllerProvider(CashierName).notifier)
            .ChangeQuantity(Index, Amount),
      ),
    );
  }
}

class _CheckoutContent extends StatelessWidget {
  final CheckoutState State;
  final List<PendingPrintJob> PendingPrintJobs;
  final bool IsPrintLoading;
  final Future<TransactionPrintResult?> Function(int TransactionID)
  OnRetryPrint;
  final Future<void> Function() OnLogout;
  final Future<void> Function() OnClearTransaction;
  final ValueChanged<String> OnSearchChanged;
  final ValueChanged<ProductDisplayData> OnAddProduct;
  final void Function(int Index, int Amount) OnChangeQuantity;

  const _CheckoutContent({
    required this.State,
    required this.PendingPrintJobs,
    required this.IsPrintLoading,
    required this.OnRetryPrint,
    required this.OnLogout,
    required this.OnClearTransaction,
    required this.OnSearchChanged,
    required this.OnAddProduct,
    required this.OnChangeQuantity,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        title: const Text('Checkout'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Logout',
            onPressed: OnLogout,
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: 20),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, Constraints) {
            final IsWideLayout = Constraints.maxWidth >= 760;

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: IsWideLayout
                      ? _BuildWideLayout(context)
                      : _BuildMobileLayout(context),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _BuildMobileLayout(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CashierHeader(),
        const SizedBox(height: 10),
        _SearchSection(),
        const SizedBox(height: 20),
        _ProductResults(),
        const SizedBox(height: 20),
        _CartSection(context),

        if (PendingPrintJobs.isNotEmpty) ...[
          const SizedBox(height: 12),
          _PendingPrintPanel(
            Jobs: PendingPrintJobs,
            IsRetrying: IsPrintLoading,
            OnRetryPrint: OnRetryPrint,
          ),
        ],
      ],
    );
  }

  Widget _BuildWideLayout(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CashierHeader(),
        const SizedBox(height: 24),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SearchSection(),
                  const SizedBox(height: 20),
                  _ProductResults(),
                  _CartSection(context),
                  if (PendingPrintJobs.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _PendingPrintPanel(
                      Jobs: PendingPrintJobs,
                      IsRetrying: IsPrintLoading,
                      OnRetryPrint: OnRetryPrint,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _CashierHeader() {
    return Card(
      elevation: 0,
      color: Colors.blue.shade700,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 25,
              backgroundColor: Colors.white.withValues(alpha: 0.18),
              child: const Icon(Icons.person_outline, color: Colors.white),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Current Cashier',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    State.CashierName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _SearchSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        _CheckoutSearchField(
          SearchQuery: State.SearchQuery,
          OnSearchChanged: OnSearchChanged,
        ),
      ],
    );
  }

  Widget _ProductResults() {
    if (State.SearchQuery.trim().isEmpty) {
      return _EmptyPanel(
        IconData: Icons.search_outlined,
        Message: 'Search for a product to add it to the transaction.',
      );
    }

    if (State.FilteredProducts.isEmpty) {
      return _EmptyPanel(
        IconData: Icons.inventory_2_outlined,
        Message: 'No matching products found.',
      );
    }

    return Card(
      shadowColor: Colors.black,
      elevation: 3,
      color: Colors.grey.shade100,
      child: Column(
        children: [
          for (final Product in State.FilteredProducts)
            ListTile(
              contentPadding: const EdgeInsetsGeometry.fromLTRB(14, 4, 14, 4),
              title: Text(
                Product.ProductDisplayName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${Product.Unit} • ${formatPeso(Product.PriceInCents)}',
              ),
              trailing: IconButton.filledTonal(
                tooltip: 'Add product',
                onPressed: () => OnAddProduct(Product),
                icon: const Icon(Icons.add),
              ),
            ),
        ],
      ),
    );
  }

  Widget _CartSection(BuildContext context) {
    return Card(
      surfaceTintColor: Colors.white.withAlpha(300),
      shadowColor: Colors.black,
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Current Order',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '${State.CartItems.length} line item${State.CartItems.length == 1 ? '' : 's'}',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (State.CartItems.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 42),
                child: _EmptyPanel(
                  IconData: Icons.shopping_cart_outlined,
                  Message: 'Your order is empty.',
                ),
              )
            else
              ...State.CartItems.asMap().entries.map(
                (Entry) => _CartLine(
                  Item: Entry.value,
                  OnDecrease: () => OnChangeQuantity(Entry.key, -1),
                  OnIncrease: () => OnChangeQuantity(Entry.key, 1),
                ),
              ),
            const Divider(height: 28),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                Text(
                  formatPeso(State.CartTotalInCents),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: State.CartItems.isEmpty
                  ? null
                  : () {
                      Navigator.pushNamed(
                        context,
                        AppRoutes.transactionpreview,
                        arguments: TransactionPreviewArguments(
                          CashierName: State.CashierName,
                          CartItems: List.unmodifiable(State.CartItems),
                          CartTotalInCents: State.CartTotalInCents,
                        ),
                      );
                    },
              label: const Text('Review Transaction'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: State.CartItems.isEmpty ? null : OnClearTransaction,
              icon: const Icon(Icons.remove_shopping_cart_outlined),
              label: const Text('Clear Transaction'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _EmptyPanel({required IconData IconData, required String Message}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(IconData, size: 34, color: Colors.grey.shade500),
        const SizedBox(height: 8),
        Text(
          Message,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade600),
        ),
      ],
    );
  }
}

class _CheckoutSearchField extends StatefulWidget {
  final String SearchQuery;
  final ValueChanged<String> OnSearchChanged;

  const _CheckoutSearchField({
    required this.SearchQuery,
    required this.OnSearchChanged,
  });

  @override
  State<_CheckoutSearchField> createState() => _CheckoutSearchFieldState();
}

class _CheckoutSearchFieldState extends State<_CheckoutSearchField> {
  late final TextEditingController SearchController;
  late String AppliedQuery;
  bool HasPendingInput = false;

  @override
  void initState() {
    super.initState();
    AppliedQuery = widget.SearchQuery;
    SearchController = TextEditingController(text: AppliedQuery);
  }

  @override
  void didUpdateWidget(covariant _CheckoutSearchField OldWidget) {
    super.didUpdateWidget(OldWidget);

    if (widget.SearchQuery == AppliedQuery) {
      HasPendingInput = false;
      return;
    }

    if (HasPendingInput) {
      return;
    }

    AppliedQuery = widget.SearchQuery;
    SearchController.value = TextEditingValue(
      text: AppliedQuery,
      selection: TextSelection.collapsed(offset: AppliedQuery.length),
    );
  }

  void _HandleChanged(String Value) {
    setState(() {
      AppliedQuery = Value;
      HasPendingInput = true;
    });
    widget.OnSearchChanged(Value);
  }

  void _ClearSearch() {
    SearchController.clear();
    _HandleChanged('');
  }

  @override
  void dispose() {
    SearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: SearchController,
      onChanged: _HandleChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search product, brands...',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: AppliedQuery.trim().isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear Search',
                onPressed: _ClearSearch,
                icon: const Icon(Icons.clear),
              ),
        filled: true,
        fillColor: Colors.grey.shade100,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.black),
        ),
      ),
    );
  }
}

class _PendingPrintPanel extends StatelessWidget {
  final List<PendingPrintJob> Jobs;
  final bool IsRetrying;
  final Future<TransactionPrintResult?> Function(int TransactionID)
  OnRetryPrint;

  const _PendingPrintPanel({
    required this.Jobs,
    required this.IsRetrying,
    required this.OnRetryPrint,
  });

  @override
  Widget build(BuildContext context) {
    final Job = Jobs.first;
    final RemainingCount = Jobs.length - 1;
    final IsFailed = Job.Status == 'failed';

    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              IsFailed ? 'Receipt Printing failed' : 'Receipt printing pending',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Sale ${Job.ReceiptNumber} is already saved. You can continue checkout while printing is retried.',
            ),
            if (Job.LastError != null && Job.LastError!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(Job.LastError!),
            ],
            if (RemainingCount > 0) ...[
              const SizedBox(height: 6),
              Text('$RemainingCount more receipt(s) need attention.'),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: IsRetrying
                  ? null
                  : () => OnRetryPrint(Job.TransactionID),
              icon: IsRetrying
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print_outlined),
              label: Text(IsRetrying ? 'Printing...' : 'Retry Print'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CartLine extends StatelessWidget {
  final CartItem Item;
  final VoidCallback OnDecrease;
  final VoidCallback OnIncrease;

  const _CartLine({
    required this.Item,
    required this.OnDecrease,
    required this.OnIncrease,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Item.CartProduct.ProductDisplayName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  '${Item.CartProduct.Unit} • ${formatPeso(Item.LineTotalInCents)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: OnDecrease,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('${Item.quantity}'),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: OnIncrease,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    );
  }
}
