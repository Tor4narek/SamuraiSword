import { useRef } from 'react';
import { Dialog } from '../../../shared/ui/Dialog';
import { Message } from '../../../app/shared/Feedback';
import { CreateGameForm } from './CreateGameForm';
import { roomsApi } from '../api/roomsApi';
import { navigate, useCommand } from '../../../app/runtime';
import { gamesApi } from '../../game/api/gameApi';
import type { RoomSettings } from '../contracts';

export function CreateGameDialog() {
  const command = useCommand();
  const baseline = useRef<Set<number> | null>(null);
  const recovering = useRef(false);
  const attemptedSettings = useRef<RoomSettings | null>(null);

  const create = async (settings: RoomSettings) => {
    const room = await command.run(async () => {
      const mine = await roomsApi.mine('waiting', 100, 0);
      const previous = attemptedSettings.current;
      if (recovering.current && baseline.current && previous) {
        const created = mine.items.find(
          (room) =>
            !baseline.current!.has(room.gameId) &&
            room.maxPlayers === previous.maxPlayers &&
            (room.mode ?? 'classic') === (previous.mode ?? 'classic') &&
            !!room.isPrivate === previous.isPrivate,
        );
        if (created) {
          const state = await gamesApi.state(created.gameId);
          if (
            state.actionSeconds === previous.actionSeconds &&
            state.reactionSeconds === previous.reactionSeconds
          ) {
            recovering.current = false;
            return created;
          }
        }
      }

      baseline.current = new Set(mine.items.map((room) => room.gameId));
      recovering.current = true;
      attemptedSettings.current = settings;
      const result = await roomsApi.create(settings);
      recovering.current = false;
      return result;
    });

    if (room) navigate(`/games/${room.gameId}/${room.mode === 'shared_table' ? 'table' : 'lobby'}`);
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
        onCreate={(settings) => void create(settings)}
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
