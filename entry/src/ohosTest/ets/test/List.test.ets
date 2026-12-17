import abilityTest from './Ability.test';
import appDirectoryServiceTest from './AppDirectoryService.test';
import appStorageServiceTest from './AppStorageService.test';
import aspectRatioTest from './AspectRatio.test';
import gpNextDiagnosticsTest from './GpNextDiagnostics.test';
import gpNextDispatcherTest from './GpNextDispatcher.test';
import gpNextExportServiceTest from './GpNextExportService.test';
import gpNextFsServiceTest from './GpNextFsService.test';
import gpNextPackageImporterTest from './GpNextPackageImporter.test';
import gpNextPackStoreTest from './GpNextPackStore.test';
import gpNextPathGuardTest from './GpNextPathGuard.test';
import refreshVotePresentationTest from './RefreshVotePresentation.test';
import webSessionTest from './WebSession.test';

export default function testsuite() {
  abilityTest();
  appDirectoryServiceTest();
  appStorageServiceTest();
  aspectRatioTest();
  gpNextDiagnosticsTest();
  gpNextDispatcherTest();
  gpNextExportServiceTest();
  gpNextFsServiceTest();
  gpNextPackageImporterTest();
  gpNextPackStoreTest();
  gpNextPathGuardTest();
  refreshVotePresentationTest();
  webSessionTest();
}
