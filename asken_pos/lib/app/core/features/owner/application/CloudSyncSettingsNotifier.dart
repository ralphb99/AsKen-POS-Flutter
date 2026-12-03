import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:asken_pos/app/core/database/AppDatabase.dart';
import 'package:asken_pos/app/core/features/checkout/data/AppProviders.dart';

final CloudSyncSettingsProvider =
    AsyncNotifierProvider.autoDispose<
      CloudSyncSettingsNotifier,
      CloudSyncSetting
    >(CloudSyncSettingsNotifier.new);

class CloudSyncSettingsNotifier extends AsyncNotifier<CloudSyncSetting> {
  @override
  Future<CloudSyncSetting> build() {
    return ref.read(CloudSyncSettingsServiceProvider).GetSettings();
  }

  Future<void> ChooseParentFolder() async {
    final ExistingSettings = state.asData?.value;
    if (ExistingSettings == null || state.isLoading) {
      return;
    }

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final Selection = await ref
          .read(GoogleDriveFolderPickerServiceProvider)
          .PickParentFolder(AccountEmail: ExistingSettings.FolderOwnerEmail);

      if (Selection == null) {
        return ExistingSettings;
      }

      await ref
          .read(CloudSyncSettingsServiceProvider)
          .SetParentFolder(
            ParentFolderID: Selection.FolderID,
            ParentFolderName: Selection.FolderName,
          );
      return ref.read(CloudSyncSettingsServiceProvider).GetSettings();
    });
  }

  Future<void> UseMyDriveRoot() async {
    final ExistingSettings = state.asData?.value;
    if (ExistingSettings == null || state.isLoading) {
      return;
    }

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref
          .read(CloudSyncSettingsServiceProvider)
          .SetParentFolder(ParentFolderID: null);
      return ref.read(CloudSyncSettingsServiceProvider).GetSettings();
    });
  }
}
