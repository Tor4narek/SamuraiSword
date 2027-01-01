import { useEffect, useRef } from 'react';
import { PageLayout } from '../../app/layout/PageLayout';
import { polling } from '../../app/config';
import { navigate, useRemote } from '../../app/runtime';
import { Failure, Loading, Message } from '../../app/shared/Feedback';
import { Link } from '../../app/shared/Link';
import type { GameState } from '../../features/game/api/contracts';
import { gamesApi } from '../../features/game/api/gameApi';
import { sharedTableApi } from '../../features/game/api/sharedTableApi';
import { MobileController } from '../../features/game/components/MobileController';
import { newerSnapshot } from '../../features/game/model/stateVersion';
import { roomsApi } from '../../features/rooms/api/roomsApi';
import { Button } from '../../shared/ui';
import './SharedTable.css';

export function ControllerPage({ id }: { id: number }) {
  const snapshot = useRef<GameState | null>(null);
  const remote = useRemote(
    `controller-${id}`,
    async (signal) => {
      const incoming = await gamesApi.state(id, signal);
      if (signal.aborted) return incoming;
      const current = newerSnapshot(snapshot.current, incoming);
      snapshot.current = current;
      return current;
    },
    polling.gameMs,
  );
  const game = remote.data;
  useEffect(() => {
    if (game?.mode === 'classic') navigate(`/games/${id}`, true);
    else if (game?.status === 'finished') navigate(`/games/${id}/result`, true);
  }, [game?.mode, game?.status, id]);
  if (!game || game.status === 'finished' || game.mode === 'classic') {
    return (
      <main className="app-page">
        {remote.error ? <Failure message={remote.error} retry={remote.reload} /> : <Loading />}
      </main>
    );
  }

  if (game.status === 'active') {
    return <MobileController game={game} remote={remote} />;
  }
  const leave = async () => {
    if (await remote.mutate(() => roomsApi.leave(id))) navigate('/games', true);
  };
  return (
    <PageLayout title={game.status === 'cancelled' ? 'Комната закрыта' : 'Лобби'}>
      {remote.error && <Message error>Переподключаемся. {remote.error}</Message>}
      {remote.commandError && <Message error>{remote.commandError}</Message>}
      {game.status === 'cancelled' ? (
        <Link to="/games" className="text-link">
          К списку игр
        </Link>
      ) : (
        <section className="controller-lobby">
          <h2>Общий стол · {game.joinCode}</h2>
          <p>
            Действие — {game.actionSeconds} с · Ответ — {game.reactionSeconds} с
          </p>
          <ul>
            {game.players.map((player) => (
              <li key={player.playerId}>
                {player.name}
                {player.playerId === game.me.playerId ? ' · Вы' : ''}
              </li>
            ))}
          </ul>
          {game.controllerReady && <p role="status">Вы готовы. Ожидаем начала партии.</p>}
          <Button
            variant="primary"
            disabled={remote.busy || !!remote.error}
            onClick={() =>
              void remote.mutate(() => sharedTableApi.ready(id, !game.controllerReady))
            }
          >
            {game.controllerReady ? 'Отменить готовность' : 'Готов'}
          </Button>
          <Button disabled={remote.busy} onClick={() => void leave()}>
            Выйти из комнаты
          </Button>
        </section>
      )}
    </PageLayout>
  );
}
