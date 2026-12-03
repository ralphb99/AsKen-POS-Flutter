import 'dart:io';

import 'package:excel/excel.dart' as ExcelPackage;
import 'package:path_provider/path_provider.dart';
import 'package:asken_pos/app/core/features/checkout/domain/PaymentMethod.dart';
import 'package:asken_pos/app/core/features/owner/domain/EodSummary.dart';

class EodSummaryExportService {
  const EodSummaryExportService();

  Future<File> SaveCsv({
    required EodSummaryDetails Details,
    required String FileName,
  }) async {
    return _SaveFile(FileName: FileName, Content: ToCsv(Details));
  }

  Future<File> SaveText({
    required EodSummaryDetails Details,
    required String FileName,
  }) async {
    return _SaveFile(FileName: FileName, Content: ToText(Details));
  }

  Future<File> SaveExcel({
    required EodSummaryDetails Details,
    required String FileName,
  }) async {
    final Bytes = ToExcelBytes(Details);
    return _SaveBytes(FileName: FileName, Content: Bytes);
  }

  List<int> ToExcelBytes(EodSummaryDetails Details) {
    final Workbook = ExcelPackage.Excel.createExcel();
    final DefaultSheet = Workbook.getDefaultSheet();
    if (DefaultSheet != null && DefaultSheet != 'Summary') {
      Workbook.rename(DefaultSheet, 'Summary');
    }

    final HeaderStyle = ExcelPackage.CellStyle(
      bold: true,
      backgroundColorHex: ExcelPackage.ExcelColor.fromHexString('FFE6EEF8'),
    );

    final SummarySheet = Workbook['Summary'];
    _AppendHeader(
      Sheet: SummarySheet,
      Headers: const ['Field', 'Value'],
      HeaderStyle: HeaderStyle,
    );
    _AppendRow(
      Sheet: SummarySheet,
      Values: [_Text('Business Date'), _Text(Details.Summary.BusinessDate)],
    );
    _AppendRow(
      Sheet: SummarySheet,
      Values: [
        _Text('Transaction Count'),
        _Integer(Details.Summary.TransactionCount),
      ],
    );
    _AppendRow(
      Sheet: SummarySheet,
      Values: [_Text('Sold Units'), _Integer(Details.Summary.SoldUnitCount)],
    );
    _AppendRow(
      Sheet: SummarySheet,
      Values: [
        _Text('Total Sales'),
        _Amount(Details.Summary.TotalSalesInCents),
      ],
    );
    _AppendRow(
      Sheet: SummarySheet,
      Values: [
        _Text('Cashiers'),
        _Text(
          Details.CashierNames.isEmpty
              ? 'Not available'
              : Details.CashierNames.join(', '),
        ),
      ],
    );
    _AppendRow(
      Sheet: SummarySheet,
      Values: [_Text('Generated At'), _Text(DateTime.now().toIso8601String())],
    );
    _AppendRow(Sheet: SummarySheet, Values: [_Text('')]);
    _AppendItemTable(
      Sheet: SummarySheet,
      Details: Details,
      HeaderStyle: HeaderStyle,
    );
    SummarySheet.setColumnWidth(0, 24);
    SummarySheet.setColumnWidth(1, 42);
    SummarySheet.setColumnWidth(2, 26);
    SummarySheet.setColumnWidth(3, 14);
    SummarySheet.setColumnWidth(4, 16);

    final ItemsSheet = Workbook['Items'];
    _AppendItemTable(
      Sheet: ItemsSheet,
      Details: Details,
      HeaderStyle: HeaderStyle,
    );
    ItemsSheet.setColumnWidth(0, 32);
    ItemsSheet.setColumnWidth(1, 18);
    ItemsSheet.setColumnWidth(2, 16);
    ItemsSheet.setColumnWidth(3, 14);
    ItemsSheet.setColumnWidth(4, 16);

    final CashiersSheet = Workbook['Cashiers'];
    _AppendHeader(
      Sheet: CashiersSheet,
      Headers: const ['Cashier Name'],
      HeaderStyle: HeaderStyle,
    );
    for (final CashierName in Details.CashierNames) {
      _AppendRow(Sheet: CashiersSheet, Values: [_Text(CashierName)]);
    }
    CashiersSheet.setColumnWidth(0, 30);

    final PaymentMethodsSheet = Workbook['Payment Methods'];
    _AppendHeader(
      Sheet: PaymentMethodsSheet,
      Headers: const ['Payment Method', 'Transaction Count', 'Total Sales'],
      HeaderStyle: HeaderStyle,
    );
    for (final PaymentMethod in Details.PaymentMethods) {
      _AppendRow(
        Sheet: PaymentMethodsSheet,
        Values: [
          _Text(PaymentMethodCatalog.DisplayName(PaymentMethod.PaymentMethod)),
          _Integer(PaymentMethod.TransactionCount),
          _Amount(PaymentMethod.TotalSalesInCents),
        ],
      );
    }
    PaymentMethodsSheet.setColumnWidth(0, 24);
    PaymentMethodsSheet.setColumnWidth(1, 20);
    PaymentMethodsSheet.setColumnWidth(2, 18);

    final Bytes = Workbook.encode();
    if (Bytes == null || Bytes.isEmpty) {
      throw StateError('The EOD Excel workbook could not be created.');
    }

    return Bytes;
  }

  String ToCsv(EodSummaryDetails Details) {
    final Lines = <String>[
      'Item-Entry,Unit/Measurement,Unit Selling Price/Measurement,SoldUnits,SoldTotal',
    ];

    for (final Line in Details.Lines) {
      Lines.add(
        [
          _Escape(Line.ProductName),
          _Escape(Line.Unit),
          _FormatAmount(Line.UnitPriceInCents),
          Line.SoldUnits,
          _FormatAmount(Line.SoldTotalInCents),
        ].join(','),
      );
    }

    Lines.add(
      [
        'TOTAL',
        '',
        '',
        '',
        _FormatAmount(Details.Summary.TotalSalesInCents),
      ].join(','),
    );

    if (Details.PaymentMethods.isNotEmpty) {
      Lines.add('');
      Lines.add('Payment Method,Transaction Count,Total Sales');
      for (final PaymentMethod in Details.PaymentMethods) {
        Lines.add(
          [
            _Escape(
              PaymentMethodCatalog.DisplayName(PaymentMethod.PaymentMethod),
            ),
            PaymentMethod.TransactionCount,
            _FormatAmount(PaymentMethod.TotalSalesInCents),
          ].join(','),
        );
      }
    }

    return Lines.join('\n');
  }

  String ToText(EodSummaryDetails Details) {
    final Lines = <String>[
      'EOD SUMMARY: ${Details.Summary.BusinessDate}',
      'Transactions: ${Details.Summary.TransactionCount}',
      'Sold units: ${Details.Summary.SoldUnitCount}',
      '',
      'Item-Entry | Unit/Measurement | Unit Selling Price/Measurement | SoldUnits | SoldTotal',
    ];

    for (final Line in Details.Lines) {
      Lines.add(
        '${Line.ProductName} | ${Line.Unit} | '
        '${_FormatAmount(Line.UnitPriceInCents)} | ${Line.SoldUnits} | '
        '${_FormatAmount(Line.SoldTotalInCents)}',
      );
    }

    Lines.add('TOTAL: ${_FormatAmount(Details.Summary.TotalSalesInCents)}');
    if (Details.PaymentMethods.isNotEmpty) {
      Lines.add('');
      Lines.add('PAYMENT METHODS:');
      for (final PaymentMethod in Details.PaymentMethods) {
        Lines.add(
          '${PaymentMethodCatalog.DisplayName(PaymentMethod.PaymentMethod)} | '
          '${PaymentMethod.TransactionCount} | '
          '${_FormatAmount(PaymentMethod.TotalSalesInCents)}',
        );
      }
    }
    return Lines.join('\n');
  }

  Future<File> _SaveFile({
    required String FileName,
    required String Content,
  }) async {
    final DocumentsDirectory = await getApplicationDocumentsDirectory();
    final ExportDirectory = Directory(
      '${DocumentsDirectory.path}${Platform.pathSeparator}eod_exports',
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
      '${DocumentsDirectory.path}${Platform.pathSeparator}eod_exports',
    );
    await ExportDirectory.create(recursive: true);

    final FilePath =
        '${ExportDirectory.path}${Platform.pathSeparator}$FileName';
    return File(FilePath).writeAsBytes(Content);
  }

  void _AppendHeader({
    required ExcelPackage.Sheet Sheet,
    required List<String> Headers,
    required ExcelPackage.CellStyle HeaderStyle,
  }) {
    final RowIndex = Sheet.maxRows;
    _AppendRow(
      Sheet: Sheet,
      Values: Headers.map(_Text).toList(growable: false),
    );

    for (var ColumnIndex = 0; ColumnIndex < Headers.length; ColumnIndex++) {
      Sheet.cell(
        ExcelPackage.CellIndex.indexByColumnRow(
          columnIndex: ColumnIndex,
          rowIndex: RowIndex,
        ),
      ).cellStyle = HeaderStyle;
    }
  }

  void _AppendRow({
    required ExcelPackage.Sheet Sheet,
    required List<ExcelPackage.CellValue?> Values,
  }) {
    Sheet.appendRow(Values);
  }

  void _AppendItemTable({
    required ExcelPackage.Sheet Sheet,
    required EodSummaryDetails Details,
    required ExcelPackage.CellStyle HeaderStyle,
  }) {
    _AppendHeader(
      Sheet: Sheet,
      Headers: const [
        'Item-Entry',
        'Unit/Measurement',
        'Unit Selling Price/Measurement',
        'SoldUnits',
        'SoldTotal',
      ],
      HeaderStyle: HeaderStyle,
    );

    for (final Line in Details.Lines) {
      _AppendRow(
        Sheet: Sheet,
        Values: [
          _Text(Line.ProductName),
          _Text(Line.Unit),
          _Amount(Line.UnitPriceInCents),
          _Integer(Line.SoldUnits),
          _Amount(Line.SoldTotalInCents),
        ],
      );
    }

    _AppendRow(
      Sheet: Sheet,
      Values: [
        _Text('TOTAL'),
        _Text(''),
        _Text(''),
        _Text(''),
        _Amount(Details.Summary.TotalSalesInCents),
      ],
    );
  }

  ExcelPackage.TextCellValue _Text(String Value) {
    return ExcelPackage.TextCellValue(Value);
  }

  ExcelPackage.IntCellValue _Integer(int Value) {
    return ExcelPackage.IntCellValue(Value);
  }

  ExcelPackage.DoubleCellValue _Amount(int Cents) {
    return ExcelPackage.DoubleCellValue(Cents / 100);
  }

  String _Escape(String Value) => '"${Value.replaceAll('"', '""')}"';

  String _FormatAmount(int Cents) => (Cents / 100).toStringAsFixed(2);
}
