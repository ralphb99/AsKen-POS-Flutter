import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class GoogleDriveFolderPickerService {
  static const MethodChannel Channel = MethodChannel(
    'asken_pos/google_drive_picker',
  );

  const GoogleDriveFolderPickerService();

  Future<GoogleDriveFolderSelection?> PickParentFolder({
    String? AccountEmail,
  }) async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError(
        'Google Drive parent-folder selection is currently supported on Android only.',
      );
    }

    final Object? RawSelection = await Channel.invokeMethod<Object?>(
      'PickParentFolder',
      <String, Object?>{'AccountEmail': AccountEmail},
    );
    if (RawSelection == null) {
      return null;
    }
    if (RawSelection is! Map) {
      throw StateError('Google Drive returned an invalid folder selection.');
    }

    final RawFolderID = RawSelection['FolderID'];
    if (RawFolderID is! String || RawFolderID.trim().isEmpty) {
      throw StateError('Google Drive did not return a parent folder ID.');
    }

    final RawFolderName = RawSelection['FolderName'];
    return GoogleDriveFolderSelection(
      FolderID: RawFolderID.trim(),
      FolderName: RawFolderName is String && RawFolderName.trim().isNotEmpty
          ? RawFolderName.trim()
          : null,
    );
  }
}

class GoogleDriveFolderSelection {
  final String FolderID;
  final String? FolderName;

  const GoogleDriveFolderSelection({required this.FolderID, this.FolderName});
}
