import { polling } from '../../app/config';
import { useEffect, useState } from 'react';
import { Button } from '../../shared/ui/index';
import { ConfirmDialog } from '../../shared/ui/Dialog';
import { InviteCodePanel } from '../../features/rooms/components/Rooms';
import { LobbyRoster } from '../../features/rooms/components/Lobby';
import { gamesApi } from '../../features/game/api/gameApi';
import { roomsApi } from '../../features/rooms/api/roomsApi';
import { navigate, useRemote, useSession } from '../../app/runtime';
import { Message } from '../../app/shared/Feedback';
import { Loading } from '../../app/shared/Feedback';
import { Failure } from '../../app/shared/Feedback';
import { PageLayout } from '../../app/layout/PageLayout';
import { GameOnboarding } from '../../features/game/components/GameOnboarding';
import { artwork } from '../../features/cards/artwork.generated';
import { hasSeenOnboarding, markOnboardingSeen } from '../../features/game/model/onboarding';

export function LobbyPage({ id }: { id: number }) {
  const session = useSession(),
    state = useRemote(`lobby-${id}`, (signal) => gamesApi.state(id, signal), polling.gameMs),
    [leave, setLeave] = useState(false),
    [guide, setGuide] = useState(false);
  useEffect(() => {
    if (state.data?.mode === 'shared_table') navigate(`/games/${id}/controller`, true);
    else if (state.data?.status === 'active') navigate(`/games/${id}`, true);
    else if (state.data?.status === 'finished') navigate(`/games/${id}/result`, true);
  }, [id, state.data?.mode, state.data?.status]);
  const userId = session.user?.id;
  useEffect(() => {
    if (state.data?.mode === 'shared_table' || state.data?.status !== 'waiting') return;
    const board = new Image();
    board.fetchPriority = 'low';
    board.src = artwork.courtyard;
  }, [state.data?.mode, state.data?.status]);
  useEffect(() => {
    if (state.data?.status === 'waiting' && userId != null && !hasSeenOnboarding(userId)) {
      setGuide(true);
    }
  }, [id, state.data?.status, userId]);
  const game = state.data;
  return (
    <PageLayout
      title="Лобби"
      actions={
        <div className="page-heading-actions">
          <Button onClick={() => setGuide(true)}>Как играть</Button>
          <Button onClick={() => setLeave(true)} disabled={state.busy}>
            Покинуть комнату
          </Button>
        </div>
      }
    >
      {state.error && <Failure message={state.error} retry={state.reload} />}{' '}
      {state.commandError && <Message error>{state.commandError}</Message>}
      {!game ? (
        !state.error && <Loading />
      ) : game.status === 'cancelled' ? (
        <Message>Комната закрыта.</Message>
      ) : (
        <>
          <InviteCodePanel code={game.joinCode} />
          {game.actionSeconds != null && game.reactionSeconds != null && (
            <p className="field__hint">
              Время на действие — {game.actionSeconds} с, на ответ — {game.reactionSeconds} с.
            </p>
          )}
          <section className="app-section">
            <h2>
              Игроки {game.playerCount}/{game.maxPlayers}
            </h2>
            <LobbyRoster
              maxPlayers={game.maxPlayers}
              players={game.players.map((p) => ({
                userId: String(p.userId),
                name: p.name,
                isHost: p.userId === game.hostUserId,
                isCurrentUser: p.userId === session.user?.id,
              }))}
            />
          </section>
          <section className="app-start">
            <div>
              <h2>{game.playerCount >= 4 ? 'Можно начинать' : 'Ждём участников'}</h2>
              <p>
                {game.playerCount < 4
                  ? `Для старта нужно ещё ${4 - game.playerCount}.`
                  : game.hostUserId === session.user?.id
                    ? 'Минимум четыре игрока уже в комнате.'
                    : 'Ожидаем запуска хостом.'}{' '}
                При заполнении партия запустится автоматически.
              </p>
            </div>
            {game.hostUserId === session.user?.id && (
              <Button
                variant="primary"
                disabled={state.busy || game.playerCount < 4 || !!state.error}
                onClick={() => void state.mutate(() => roomsApi.start(id))}
              >
                Начать игру
              </Button>
            )}
          </section>
        </>
      )}
      <ConfirmDialog
        open={leave}
        title="Покинуть комнату?"
        description="Вы выйдете из лобби. Если вы хост, права перейдут другому участнику."
        confirmLabel="Покинуть"
        danger
        loading={state.busy}
        onClose={() => setLeave(false)}
        onConfirm={async () => {
          if (state.busy) return;
          const ok = await state.mutate(() => roomsApi.leave(id));
          if (ok) navigate('/games');
          setLeave(false);
        }}
      />
      <GameOnboarding
        open={guide}
        onClose={() => {
          if (session.user) markOnboardingSeen(session.user.id);
          setGuide(false);
        }}
      />
    </PageLayout>
  );
}
