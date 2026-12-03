import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart' as Pdf;
import 'package:pdf/widgets.dart' as PdfWidgets;
import 'package:asken_pos/app/core/database/AppDatabase.dart';
import 'package:asken_pos/app/core/features/checkout/domain/PaymentMethod.dart';

class TransactionRecord {
  final Transaction TransactionData;
  final List<TransactionItem> Items;

  const TransactionRecord({required this.TransactionData, required this.Items});
}

class TransactionRecordsDateRange {
  final DateTime From;
  final DateTime To;

  const TransactionRecordsDateRange({required this.From, required this.To});

  @override
  bool operator ==(Object Other) =>
      Other is TransactionRecordsDateRange &&
      Other.From == From &&
      Other.To == To;

  @override
  int get hashCode => Object.hash(From, To);
}

class TransactionRecordsService {
  final AppDatabase Database;

  const TransactionRecordsService({required this.Database});

  Future<List<TransactionRecord>> GetTransactions({
    DateTime? From,
    DateTime? To,
    String SearchQuery = '',
  }) async {
    final TransactionQuery = Database.select(Database.transactions)
      ..orderBy([
        (Transaction) => OrderingTerm(
          expression: Transaction.CreatedAt,
          mode: OrderingMode.desc,
        ),
      ]);
    final FromDate = From;
    final ToDate = To;
    if (FromDate != null || ToDate != null) {
      TransactionQuery.where((Transaction) {
        if (FromDate != null && ToDate != null) {
          return Transaction.CreatedAt.isBiggerOrEqualValue(FromDate) &
              Transaction.CreatedAt.isSmallerThanValue(ToDate);
        }
        if (FromDate != null) {
          return Transaction.CreatedAt.isBiggerOrEqualValue(FromDate);
        }
        return Transaction.CreatedAt.isSmallerThanValue(ToDate!);
      });
    }

    final Transactions = await TransactionQuery.get();
    final Query = SearchQuery.trim().toLowerCase();
    final Records = <TransactionRecord>[];

    for (final TransactionData in Transactions) {
      final SearchableText = [
        TransactionData.ReceiptNumber,
        TransactionData.CashierName,
        TransactionData.PaymentMethod,
        TransactionData.PaymentReference ?? '',
        TransactionData.Status,
        TransactionData.SyncStatus,
      ].join(' ').toLowerCase();

      if (Query.isNotEmpty && !SearchableText.contains(Query)) {
        continue;
      }

      Records.add(
        TransactionRecord(
          TransactionData: TransactionData,
          Items: await _GetItems(TransactionData.ID),
        ),
      );
    }

    return Records;
  }

  Future<TransactionRecord?> GetTransaction(int TransactionID) async {
    final TransactionData =
        await (Database.select(Database.transactions)
              ..where((Transaction) => Transaction.ID.equals(TransactionID)))
            .getSingleOrNull();

    if (TransactionData == null) {
      return null;
    }

    return TransactionRecord(
      TransactionData: TransactionData,
      Items: await _GetItems(TransactionID),
    );
  }

  Future<List<TransactionItem>> _GetItems(int TransactionID) {
    return (Database.select(Database.transactionItems)
          ..where((Item) => Item.TransactionID.equals(TransactionID))
          ..orderBy([(Item) => OrderingTerm(expression: Item.ID)]))
        .get();
  }
}

class TransactionExportService {
  const TransactionExportService();

  Future<File> SaveCsv({
    required List<TransactionRecord> Records,
    required String FileName,
  }) {
    return _SaveFile(FileName: FileName, Content: ToCsv(Records));
  }

  Future<File> SaveText({
    required List<TransactionRecord> Records,
    required String FileName,
  }) {
    return _SaveFile(FileName: FileName, Content: ToText(Records));
  }

  Future<File> SavePdf({
    required List<TransactionRecord> Records,
    required String FileName,
  }) async {
    final Document = PdfWidgets.Document();
    final Rows = <List<String>>[];

    for (final Record in Records) {
      final TransactionData = Record.TransactionData;
      for (final Item in Record.Items) {
        Rows.add([
          TransactionData.ReceiptNumber,
          TransactionData.CreatedAt.toIso8601String(),
          TransactionData.CashierName,
          PaymentMethodCatalog.DisplayName(TransactionData.PaymentMethod),
          TransactionData.PaymentReference ?? '',
          Item.ProductNameSnapshot,
          Item.UnitSnapshot,
          Item.Quantity.toString(),
          _FormatAmount(Item.UnitPriceInCents),
          _FormatAmount(Item.LineTotalInCents),
          _FormatAmount(TransactionData.TotalInCents),
          TransactionData.SyncStatus,
        ]);
      }
    }

    Document.addPage(
      PdfWidgets.MultiPage(
        pageFormat: Pdf.PdfPageFormat.a4.landscape,
        margin: const PdfWidgets.EdgeInsets.all(24),
        header: (Context) => PdfWidgets.Text(
          'Transaction Log',
          style: PdfWidgets.TextStyle(fontSize: 16),
        ),
        build: (Context) => [
          PdfWidgets.Text('Transactions: ${Records.length}'),
          PdfWidgets.SizedBox(height: 12),
          PdfWidgets.TableHelper.fromTextArray(
            headers: const [
              'Receipt',
              'Created At',
              'Cashier',
              'Payment',
              'Payment Reference',
              'Product',
              'Unit',
              'Qty',
              'Unit Price',
              'Line Total',
              'Transaction Total',
              'Sync Status',
            ],
            data: Rows,
            headerStyle: PdfWidgets.TextStyle(
              fontSize: 7,
              fontWeight: PdfWidgets.FontWeight.bold,
            ),
            cellStyle: const PdfWidgets.TextStyle(fontSize: 6),
            cellAlignments: {
              7: PdfWidgets.Alignment.centerRight,
              8: PdfWidgets.Alignment.centerRight,
              9: PdfWidgets.Alignment.centerRight,
              10: PdfWidgets.Alignment.centerRight,
            },
          ),
        ],
      ),
    );

    return _SaveBytes(FileName: FileName, Content: await Document.save());
  }

  Future<File> _SaveFile({
    required String FileName,
    required String Content,
  }) async {
    final DocumentsDirectory = await getApplicationDocumentsDirectory();
    final ExportDirectory = Directory(
      '${DocumentsDirectory.path}${Platform.pathSeparator}transaction_exports',
    );
    await ExportDirectory.create(recursive: true);

    final FilePath =
        '${ExportDirectory.path}${Platform.pathSeparator}$FileName';
    return File(FilePath).writeAsString(Content);
  }

  Future<File> _SaveBytes({
    required String FileName,
    required List<int> Content,
  }) async {
    final DocumentsDirectory = await getApplicationDocumentsDirectory();
    final ExportDirectory = Directory(
      '${DocumentsDirectory.path}${Platform.pathSeparator}transaction_exports',
    );
    await ExportDirectory.create(recursive: true);

    final FilePath =
        '${ExportDirectory.path}${Platform.pathSeparator}$FileName';
    return File(FilePath).writeAsBytes(Content);
  }

  String ToCsv(List<TransactionRecord> Records) {
    final Lines = <String>[
      'ReceiptNumber,CreatedAt,CashierName,PaymentMethod,PaymentReference,Product,Unit,Quantity,UnitPrice,LineTotal,TransactionTotal,SyncStatus',
    ];

    for (final Record in Records) {
      final TransactionData = Record.TransactionData;
      for (final Item in Record.Items) {
        Lines.add(
          [
            _Escape(TransactionData.ReceiptNumber),
            _Escape(TransactionData.CreatedAt.toIso8601String()),
            _Escape(TransactionData.CashierName),
            _Escape(
              PaymentMethodCatalog.DisplayName(TransactionData.PaymentMethod),
            ),
            _Escape(TransactionData.PaymentReference ?? ''),
            _Escape(Item.ProductNameSnapshot),
            _Escape(Item.UnitSnapshot),
            Item.Quantity,
            _FormatAmount(Item.UnitPriceInCents),
            _FormatAmount(Item.LineTotalInCents),
            _FormatAmount(TransactionData.TotalInCents),
            _Escape(TransactionData.SyncStatus),
          ].join(','),
        );
      }
    }

    return Lines.join('\n');
  }

  String ToText(List<TransactionRecord> Records) {
    final Lines = <String>[];
    for (final Record in Records) {
      final TransactionData = Record.TransactionData;
      Lines.add('Receipt: ${TransactionData.ReceiptNumber}');
      Lines.add('Date: ${TransactionData.CreatedAt.toIso8601String()}');
      Lines.add('Cashier: ${TransactionData.CashierName}');
      Lines.add(
        'Payment: ${PaymentMethodCatalog.DisplayName(TransactionData.PaymentMethod)}',
      );
      if (TransactionData.PaymentReference != null &&
          TransactionData.PaymentReference!.isNotEmpty) {
        Lines.add('Payment Reference: ${TransactionData.PaymentReference}');
      }
      for (final Item in Record.Items) {
        Lines.add(
          '${Item.Quantity} ${Item.UnitSnapshot} ${Item.ProductNameSnapshot} '
          '${_FormatAmount(Item.LineTotalInCents)}',
        );
      }
      Lines.add('TOTAL: ${_FormatAmount(TransactionData.TotalInCents)}');
      Lines.add('Sync: ${TransactionData.SyncStatus}');
      Lines.add('');
    }
    return Lines.join('\n');
  }

  String _Escape(String Value) => '"${Value.replaceAll('"', '""')}"';

  String _FormatAmount(int Cents) => (Cents / 100).toStringAsFixed(2);
}
