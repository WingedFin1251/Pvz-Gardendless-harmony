import abilityTest from './Ability.test';
import aspectRatioTest from './AspectRatio.test';
import gpNextDiagnosticsTest from './GpNextDiagnostics.test';
import gpNextExportServiceTest from './GpNextExportService.test';
import gpNextFsServiceTest from './GpNextFsService.test';
import gpNextPackageImporterTest from './GpNextPackageImporter.test';
import gpNextPackStoreTest from './GpNextPackStore.test';
import gpNextPathGuardTest from './GpNextPathGuard.test';
import refreshVotePresentationTest from './RefreshVotePresentation.test';

export default function testsuite() {
  abilityTest();
  aspectRatioTest();
  gpNextDiagnosticsTest();
  gpNextExportServiceTest();
  gpNextFsServiceTest();
  gpNextPackageImporterTest();
  gpNextPackStoreTest();
  gpNextPathGuardTest();
  refreshVotePresentationTest();
}
