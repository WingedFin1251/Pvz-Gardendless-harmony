import abilityTest from './Ability.test';
import aspectRatioTest from './AspectRatio.test';
import gpNextFsServiceTest from './GpNextFsService.test';
import gpNextPackStoreTest from './GpNextPackStore.test';
import gpNextPathGuardTest from './GpNextPathGuard.test';
import refreshVotePresentationTest from './RefreshVotePresentation.test';

export default function testsuite() {
  abilityTest();
  aspectRatioTest();
  gpNextFsServiceTest();
  gpNextPackStoreTest();
  gpNextPathGuardTest();
  refreshVotePresentationTest();
}
