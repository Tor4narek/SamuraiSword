import { polling } from '../../app/config';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { CircleHelp, RefreshCw } from 'lucide-react';
import { IconButton } from '../../shared/ui/index';
import { JoinByCodeForm } from '../../features/rooms/components/RoomForms';
import { roomsApi } from '../../features/rooms/api/roomsApi';
import type { Room } from '../../features/rooms/contracts';
import type { Page } from '../../shared/api/contracts';
import { navigate, useCommand, useRemote, useSession } from '../../app/runtime';
import { Message } from '../../app/shared/Feedback';
import { Loading } from '../../app/shared/Feedback';
import { Failure } from '../../app/shared/Feedback';
import { PageLayout } from '../../app/layout/PageLayout';
import { RoomRow } from '../../features/rooms/components/RoomRow';
import { LIMIT } from '../../features/rooms/components/RoomPager';
import { Pager } from '../../features/rooms/components/RoomPager';
import { GameOnboarding } from '../../features/game/components/GameOnboarding';
import { hasSeenOnboarding, markOnboardingSeen } from '../../features/game/model/onboarding';

export function GamesPage() {
  return <GamesScreen />;
}

export function GamesScreen({ overlay }: { overlay?: ReactNode }) {
  const session = useSession(),
    { initial: initialAuth, initialGamesConsumed, consumeInitialGames } = session;
  const [guideOpen, setGuideOpen] = useState(false);
  const guideChecked = useRef(false);
  const [page, setPage] = useState(1),
    [changedPage, setChangedPage] = useState(false),
    [minePage, setMinePage] = useState(1),
    [found, setFound] = useState<Room | null>(null);
  const [loginGames] = useState<Room[] | undefined>(() =>
    initialAuth && !initialGamesConsumed && !initialAuth.gamesLoadFailed
      ? initialAuth.games
      : undefined,
  );
  useEffect(() => {
    if (initialAuth && !initialGamesConsumed) consumeInitialGames();
  }, [consumeInitialGames, initialAuth, initialGamesConsumed]);
  const command = useCommand();
  const initialGames = page === 1 && !changedPage ? loginGames : undefined;
  const initialRooms: Page<Room> | undefined =
    initialGames === undefined
      ? undefined
      : { items: initialGames, limit: LIMIT, offset: 0, total: initialGames.length };
  const skipInitialRoomsLoad = initialGames !== undefined && initialGames.length < LIMIT;
  const rooms = useRemote(
    `rooms-${page}`,
    (signal) => roomsApi.available(LIMIT, (page - 1) * LIMIT, signal),
    polling.listMs,
    initialRooms,
    skipInitialRoomsLoad,
  );
  const mine = useRemote(
    `mine-${minePage}`,
    async (signal) => {
      const [waiting, active] = await Promise.all([
        roomsApi.mine('waiting', LIMIT, (minePage - 1) * LIMIT, signal),
        roomsApi.mine('active', LIMIT, (minePage - 1) * LIMIT, signal),
      ]);
      return { waiting, active };
    },
    polling.listMs,
  );
  useEffect(() => {
    if (guideChecked.current || (!mine.data && !mine.error)) return;
    guideChecked.current = true;
    if (
      mine.data &&
      session.user &&
      !hasSeenOnboarding(session.user.id) &&
      !mine.data.active.items.length
    )
      setGuideOpen(true);
  }, [mine.data, mine.error, session.user]);
  const myRooms = [...(mine.data?.waiting.items ?? []), ...(mine.data?.active.items ?? [])];
  const join = async (room: Room, byCode = false) => {
    const result = await command.run(() =>
      byCode ? roomsApi.joinByCode(room.joinCode) : roomsApi.join(room.gameId),
    );
    if (result) navigate(`/games/${room.gameId}${result.status === 'active' ? '' : '/lobby'}`);
    else {
      void rooms.reload();
      void mine.reload();
    }
  };
  const available = rooms.data?.items ?? (page === 1 ? loginGames : undefined);
  return (
    <PageLayout
      title="Доступные игры"
      actions={
        <div className="page-heading-actions">
          <IconButton icon={CircleHelp} label="Как играть" onClick={() => setGuideOpen(true)} />
          <IconButton
            icon={RefreshCw}
            label="Обновить игры"
            onClick={() => {
              void rooms.reload();
              void mine.reload();
            }}
          />
        </div>
      }
    >
      <p className="app-subtitle">Найдите комнату по коду или присоединитесь к открытой партии.</p>
      <JoinByCodeForm
        loading={command.busy}
        onFind={async (code) => {
          setFound(null);
          const result = await command.run(() => roomsApi.findByCode(code));
          if (result) setFound(result);
        }}
      />
      {command.error && <Message error>{command.error}</Message>}
      {initialAuth?.gamesLoadFailed && !rooms.data && (
        <Message error>Список игр после входа не загрузился. Повторите загрузку.</Message>
      )}
      {found && (
        <section className="app-section">
          <h2>Игра по коду</h2>
          <RoomRow
            room={found}
            own={myRooms.some((r) => r.gameId === found.gameId)}
            busy={command.busy || found.status !== 'waiting'}
            onJoin={(room) => void join(room, true)}
          />
        </section>
      )}
      <section className="app-section">
        <h2>Мои игры</h2>
        {mine.error ? (
          <Failure message={mine.error} retry={mine.reload} />
        ) : mine.loading ? (
          <Loading />
        ) : myRooms.length ? (
          myRooms.map((room) => <RoomRow key={room.gameId} room={room} own />)
        ) : (
          <Message>У вас пока нет ожидающих или активных партий.</Message>
        )}
        <Pager
          total={Math.max(mine.data?.waiting.total ?? 0, mine.data?.active.total ?? 0)}
          page={minePage}
          onChange={setMinePage}
        />
      </section>
      <section className="app-section">
        <h2>Ожидают игроков</h2>
        {rooms.error && <Failure message={rooms.error} retry={rooms.reload} />}{' '}
        {!available ? (
          <Loading />
        ) : available.length ? (
          available.map((room) => (
            <RoomRow
              key={room.gameId}
              room={room}
              own={myRooms.some((r) => r.gameId === room.gameId)}
              busy={command.busy || room.playerCount >= room.maxPlayers}
              onJoin={join}
            />
          ))
        ) : (
          <Message>Открытых комнат пока нет. Создайте свою игру.</Message>
        )}
        <Pager
          total={rooms.data?.total ?? 0}
          page={page}
          onChange={(nextPage) => {
            setChangedPage(true);
            setPage(nextPage);
          }}
        />
      </section>
      {!guideOpen && (mine.data || mine.error) && overlay}
      <GameOnboarding
        open={guideOpen}
        onClose={() => {
          if (session.user) markOnboardingSeen(session.user.id);
          setGuideOpen(false);
        }}
      />
    </PageLayout>
  );
}
