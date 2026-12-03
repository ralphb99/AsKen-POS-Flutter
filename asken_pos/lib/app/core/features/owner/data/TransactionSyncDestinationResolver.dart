class TransactionSyncDestinationResolver {
  const TransactionSyncDestinationResolver();

  String ResolveFolderID({
    required String DestinationName,
    required String SettingsFolderID,
    String? RootFolderID,
    String? ParentFolderID,
  }) {
    final ConfiguredFolderID = SettingsFolderID.trim();
    if (ConfiguredFolderID.isEmpty) {
      throw StateError(
        'The Google Drive $DestinationName folder is not configured.',
      );
    }

    final NormalizedRootFolderID = RootFolderID?.trim();
    final NormalizedParentFolderID = ParentFolderID?.trim();
    if (ConfiguredFolderID == NormalizedRootFolderID ||
        ConfiguredFolderID == NormalizedParentFolderID) {
      throw StateError(
        'The configured Google Drive $DestinationName folder points to its '
        'store container instead of its dedicated child folder.',
      );
    }

    return ConfiguredFolderID;
  }
}
