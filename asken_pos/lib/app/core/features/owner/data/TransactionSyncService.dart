import 'package:googleapis/drive/v3.dart' as Drive;
import 'package:asken_pos/app/core/features/owner/data/GoogleDriveFileUploadService.dart';
import 'package:asken_pos/app/core/features/owner/data/TransactionSyncOrchestrator.dart';
import 'package:asken_pos/app/core/features/owner/data/TransactionSyncBatchService.dart';
import 'package:asken_pos/app/core/features/owner/data/CloudSyncSettingsService.dart';
import 'package:asken_pos/app/core/features/owner/data/TransactionSyncDestinationResolver.dart';

class TransactionSyncResult {
  final int SyncedBatchCount;
  final int FailedBatchCount;
  final String? LastError;

  const TransactionSyncResult({
    required this.SyncedBatchCount,
    required this.FailedBatchCount,
    this.LastError,
  });

  bool get HasFailures => FailedBatchCount > 0;

  bool get HasPendingWork => SyncedBatchCount > 0 || HasFailures;
}

class TransactionSyncService {
  final TransactionSyncBatchService BatchService;
  final TransactionSyncOrchestrator Orchestrator;
  final GoogleDriveFileUploadService UploadService;
  final CloudSyncSettingsService CloudSettingsService;
  final TransactionSyncDestinationResolver DestinationResolver;

  const TransactionSyncService({
    required this.BatchService,
    required this.Orchestrator,
    required this.UploadService,
    required this.CloudSettingsService,
    required this.DestinationResolver,
  });

  Future<TransactionSyncResult> SyncPendingBatches() async {
    await RepairRemoteBatchDestinations();

    final PreparedBatches = await Orchestrator.PreparePendingBatches();
    var SyncedBatchCount = 0;
    var FailedBatchCount = 0;
    String? LastError;

    for (final PreparedBatch in PreparedBatches) {
      final BatchResult = await _SyncPreparedBatch(PreparedBatch);
      if (BatchResult.HasFailures) {
        FailedBatchCount++;
        LastError = BatchResult.LastError;
      } else if (BatchResult.SyncedBatchCount > 0) {
        SyncedBatchCount++;
      }
    }

    return TransactionSyncResult(
      SyncedBatchCount: SyncedBatchCount,
      FailedBatchCount: FailedBatchCount,
      LastError: LastError,
    );
  }

  Future<void> RepairRemoteBatchDestinations() async {
    final CloudSettings = await CloudSettingsService.GetSettings();
    final TransactionLogsFolderID = DestinationResolver.ResolveFolderID(
      DestinationName: 'transaction logs',
      SettingsFolderID: CloudSettings.TransactionLogsFolderID,
      RootFolderID: CloudSettings.RootFolderID,
      ParentFolderID: CloudSettings.ParentFolderID,
    );
    final EodLogsFolderID = DestinationResolver.ResolveFolderID(
      DestinationName: 'EOD logs',
      SettingsFolderID: CloudSettings.EodLogsFolderID,
      RootFolderID: CloudSettings.RootFolderID,
      ParentFolderID: CloudSettings.ParentFolderID,
    );
    final Batches = await BatchService.GetBatchesWithRemoteFiles();

    for (final Batch in Batches) {
      if (_HasValue(Batch.RemoteFileID)) {
        await UploadService.MoveToFolder(
          RemoteFileID: Batch.RemoteFileID!,
          ParentFolderID: TransactionLogsFolderID,
        );
      }
      if (_HasValue(Batch.RemoteTextFileID)) {
        await UploadService.MoveToFolder(
          RemoteFileID: Batch.RemoteTextFileID!,
          ParentFolderID: TransactionLogsFolderID,
        );
      }
      if (_HasValue(Batch.EodRemoteFileID)) {
        await UploadService.MoveToFolder(
          RemoteFileID: Batch.EodRemoteFileID!,
          ParentFolderID: EodLogsFolderID,
        );
      }
      if (_HasValue(Batch.EodRemoteTextFileID)) {
        await UploadService.MoveToFolder(
          RemoteFileID: Batch.EodRemoteTextFileID!,
          ParentFolderID: EodLogsFolderID,
        );
      }

      await BatchService.UpdateFolderDestinations(
        BatchID: Batch.ID,
        TransactionLogsFolderID: TransactionLogsFolderID,
        EodLogsFolderID: EodLogsFolderID,
      );
    }
  }

  Future<TransactionSyncResult> SyncBatch({required int BatchID}) async {
    final PreparedBatch = await Orchestrator.PrepareBatchByID(BatchID: BatchID);
    if (PreparedBatch == null) {
      return const TransactionSyncResult(
        SyncedBatchCount: 0,
        FailedBatchCount: 0,
      );
    }

    return _SyncPreparedBatch(PreparedBatch);
  }

  Future<TransactionSyncResult> _SyncPreparedBatch(
    PreparedTransactionBatch PreparedBatch,
  ) async {
    final IsClaimed = await BatchService.ClaimBatch(
      BatchID: PreparedBatch.Batch.ID,
    );
    if (!IsClaimed) {
      return const TransactionSyncResult(
        SyncedBatchCount: 0,
        FailedBatchCount: 0,
      );
    }

    try {
      final CloudSettings = await CloudSettingsService.GetSettings();
      final TransactionLogsFolderID = DestinationResolver.ResolveFolderID(
        DestinationName: 'transaction logs',
        SettingsFolderID: CloudSettings.TransactionLogsFolderID,
        RootFolderID: CloudSettings.RootFolderID,
        ParentFolderID: CloudSettings.ParentFolderID,
      );
      final EodLogsFolderID = DestinationResolver.ResolveFolderID(
        DestinationName: 'EOD logs',
        SettingsFolderID: CloudSettings.EodLogsFolderID,
        RootFolderID: CloudSettings.RootFolderID,
        ParentFolderID: CloudSettings.ParentFolderID,
      );
      await BatchService.UpdateFolderDestinations(
        BatchID: PreparedBatch.Batch.ID,
        TransactionLogsFolderID: TransactionLogsFolderID,
        EodLogsFolderID: EodLogsFolderID,
      );

      final UploadedPrimaryTransaction = await UploadService.UploadOrUpdate(
        LocalFile: PreparedBatch.TransactionPrimaryFile,
        FileName: PreparedBatch.Batch.FileName,
        ContentType: _ContentType(PreparedBatch.Batch.FileName),
        ParentFolderID: TransactionLogsFolderID,
        RemoteFileID: PreparedBatch.Batch.RemoteFileID,
      );
      final PrimaryTransactionFileID = _RequireFileID(
        UploadedPrimaryTransaction,
      );
      await BatchService.SaveRemoteFileID(
        BatchID: PreparedBatch.Batch.ID,
        RemoteFileID: PrimaryTransactionFileID,
      );

      final TextFileName = PreparedBatch.Batch.TextFileName;
      if (TextFileName == null || TextFileName.isEmpty) {
        throw StateError('The selected sync batch has no CSV file name.');
      }

      final UploadedTransactionCsv = await UploadService.UploadOrUpdate(
        LocalFile: PreparedBatch.TransactionCsvFile,
        FileName: TextFileName,
        ContentType: _ContentType(TextFileName),
        ParentFolderID: TransactionLogsFolderID,
        RemoteFileID: PreparedBatch.Batch.RemoteTextFileID,
      );
      final TransactionCsvFileID = _RequireFileID(UploadedTransactionCsv);
      await BatchService.SaveRemoteFileID(
        BatchID: PreparedBatch.Batch.ID,
        RemoteTextFileID: TransactionCsvFileID,
      );

      final EodFileName = PreparedBatch.Batch.EodFileName;
      final EodTextFileName = PreparedBatch.Batch.EodTextFileName;
      if (EodFileName == null || EodFileName.isEmpty) {
        throw StateError(
          'The selected sync batch has no EOD workbook file name.',
        );
      }
      if (EodTextFileName == null || EodTextFileName.isEmpty) {
        throw StateError('The selected sync batch has no EOD CSV file name.');
      }

      final UploadedPrimaryEod = await UploadService.UploadOrUpdate(
        LocalFile: PreparedBatch.EodPrimaryFile,
        FileName: EodFileName,
        ContentType: _ContentType(EodFileName),
        ParentFolderID: EodLogsFolderID,
        RemoteFileID: PreparedBatch.Batch.EodRemoteFileID,
      );
      final PrimaryEodFileID = _RequireFileID(UploadedPrimaryEod);
      await BatchService.SaveRemoteFileID(
        BatchID: PreparedBatch.Batch.ID,
        EodRemoteFileID: PrimaryEodFileID,
      );

      final UploadedEodCsv = await UploadService.UploadOrUpdate(
        LocalFile: PreparedBatch.EodCsvFile,
        FileName: EodTextFileName,
        ContentType: _ContentType(EodTextFileName),
        ParentFolderID: EodLogsFolderID,
        RemoteFileID: PreparedBatch.Batch.EodRemoteTextFileID,
      );
      final EodCsvFileID = _RequireFileID(UploadedEodCsv);
      await BatchService.SaveRemoteFileID(
        BatchID: PreparedBatch.Batch.ID,
        EodRemoteTextFileID: EodCsvFileID,
      );

      await BatchService.MarkBatchUploaded(
        BatchID: PreparedBatch.Batch.ID,
        Checksum: PreparedBatch.TransactionPrimaryChecksum,
        TextChecksum: PreparedBatch.TransactionCsvChecksum,
        EodChecksum: PreparedBatch.EodPrimaryChecksum,
        EodTextChecksum: PreparedBatch.EodCsvChecksum,
        RemoteFileID: PrimaryTransactionFileID,
        RemoteTextFileID: TransactionCsvFileID,
        EodRemoteFileID: PrimaryEodFileID,
        EodRemoteTextFileID: EodCsvFileID,
      );

      return const TransactionSyncResult(
        SyncedBatchCount: 1,
        FailedBatchCount: 0,
      );
    } catch (CaughtError) {
      final FailureMessage = _FormatError(CaughtError);
      await BatchService.MarkBatchFailed(
        BatchID: PreparedBatch.Batch.ID,
        ErrorMessage: FailureMessage,
      );

      return TransactionSyncResult(
        SyncedBatchCount: 0,
        FailedBatchCount: 1,
        LastError: FailureMessage,
      );
    }
  }

  String _RequireFileID(Drive.File UploadedFile) {
    final String? FileID = UploadedFile.id;
    if (FileID == null || FileID.isEmpty) {
      throw StateError('Google Drive returned an uploaded file without an ID.');
    }

    return FileID;
  }

  String _FormatError(Object Error) {
    return Error.toString().replaceFirst('Exception: ', '').trim();
  }

  bool _HasValue(String? Value) => Value != null && Value.trim().isNotEmpty;

  String _ContentType(String FileName) {
    final LowerName = FileName.toLowerCase();
    if (LowerName.endsWith('.pdf')) {
      return 'application/pdf';
    }
    if (LowerName.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    if (LowerName.endsWith('.csv')) {
      return 'text/csv';
    }
    return 'text/plain';
  }
}
