import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:asken_pos/app/core/database/AppDatabase.dart';
import 'package:asken_pos/app/core/features/owner/data/TransactionRecordsService.dart';
import 'package:asken_pos/app/core/features/owner/data/TransactionSyncBatchService.dart';
import 'package:asken_pos/app/core/features/owner/data/EodSummaryExportService.dart';
import 'package:asken_pos/app/core/features/owner/data/EodSummaryService.dart';
import 'package:asken_pos/app/core/features/owner/data/CloudSyncSettingsService.dart';

class PreparedTransactionBatch {
  final TransactionSyncBatche Batch;
  final List<TransactionRecord> Records;
  final File TransactionPrimaryFile;
  final File TransactionCsvFile;
  final File EodPrimaryFile;
  final File EodCsvFile;
  final String TransactionPrimaryChecksum;
  final String TransactionCsvChecksum;
  final String EodPrimaryChecksum;
  final String EodCsvChecksum;

  const PreparedTransactionBatch({
    required this.Batch,
    required this.Records,
    required this.TransactionPrimaryFile,
    required this.TransactionCsvFile,
    required this.EodPrimaryFile,
    required this.EodCsvFile,
    required this.TransactionPrimaryChecksum,
    required this.TransactionCsvChecksum,
    required this.EodPrimaryChecksum,
    required this.EodCsvChecksum,
  });
}

class TransactionSyncOrchestrator {
  final TransactionSyncBatchService BatchService;
  final TransactionRecordsService RecordsService;
  final TransactionExportService ExportService;
  final EodSummaryService EodService;
  final EodSummaryExportService EodExportService;
  final CloudSyncSettingsService CloudSettingsService;

  const TransactionSyncOrchestrator({
    required this.BatchService,
    required this.RecordsService,
    required this.ExportService,
    required this.EodService,
    required this.EodExportService,
    required this.CloudSettingsService,
  });

  Future<List<PreparedTransactionBatch>> PreparePendingBatches() async {
    final BusinessDates =
        await BatchService.GetBusinessDatesWithUnsyncedTransactions();
    final PreparedBatches = <PreparedTransactionBatch>[];

    for (final BusinessDate in BusinessDates) {
      final PreparedBatch = await PrepareDailyBatch(BusinessDate: BusinessDate);
      if (PreparedBatch != null) {
        PreparedBatches.add(PreparedBatch);
      }
    }

    return PreparedBatches;
  }

  Future<PreparedTransactionBatch?> PrepareDailyBatch({
    required DateTime BusinessDate,
  }) async {
    final StartOfDay = DateTime(
      BusinessDate.year,
      BusinessDate.month,
      BusinessDate.day,
    );
    final EndOfDay = StartOfDay.add(const Duration(days: 1));
    final Records = await RecordsService.GetTransactions(
      From: StartOfDay,
      To: EndOfDay,
    );

    if (Records.isEmpty) {
      return null;
    }

    TransactionSyncBatche? Batch;

    try {
      final CloudSettings = await CloudSettingsService.GetSettings();
      Batch = await BatchService.GetOrCreateDailyBatch(
        BusinessDate: StartOfDay,
        TransactionLogsFolderID: CloudSettings.TransactionLogsFolderID,
        EodLogsFolderID: CloudSettings.EodLogsFolderID,
      );
      final EodDetails = await EodService.GetDetails(
        BusinessDate: Batch.BusinessDate,
      );
      if (EodDetails == null) {
        throw StateError(
          'The EOD summary for ${Batch.BusinessDate} could not be loaded.',
        );
      }

      final TransactionPrimaryFile = await ExportService.SavePdf(
        Records: Records,
        FileName: Batch.FileName,
      );
      final TransactionCsvFileName =
          Batch.TextFileName ?? _CsvFileName(Batch.FileName);
      final TransactionCsvFile = await ExportService.SaveCsv(
        Records: Records,
        FileName: TransactionCsvFileName,
      );
      final EodPrimaryFileName =
          Batch.EodFileName ?? 'Eod_${Batch.BusinessDate}.xlsx';
      final EodCsvFileName =
          Batch.EodTextFileName ?? 'Eod_${Batch.BusinessDate}.csv';
      final EodPrimaryFile = await EodExportService.SaveExcel(
        Details: EodDetails,
        FileName: EodPrimaryFileName,
      );
      final EodCsvFile = await EodExportService.SaveCsv(
        Details: EodDetails,
        FileName: EodCsvFileName,
      );
      final TransactionPrimaryChecksum = await _Checksum(
        TransactionPrimaryFile,
      );
      final TransactionCsvChecksum = await _Checksum(TransactionCsvFile);
      final EodPrimaryChecksum = await _Checksum(EodPrimaryFile);
      final EodCsvChecksum = await _Checksum(EodCsvFile);

      await BatchService.MarkBatchPrepared(
        BatchID: Batch.ID,
        LocalFilePath: TransactionPrimaryFile.path,
        TextFileName: TransactionCsvFileName,
        TextLocalFilePath: TransactionCsvFile.path,
        Checksum: TransactionPrimaryChecksum,
        TextChecksum: TransactionCsvChecksum,
        EodFileName: EodPrimaryFileName,
        EodLocalFilePath: EodPrimaryFile.path,
        EodTextFileName: EodCsvFileName,
        EodTextLocalFilePath: EodCsvFile.path,
        EodChecksum: EodPrimaryChecksum,
        EodTextChecksum: EodCsvChecksum,
        RecordCount: Records.length,
      );

      final PreparedBatch = await BatchService.GetBatch(BatchID: Batch.ID);
      if (PreparedBatch == null) {
        throw StateError(
          'The prepared transaction batch could not be reloaded.',
        );
      }

      return PreparedTransactionBatch(
        Batch: PreparedBatch,
        Records: Records,
        TransactionPrimaryFile: TransactionPrimaryFile,
        TransactionCsvFile: TransactionCsvFile,
        EodPrimaryFile: EodPrimaryFile,
        EodCsvFile: EodCsvFile,
        TransactionPrimaryChecksum: TransactionPrimaryChecksum,
        TransactionCsvChecksum: TransactionCsvChecksum,
        EodPrimaryChecksum: EodPrimaryChecksum,
        EodCsvChecksum: EodCsvChecksum,
      );
    } catch (CaughtError, StackTrace) {
      if (Batch != null) {
        await BatchService.MarkBatchFailed(
          BatchID: Batch.ID,
          ErrorMessage: CaughtError.toString(),
        );
      }
      Error.throwWithStackTrace(CaughtError, StackTrace);
    }
  }

  Future<PreparedTransactionBatch?> PrepareBatchByID({
    required int BatchID,
  }) async {
    final Batch = await BatchService.GetBatch(BatchID: BatchID);
    if (Batch == null) {
      throw StateError('The selected sync batch no longer exists.');
    }

    final BusinessDate = DateTime.tryParse(Batch.BusinessDate);
    if (BusinessDate == null) {
      throw StateError('The selected sync batch has an invalid business date.');
    }

    return PrepareDailyBatch(BusinessDate: BusinessDate);
  }

  Future<String> _Checksum(File FileData) async {
    final Bytes = await FileData.readAsBytes();
    return sha256.convert(Bytes).toString();
  }

  String _CsvFileName(String PrimaryFileName) {
    final ExtensionIndex = PrimaryFileName.lastIndexOf('.');
    if (ExtensionIndex > 0) {
      return '${PrimaryFileName.substring(0, ExtensionIndex)}.csv';
    }
    if (PrimaryFileName.toLowerCase().endsWith('.csv')) {
      return PrimaryFileName;
    }
    return '$PrimaryFileName.csv';
  }
}
