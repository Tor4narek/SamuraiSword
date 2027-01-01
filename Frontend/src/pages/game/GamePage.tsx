import { useEffect, useRef } from 'react';
import type { GameState } from '../../features/game/api/contracts';
import { gamesApi } from '../../features/game/api/gameApi';
import { Failure, Loading } from '../../app/shared/Feedback';
import { navigate, useRemote } from '../../app/runtime';
import { polling } from '../../app/config';
import { LiveBoard } from '../../features/game/components/GameBoard';
import { newerSnapshot } from '../../features/game/model/stateVersion';

export function GamePage({ id }: { id: number }) {
  const lastSnapshot = useRef<GameState | null>(null);
  const remote = useRemote(
    `game-${id}`,
    async (signal) => {
      const started = performance.now();
      const incoming = await gamesApi.state(id, signal);
      if (signal.aborted) return incoming;
      const previous = lastSnapshot.current;
      const current = newerSnapshot(previous, incoming);
      lastSnapshot.current = current;
      window.dispatchEvent(
        new CustomEvent('samurai:sync', {
          detail: {
            gameId: id,
            stateVersion: current.stateVersion,
            roundTripMs: Math.round(performance.now() - started),
            // Server timestamps use the same clock. This includes time until the
            // snapshot was read, including the polling interval and transaction.
            serverStateAgeMs: Math.max(
              0,
              Date.parse(current.snapshotAt) - Date.parse(current.stateChangedAt),
            ),
            changed: previous?.stateVersion !== current.stateVersion,
            stale: current !== incoming,
          },
        }),
      );
      return current;
    },
    polling.gameMs,
  );
  const game = remote.data;
  const priorStatus = useRef<GameState['status'] | null>(null);

  useEffect(() => {
    const previous = priorStatus.current;
    priorStatus.current = game?.status ?? null;
    if (game?.mode === 'shared_table') navigate(`/games/${id}/controller`, true);
    else if (game?.status === 'waiting') navigate(`/games/${id}/lobby`, true);
    else if (game?.status === 'finished') {
      const timer = setTimeout(
        () => navigate(`/games/${id}/result`, true),
        previous === 'active' ? 1800 : 0,
      );
      return () => clearTimeout(timer);
    }
  }, [id, game?.mode, game?.status]);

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

  return game.mode === 'shared_table' ? (
    <Loading />
  ) : (
    <LiveBoard key={id} game={game} remote={remote} />
  );
}
