import 'package:flutter_test/flutter_test.dart';
import 'package:asken_pos/app/core/features/owner/data/TransactionSyncDestinationResolver.dart';

void main() {
  const Resolver = TransactionSyncDestinationResolver();

  test('uses the current provisioned child folder for legacy batches', () {
    final FolderID = Resolver.ResolveFolderID(
      DestinationName: 'transaction logs',
      SettingsFolderID: 'transaction-logs',
      RootFolderID: 'store-root',
      ParentFolderID: 'selected-parent',
    );

    expect(FolderID, 'transaction-logs');
  });

  test('uses the current child after folder reconfiguration', () {
    final FolderID = Resolver.ResolveFolderID(
      DestinationName: 'EOD logs',
      SettingsFolderID: 'current-eod-logs',
      RootFolderID: 'store-root',
      ParentFolderID: 'selected-parent',
    );

    expect(FolderID, 'current-eod-logs');
  });

  test('rejects a configured destination that is a store container', () {
    expect(
      () => Resolver.ResolveFolderID(
        DestinationName: 'transaction logs',
        SettingsFolderID: 'store-root',
        RootFolderID: 'store-root',
      ),
      throwsStateError,
    );
  });
}
