import 'dart:io';

import 'package:_discoveryapis_commons/_discoveryapis_commons.dart' as Commons;
import 'package:googleapis/drive/v3.dart' as Drive;
import 'package:asken_pos/app/core/features/owner/data/GoogleDriveService.dart';

class GoogleDriveFileUploadService {
  final GoogleDriveService DriveService;

  const GoogleDriveFileUploadService({required this.DriveService});

  Future<Drive.File> UploadOrUpdate({
    required File LocalFile,
    required String FileName,
    required String ContentType,
    required String ParentFolderID,
    String? RemoteFileID,
  }) async {
    final Drive.DriveApi DriveAPI = DriveService.GetDriveAPI();
    final int FileLength = await LocalFile.length();
    final Media = Commons.Media(
      LocalFile.openRead(),
      FileLength,
      contentType: ContentType,
    );
    final Metadata = Drive.File(
      name: FileName,
      parents: RemoteFileID == null ? <String>[ParentFolderID] : null,
    );

    if (RemoteFileID == null) {
      return DriveAPI.files.create(
        Metadata,
        uploadMedia: Media,
        uploadOptions: Commons.UploadOptions.resumable,
        supportsAllDrives: true,
        $fields: 'id,name,mimeType,parents',
      );
    }

    final ExistingMetadata = await DriveAPI.files.get(
      RemoteFileID,
      $fields: 'id,parents',
      supportsAllDrives: true,
    );
    final ExistingParentIDs = ExistingMetadata is Drive.File
        ? ExistingMetadata.parents ?? const <String>[]
        : const <String>[];
    final ShouldAddParent = !ExistingParentIDs.contains(ParentFolderID);
    final ParentsToRemove = ExistingParentIDs.where(
      (FolderID) => FolderID != ParentFolderID,
    ).join(',');

    return DriveAPI.files.update(
      Metadata,
      RemoteFileID,
      uploadMedia: Media,
      uploadOptions: Commons.UploadOptions.resumable,
      addParents: ShouldAddParent ? ParentFolderID : null,
      removeParents: ParentsToRemove.isEmpty ? null : ParentsToRemove,
      supportsAllDrives: true,
      $fields: 'id,name,mimeType,parents',
    );
  }
}
