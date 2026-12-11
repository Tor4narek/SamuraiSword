import { useState } from 'react';
import { gamesApi } from '../api/gameApi';
import type { GameState } from '../api/contracts';
import { useRemote } from '../../../app/runtime';
import { polling } from '../../../app/config';
import { cardFace } from '../model/selectors';
import { Dialog } from '../../../shared/ui/Dialog';
import { Pagination } from '../../../shared/ui/Pagination';
import { Failure, Loading, Message } from '../../../app/shared/Feedback';

export function GameLog({ game, onClose }: { game: GameState; onClose: () => void }) {
  const [page, setPage] = useState(1),
    events = useRemote(
      `events-${game.gameId}-${page}`,
      (signal) => gamesApi.events(game.gameId, 20, (page - 1) * 20, signal),
      polling.gameMs,
    );
  const labels: Record<string, string> = {
    resource_change: 'Изменение чести или стойкости',
    draw: 'Добор карт',
    wounds: 'Получены раны',
    honor_transfer: 'Передача чести',
    harmless: 'Обескровливание',
    property: 'Выложено свойство',
    weapon: 'Разыграно оружие',
    action: 'Разыграна карта действия',
    discard: 'Сброс карт',
    turn_end: 'Ход завершён',
    turn_start: 'Начало хода',
    card_played: 'Разыграна карта',
    decision: 'Принято решение',
  };
  return (
    <Dialog open title="Журнал партии" onClose={onClose} size="wide">
      {events.error ? (
        <Failure message={events.error} retry={events.reload} />
      ) : !events.data ? (
        <Loading />
      ) : events.data.items.length ? (
        <ol className="game-log">
          {events.data.items.map((event) => (
            <li key={event.id}>
              <time>{new Date(event.createdAt).toLocaleTimeString('ru-RU')}</time>
              <span>
                {game.players.find((p) => p.playerId === event.playerId)?.name ?? 'Игра'} ·{' '}
                {labels[event.type] ?? 'Игровое действие'}
                {event.payload.effectCode
                  ? ` · ${cardFace({ effectCode: event.payload.effectCode, name: event.payload.effectCode }).name}`
                  : ''}
                {event.payload.count != null ? ` · ${event.payload.count}` : ''}
              </span>
            </li>
          ))}
        </ol>
      ) : (
        <Message>Событий пока нет.</Message>
      )}
      {(events.data?.total ?? 0) > 20 && (
        <Pagination page={page} pageCount={Math.ceil(events.data!.total / 20)} onChange={setPage} />
      )}
    </Dialog>
  );
}
