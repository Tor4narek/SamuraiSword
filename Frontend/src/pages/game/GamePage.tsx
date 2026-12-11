import { useEffect, useRef } from 'react';
import type { GameState } from '../../features/game/api/contracts';
import { gamesApi } from '../../features/game/api/gameApi';
import { Failure, Loading } from '../../app/shared/Feedback';
import { navigate, useRemote } from '../../app/runtime';
import { polling } from '../../app/config';
import { LiveBoard } from '../../features/game/components/GameBoard';

export function GamePage({ id }: { id: number }) {
  const remote = useRemote(`game-${id}`, (signal) => gamesApi.state(id, signal), polling.gameMs);
  const game = remote.data;
  const priorStatus = useRef<GameState['status'] | null>(null);

  useEffect(() => {
    const previous = priorStatus.current;
    priorStatus.current = game?.status ?? null;
    if (game?.status === 'waiting') navigate(`/games/${id}/lobby`, true);
    else if (game?.status === 'finished') {
      const timer = setTimeout(
        () => navigate(`/games/${id}/result`, true),
        previous === 'active' ? 1800 : 0,
      );
      return () => clearTimeout(timer);
    }
  }, [id, game?.status]);

  if (!game) {
    return (
      <main className="app-page">
        {remote.error ? <Failure message={remote.error} retry={remote.reload} /> : <Loading />}
      </main>
    );
  }
  if (game.status === 'cancelled')
    return (
      <main className="app-page">
        <Failure message="Эта комната закрыта." />
      </main>
    );

  return <LiveBoard key={id} game={game} remote={remote} />;
}
