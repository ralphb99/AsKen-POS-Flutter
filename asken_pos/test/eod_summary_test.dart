import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asken_pos/app/core/database/AppDatabase.dart';
import 'package:asken_pos/app/core/features/checkout/data/TransactionService.dart';
import 'package:asken_pos/app/core/features/checkout/domain/Cart.dart';
import 'package:asken_pos/app/core/features/checkout/domain/Product.dart';
import 'package:asken_pos/app/core/features/owner/data/EodSummaryExportService.dart';
import 'package:asken_pos/app/core/features/owner/data/EodSummaryService.dart';
import 'package:asken_pos/app/core/features/owner/data/CloudSyncSettingsService.dart';
import 'package:asken_pos/app/core/features/owner/data/TransactionSyncBatchService.dart';
import 'package:asken_pos/app/core/features/owner/domain/EodSummary.dart';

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

  test('aggregates repeated sales into one EOD line', () async {
    final ProductID = await Database.into(
      Database.products,
    ).insert(ProductsCompanion.insert(ProductName: 'Ballpen'));
    final ProductVariantID = await Database.into(Database.productVariants)
        .insert(
          ProductVariantsCompanion.insert(
            ProductID: ProductID,
            Unit: 'box',
            PriceInCents: 1200,
          ),
        );
    final SaleTime = DateTime(2026, 11, 27, 10);

    await Database.transaction(() async {
      await _InsertSale(
        Database: Database,
        EodService: EodService,
        TransactionID: 'ASK-001',
        CashierName: 'Ana',
        ProductVariantID: ProductVariantID,
        Quantity: 1,
        SaleTime: SaleTime,
      );
      await _InsertSale(
        Database: Database,
        EodService: EodService,
        TransactionID: 'ASK-002',
        CashierName: 'Ben',
        ProductVariantID: ProductVariantID,
        Quantity: 2,
        SaleTime: SaleTime.add(const Duration(hours: 1)),
      );
    });

    final Details = await EodService.GetDetails(BusinessDate: '2026-11-27');

    expect(Details == null, false);
    expect(Details!.Summary.TransactionCount, 2);
    expect(Details.Summary.SoldUnitCount, 3);
    expect(Details.Summary.TotalSalesInCents, 3600);
    expect(Details.Lines, hasLength(1));
    expect(Details.Lines.single.SoldUnits, 3);
    expect(Details.Lines.single.SoldTotalInCents, 3600);
    expect(Details.CashierNames, <String>['Ana', 'Ben']);
    expect(Details.PaymentMethods, hasLength(1));
    expect(Details.PaymentMethods.single.PaymentMethod, 'cash');
    expect(Details.PaymentMethods.single.TransactionCount, 2);
    expect(Details.PaymentMethods.single.TotalSalesInCents, 3600);
  });

  test('records the selected payment method and external reference', () async {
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

    await Service.SaveTransaction(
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
      PaymentMethod: 'digital_payment',
      PaymentReference: 'LOG-001',
    );

    final Transaction = await Database.select(
      Database.transactions,
    ).getSingle();
    expect(Transaction.PaymentMethod, 'digital_payment');
    expect(Transaction.PaymentReference, 'LOG-001');
  });

  test('rolls back a transaction when EOD recording fails', () async {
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
    final TransactionService Service = TransactionService(
      Database: Database,
      EodService: EodService,
    );

    final CartItem InvalidItem = CartItem(
      CartProduct: ProductDisplayData(
        ProductID: ProductID,
        ProductVariantID: ProductVariantID,
        ProductName: 'Ballpen',
        Unit: 'pc',
        PriceInCents: 600,
      ),
      quantity: 0,
    );

    await expectLater(
      Service.SaveTransaction(
        CashierName: 'Ana',
        CartItems: <CartItem>[InvalidItem],
        CartTotalInCents: 0,
      ),
      throwsArgumentError,
    );

    expect(await Database.select(Database.transactions).get(), isEmpty);
    expect(await Database.select(Database.transactionItems).get(), isEmpty);
    expect(await Database.select(Database.eodSummaries).get(), isEmpty);
  });

  test('exports spreadsheet-friendly EOD totals', () {
    final Details = EodSummaryDetails(
      Summary: EodSummaryRecord(
        ID: 1,
        BusinessDate: '2026-11-27',
        TransactionCount: 1,
        SoldUnitCount: 2,
        TotalSalesInCents: 1200,
        CreatedAt: DateTime(2026, 11, 27),
        UpdatedAt: DateTime(2026, 11, 27),
      ),
      Lines: const <EodSummaryLine>[
        EodSummaryLine(
          ID: 1,
          EodSummaryID: 1,
          ProductVariantID: 1,
          ProductName: 'Ballpen',
          Unit: 'box',
          UnitPriceInCents: 600,
          SoldUnits: 2,
          SoldTotalInCents: 1200,
        ),
      ],
      CashierNames: <String>['Ana'],
    );

    final Csv = const EodSummaryExportService().ToCsv(Details);

    expect(Csv, contains('Item-Entry,Unit/Measurement'));
    expect(Csv, contains('"Ballpen","box",6.00,2,12.00'));
    expect(Csv, endsWith('TOTAL,,,,12.00'));
  });

  test('includes EOD item data in the Excel workbook', () {
    final Details = EodSummaryDetails(
      Summary: EodSummaryRecord(
        ID: 1,
        BusinessDate: '2026-11-27',
        TransactionCount: 1,
        SoldUnitCount: 2,
        TotalSalesInCents: 1200,
        CreatedAt: DateTime(2026, 11, 27),
        UpdatedAt: DateTime(2026, 11, 27),
      ),
      Lines: const <EodSummaryLine>[
        EodSummaryLine(
          ID: 1,
          EodSummaryID: 1,
          ProductVariantID: 1,
          ProductName: 'Ballpen',
          Unit: 'box',
          UnitPriceInCents: 600,
          SoldUnits: 2,
          SoldTotalInCents: 1200,
        ),
      ],
      CashierNames: <String>['Ana'],
    );

    final Bytes = const EodSummaryExportService().ToExcelBytes(Details);
    final Workbook = Excel.decodeBytes(Bytes);

    expect(
      Workbook.tables.keys,
      containsAll(<String>['Summary', 'Items', 'Payment Methods']),
    );
    expect(Workbook['Summary'].maxRows, greaterThan(8));
    expect(Workbook['Items'].maxRows, greaterThan(2));
  });

  test(
    'keeps transaction and EOD folder destinations separate per batch',
    () async {
      final CloudService = CloudSyncSettingsService(Database: Database);
      final BatchService = TransactionSyncBatchService(Database: Database);

      final InitialSettings = await CloudService.GetSettings();
      expect(InitialSettings.IsAppOwned, false);
      expect(InitialSettings.ProvisioningStatus, 'unprovisioned');
      expect(InitialSettings.InstallationID, isNotEmpty);

      final Batch = await BatchService.GetOrCreateDailyBatch(
        BusinessDate: DateTime(2026, 11, 27),
        TransactionLogsFolderID: 'transaction-folder-1',
        EodLogsFolderID: 'eod-folder-1',
      );

      expect(Batch.TransactionLogsFolderID, 'transaction-folder-1');
      expect(Batch.EodLogsFolderID, 'eod-folder-1');
      expect(Batch.FileName, 'Transactions_2026-11-27.pdf');
      expect(Batch.TextFileName, 'Transactions_2026-11-27.csv');
      expect(Batch.EodFileName, 'Eod_2026-11-27.xlsx');
      expect(Batch.EodTextFileName, 'Eod_2026-11-27.csv');

      final ExistingBatch = await BatchService.GetOrCreateDailyBatch(
        BusinessDate: DateTime(2026, 11, 27),
        TransactionLogsFolderID: 'transaction-folder-2',
        EodLogsFolderID: 'eod-folder-2',
      );

      expect(ExistingBatch.TransactionLogsFolderID, 'transaction-folder-1');
      expect(ExistingBatch.EodLogsFolderID, 'eod-folder-1');
    },
  );

  test('creates pending batch metadata before sync starts', () async {
    await Database.into(Database.transactions).insert(
      TransactionsCompanion.insert(
        ReceiptNumber: 'ASK-003',
        CashierName: 'Ana',
        TotalInCents: 1200,
        CreatedAt: Value(DateTime(2026, 11, 27, 10)),
      ),
    );

    final BatchService = TransactionSyncBatchService(Database: Database);
    await BatchService.EnsurePendingBatches(
      TransactionLogsFolderID: '',
      EodLogsFolderID: '',
    );

    final PendingBatches = await BatchService.GetPendingBatches();
    expect(PendingBatches, hasLength(1));
    expect(PendingBatches.single.Status, 'pending');
    expect(PendingBatches.single.FileName, 'Transactions_2026-11-27.pdf');
    expect(PendingBatches.single.EodFileName, 'Eod_2026-11-27.xlsx');

    final Transaction = await Database.select(
      Database.transactions,
    ).getSingle();
    expect(Transaction.SyncStatus, 'pending');
    expect(Transaction.SyncBatchID, PendingBatches.single.ID.toString());
  });
}

Future<void> _InsertSale({
  required AppDatabase Database,
  required EodSummaryService EodService,
  required String TransactionID,
  required String CashierName,
  required int ProductVariantID,
  required int Quantity,
  required DateTime SaleTime,
}) async {
  final ID = await Database.into(Database.transactions).insert(
    TransactionsCompanion.insert(
      ReceiptNumber: TransactionID,
      CashierName: CashierName,
      TotalInCents: 1200 * Quantity,
      CreatedAt: Value(SaleTime),
    ),
  );

  await Database.into(Database.transactionItems).insert(
    TransactionItemsCompanion.insert(
      TransactionID: ID,
      ProductVariantID: ProductVariantID,
      ProductNameSnapshot: 'Ballpen',
      UnitSnapshot: 'box',
      UnitPriceInCents: 1200,
      Quantity: Quantity,
      LineTotalInCents: 1200 * Quantity,
    ),
  );

  await EodService.RecordSale(
    SoldAt: SaleTime,
    Lines: <EodSaleLine>[
      EodSaleLine(
        ProductVariantID: ProductVariantID,
        ProductName: 'Ballpen',
        Unit: 'box',
        UnitPriceInCents: 1200,
        Quantity: Quantity,
        LineTotalInCents: 1200 * Quantity,
      ),
    ],
    SaleTotalInCents: 1200 * Quantity,
  );
}
