import { GameListItem } from './Rooms';
import type { Room } from '../contracts';
import { navigate, useSession } from '../../../app/runtime';
import { Link } from '../../../app/shared/Link';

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
  const session = useSession();
  const shared = own && room.mode === 'shared_table';
  const canOpenTable = shared && room.hostUserId === session.user?.id;
  return (
    <div>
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
        actionLabel={
          shared
            ? 'Открыть управление'
            : own && room.status === 'waiting'
              ? 'Открыть лобби'
              : undefined
        }
        onOpen={() =>
          own
            ? navigate(
                `/games/${room.gameId}${shared ? '/controller' : room.status === 'waiting' ? '/lobby' : room.status === 'finished' ? '/result' : ''}`,
              )
            : onJoin?.(room)
        }
      />
      {canOpenTable && (
        <Link className="text-link" to={`/games/${room.gameId}/table`}>
          Открыть общий стол
        </Link>
      )}
    </div>
  );
}
