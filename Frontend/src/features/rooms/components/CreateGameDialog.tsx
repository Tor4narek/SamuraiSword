import { useRef } from 'react';
import { Dialog } from '../../../shared/ui/Dialog';
import { Message } from '../../../app/shared/Feedback';
import { CreateGameForm } from './CreateGameForm';
import { roomsApi } from '../api/roomsApi';
import { navigate, useCommand } from '../../../app/runtime';

export function CreateGameDialog() {
  const command = useCommand();
  const baseline = useRef<Set<number> | null>(null);
  const recovering = useRef(false);

  const create = async (count: 4 | 5 | 6 | 7, isPrivate: boolean) => {
    const room = await command.run(async () => {
      const mine = await roomsApi.mine('waiting', 100, 0);
      if (recovering.current && baseline.current) {
        const created = mine.items.find(
          (room) =>
            !baseline.current!.has(room.gameId) &&
            room.maxPlayers === count &&
            !!room.isPrivate === isPrivate,
        );
        if (created) {
          recovering.current = false;
          return created;
        }
      }

      baseline.current = new Set(mine.items.map((room) => room.gameId));
      recovering.current = true;
      const result = await roomsApi.create(count, isPrivate);
      recovering.current = false;
      return result;
    });

    if (room) navigate(`/games/${room.gameId}/lobby`);
  };

  return (
    <Dialog
      open
      title="Создать игру"
      size="compact"
      dismissible={!command.busy}
      onClose={() => navigate('/games')}
    >
      <CreateGameForm
        showTitle={false}
        pending={command.busy}
        onCreate={(count, isPrivate) => void create(count, isPrivate)}
        onCancel={() => navigate('/games')}
      />
      {command.error && (
        <Message error>
          {command.error} Перед повторной попыткой проверим, появилась ли комната на сервере.
        </Message>
      )}
    </Dialog>
  );
}
