import { GameListItem } from './Rooms';
import type { Room } from '../contracts';
import { navigate } from '../../../app/runtime';

export function RoomRow({
  room,
  own = false,
  busy = false,
  onJoin,
}: {
  room: Room;
  own?: boolean;
  busy?: boolean;
  onJoin?: (room: Room) => void;
}) {
  return (
    <GameListItem
      game={{
        id: String(room.gameId),
        code: room.joinCode ?? '—',
        players: room.playerCount,
        maxPlayers: room.maxPlayers,
        status: room.status === 'cancelled' ? 'finished' : room.status,
        hostName: room.hostName,
      }}
      disabled={busy}
      actionLabel={own && room.status === 'waiting' ? 'Открыть лобби' : undefined}
      onOpen={() =>
        own
          ? navigate(
              `/games/${room.gameId}${room.status === 'waiting' ? '/lobby' : room.status === 'finished' ? '/result' : ''}`,
            )
          : onJoin?.(room)
      }
    />
  );
}
