import 'dart:io';

import 'package:_discoveryapis_commons/_discoveryapis_commons.dart' as Commons;
import 'package:googleapis/drive/v3.dart' as Drive;
import 'package:asken_pos/app/core/features/owner/data/GoogleDriveService.dart';

class GoogleDriveFileUploadService {
  final GoogleDriveService DriveService;

  const GoogleDriveFileUploadService({required this.DriveService});

  Future<Drive.File> MoveToFolder({
    required String RemoteFileID,
    required String ParentFolderID,
  }) async {
    final NormalizedRemoteFileID = RemoteFileID.trim();
    final NormalizedParentFolderID = ParentFolderID.trim();
    if (NormalizedRemoteFileID.isEmpty || NormalizedParentFolderID.isEmpty) {
      throw StateError(
        'Google Drive cannot move a file without both file and folder IDs.',
      );
    }

    return _EnsureFileParent(
      DriveAPI: DriveService.GetDriveAPI(),
      FileID: NormalizedRemoteFileID,
      ParentFolderID: NormalizedParentFolderID,
    );
  }

  Future<Drive.File> UploadOrUpdate({
    required File LocalFile,
    required String FileName,
    required String ContentType,
    required String ParentFolderID,
    String? RemoteFileID,
  }) async {
    final NormalizedParentFolderID = ParentFolderID.trim();
    if (NormalizedParentFolderID.isEmpty) {
      throw StateError(
        'Google Drive upload cannot continue without a destination folder.',
      );
    }

    final Drive.DriveApi DriveAPI = DriveService.GetDriveAPI();
    final int FileLength = await LocalFile.length();
    final Media = Commons.Media(
      LocalFile.openRead(),
      FileLength,
      contentType: ContentType,
    );
    final NormalizedRemoteFileID = RemoteFileID?.trim();
    late Drive.File UploadedFile;

    if (NormalizedRemoteFileID == null || NormalizedRemoteFileID.isEmpty) {
      UploadedFile = await DriveAPI.files.create(
        Drive.File(name: FileName, parents: <String>[NormalizedParentFolderID]),
        uploadMedia: Media,
        uploadOptions: Commons.UploadOptions.resumable,
        supportsAllDrives: true,
        $fields: 'id,name,mimeType,parents',
      );
    } else {
      final Object ExistingMetadata = await DriveAPI.files.get(
        NormalizedRemoteFileID,
        $fields: 'id,parents',
        supportsAllDrives: true,
      );
      final ExistingParentIDs = ExistingMetadata is Drive.File
          ? ExistingMetadata.parents ?? const <String>[]
          : const <String>[];
      final ShouldAddParent = !ExistingParentIDs.contains(
        NormalizedParentFolderID,
      );
      final ParentsToRemove = ExistingParentIDs.where(
        (FolderID) => FolderID != NormalizedParentFolderID,
      ).join(',');

      UploadedFile = await DriveAPI.files.update(
        Drive.File(name: FileName),
        NormalizedRemoteFileID,
        uploadMedia: Media,
        uploadOptions: Commons.UploadOptions.resumable,
        addParents: ShouldAddParent ? NormalizedParentFolderID : null,
        removeParents: ParentsToRemove.isEmpty ? null : ParentsToRemove,
        supportsAllDrives: true,
        $fields: 'id,name,mimeType,parents',
      );
    }

    final String? UploadedFileID = UploadedFile.id;
    if (UploadedFileID == null || UploadedFileID.isEmpty) {
      throw StateError('Google Drive returned an uploaded file without an ID.');
    }

    return _EnsureFileParent(
      DriveAPI: DriveAPI,
      FileID: UploadedFileID,
      ParentFolderID: NormalizedParentFolderID,
    );
  }

  Future<Drive.File> _EnsureFileParent({
    required Drive.DriveApi DriveAPI,
    required String FileID,
    required String ParentFolderID,
  }) async {
    final Object ExistingMetadata = await DriveAPI.files.get(
      FileID,
      $fields: 'id,name,mimeType,parents',
      supportsAllDrives: true,
    );
    if (ExistingMetadata is! Drive.File) {
      throw StateError(
        'Google Drive did not return metadata for the uploaded file.',
      );
    }

    final ExistingParentIDs = ExistingMetadata.parents ?? const <String>[];
    final OtherParentIDs = ExistingParentIDs.where(
      (FolderID) => FolderID != ParentFolderID,
    ).join(',');
    final HasExpectedParent = ExistingParentIDs.contains(ParentFolderID);
    final HasUnexpectedParent = OtherParentIDs.isNotEmpty;

    if (!HasUnexpectedParent && HasExpectedParent) {
      return ExistingMetadata;
    }

    await DriveAPI.files.update(
      Drive.File(),
      FileID,
      addParents: HasExpectedParent ? null : ParentFolderID,
      removeParents: HasUnexpectedParent ? OtherParentIDs : null,
      supportsAllDrives: true,
      $fields: 'id,name,mimeType,parents',
    );

    final Object VerifiedMetadata = await DriveAPI.files.get(
      FileID,
      $fields: 'id,name,mimeType,parents',
      supportsAllDrives: true,
    );
    if (VerifiedMetadata is! Drive.File ||
        VerifiedMetadata.parents?.contains(ParentFolderID) != true ||
        (VerifiedMetadata.parents ?? const <String>[]).any(
          (FolderID) => FolderID != ParentFolderID,
        )) {
      throw StateError(
        'Google Drive did not place the uploaded file in its destination folder.',
      );
    }

    return VerifiedMetadata;
  }
}
