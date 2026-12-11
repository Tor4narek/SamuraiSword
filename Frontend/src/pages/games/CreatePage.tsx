import { CreateGameDialog } from '../../features/rooms/components/CreateGameDialog';
import { GamesScreen } from './GamesPage';

export function CreatePage() {
  return <GamesScreen overlay={<CreateGameDialog />} />;
}
