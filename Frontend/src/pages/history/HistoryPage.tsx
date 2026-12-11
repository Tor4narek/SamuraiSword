import { useState } from 'react';
import { Button } from '../../shared/ui/index';
import { roomsApi } from '../../features/rooms/api/roomsApi';
import { navigate, useRemote } from '../../app/runtime';
import { Message } from '../../app/shared/Feedback';
import { Loading } from '../../app/shared/Feedback';
import { Failure } from '../../app/shared/Feedback';
import { PageLayout } from '../../app/layout/PageLayout';
import { LIMIT, Pager } from '../../features/rooms/components/RoomPager';

export function HistoryPage() {
  const [page, setPage] = useState(1),
    games = useRemote(`history-${page}`, (signal) =>
      roomsApi.mine('finished', LIMIT, (page - 1) * LIMIT, signal),
    );
  return (
    <PageLayout title="История игр">
      {games.error ? (
        <Failure message={games.error} retry={games.reload} />
      ) : !games.data ? (
        <Loading />
      ) : games.data.items.length ? (
        games.data.items.map((room) => (
          <article className="game-card" key={room.gameId}>
            <div className="game-card__name">
              <h4>Партия №{room.gameId}</h4>
              <span>
                {room.finishedAt ? new Date(room.finishedAt).toLocaleString('ru-RU') : ''} ·{' '}
                {room.playerCount} игроков
              </span>
            </div>
            <Button onClick={() => navigate(`/games/${room.gameId}/result`)}>Результат</Button>
          </article>
        ))
      ) : (
        <Message>Вы ещё не завершили ни одной партии.</Message>
      )}
      <Pager total={games.data?.total ?? 0} page={page} onChange={setPage} />
    </PageLayout>
  );
}
