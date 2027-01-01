import { useEffect, useRef, useState } from 'react';
import { Maximize, Minimize } from 'lucide-react';
import { AppLogo } from '../../app/layout/AppLogo';
import { polling } from '../../app/config';
import { useRemote, useSeconds } from '../../app/runtime';
import { Failure, Loading, Message } from '../../app/shared/Feedback';
import { Link } from '../../app/shared/Link';
import { artwork } from '../../features/cards/artwork.generated';
import { GameCardBack, GameCardFace } from '../../features/cards/components/GameCardFace';
import { sharedTableApi } from '../../features/game/api/sharedTableApi';
import { TableInvitation } from '../../features/game/components/TableInvitation';
import { cardFace } from '../../features/game/model/selectors';
import { roomsApi } from '../../features/rooms/api/roomsApi';
import { Button, IconButton } from '../../shared/ui';
import './SharedTable.css';

const phases = {
  recover: 'Восстановление',
  draw: 'Добор карт',
  play: 'Розыгрыш карт',
  waiting_reaction: 'Ожидание ответа',
  discard: 'Сброс карт',
  finished: 'Партия завершена',
};

export function SharedTablePage({ id }: { id: number }) {
  const table = useRef<HTMLElement>(null);
  const [fullscreen, setFullscreen] = useState(false);
  const remote = useRemote(
    `table-${id}`,
    (signal) => sharedTableApi.state(id, signal),
    polling.gameMs,
  );
  const game = remote.data;
  const active = game?.status === 'active' ? game : null;
  const seconds = useSeconds(
    active?.responding?.secondsRemaining ?? active?.turn?.secondsRemaining,
    remote.receivedAt,
  );
  useEffect(() => {
    const onChange = () => setFullscreen(!!document.fullscreenElement);
    document.addEventListener('fullscreenchange', onChange);
    return () => document.removeEventListener('fullscreenchange', onChange);
  }, []);
  const toggleFullscreen = async () => {
    if (document.fullscreenElement) await document.exitFullscreen();
    else await table.current?.requestFullscreen();
  };
  if (!game) {
    return (
      <main className="app-page">
        {remote.error ? <Failure message={remote.error} retry={remote.reload} /> : <Loading />}
      </main>
    );
  }
  return (
    <main className="shared-table" ref={table}>
      <img
        className="shared-table__background"
        src={artwork.courtyard}
        alt=""
        fetchPriority="high"
      />
      <header className="shared-table__header">
        <AppLogo />
        {active?.turn && (
          <div className="shared-table__turn">
            <span>
              Ход {active.turn.number} · {phases[active.turn.phase]}
            </span>
            <strong>{active.turn.playerName}</strong>
          </div>
        )}
        {document.fullscreenEnabled && (
          <IconButton
            icon={fullscreen ? Minimize : Maximize}
            label={fullscreen ? 'Выйти из полноэкранного режима' : 'На весь экран'}
            onClick={() => void toggleFullscreen().catch(() => undefined)}
          />
        )}
      </header>
      {remote.error && <Message error>Переподключаемся. {remote.error}</Message>}
      {remote.commandError && <Message error>{remote.commandError}</Message>}
      {game.status === 'waiting' && (
        <div className="shared-table__lobby">
          <TableInvitation code={game.joinCode} />
          <section aria-label="Готовность игроков">
            <h2>
              Готовы {game.players.filter((player) => player.ready).length} из {game.players.length}
            </h2>
            <ol className="shared-table__roster">
              {Array.from({ length: game.maxPlayers }, (_, i) => {
                const player = game.players.find((item) => item.seat === i + 1);
                return (
                  <li key={i}>
                    <strong>{player?.name ?? 'Свободное место'}</strong>
                    <span>
                      {player ? (player.ready ? 'Готов' : 'Подключает телефон') : 'Ждём игрока'}
                    </span>
                  </li>
                );
              })}
            </ol>
          </section>
          <p>
            Действие — {game.actionSeconds} с · Ответ — {game.reactionSeconds} с
          </p>
          <Button
            variant="primary"
            disabled={
              remote.busy ||
              !!remote.error ||
              game.players.length < 4 ||
              game.players.some((player) => !player.ready)
            }
            onClick={() => void remote.mutate(() => roomsApi.start(id))}
          >
            Начать игру
          </Button>
        </div>
      )}
      {active && (
        <section className="shared-table__play" aria-label="Ход партии">
          <aside className="shared-table__piles" aria-label="Колода и сброс">
            <figure>
              <GameCardBack size="seat" />
              <figcaption>Колода</figcaption>
            </figure>
            <figure>
              <GameCardBack size="seat" />
              <figcaption>Сброс</figcaption>
            </figure>
          </aside>
          <div className="shared-table__cards">
            {active.played && (
              <figure key={active.played.eventId}>
                <GameCardFace {...cardFace(active.played)} size="hand" />
                <figcaption>
                  {active.played.sourceName}
                  {active.played.targetName ? ` → ${active.played.targetName}` : ''}
                </figcaption>
              </figure>
            )}
            {active.response?.card && (
              <figure key={`reply-${active.played?.eventId}-${active.response.playerName}`}>
                <GameCardFace {...cardFace(active.response.card)} size="hand" />
                <figcaption>{active.response.playerName}</figcaption>
              </figure>
            )}
          </div>
          <footer className="shared-table__status">
            {active.responding ? (
              <span>Ответ · {active.responding.playerName}</span>
            ) : active.response?.choice === 'accept' ? (
              <span>{active.response.playerName} принял эффект</span>
            ) : null}
            {seconds != null && <strong>{seconds} с</strong>}
          </footer>
        </section>
      )}
      {(game.status === 'finished' || game.status === 'cancelled') && (
        <div className="shared-table__lobby">
          <h1>{game.status === 'finished' ? 'Партия завершена' : 'Комната закрыта'}</h1>
          {game.status === 'finished' && <p>Результаты доступны на телефонах.</p>}
          <Link className="text-link" to="/games">
            К списку игр
          </Link>
        </div>
      )}
    </main>
  );
}
