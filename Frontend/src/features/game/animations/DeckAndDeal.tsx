import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type CSSProperties,
  type RefObject,
} from 'react';
import { createPortal } from 'react-dom';
import { cardCount } from '../../../shared/lib/russianNumbers';
import type { DrawReceipt, GameState } from '../api/contracts';
import { GameCardBack, GameCardFace } from '../../cards/components/GameCardFace';
import { cardFace } from '../model/selectors';

type Point = { x: number; y: number };
type Flight = { id: string; from: Point; to: Point; delay: number; width: number; tilt: number };
type Batch = {
  id: number;
  flights: Flight[];
  receipts: DrawReceipt[];
  badges: { id: number; at: Point; count: number }[];
};
const sources: Record<string, string> = {
  tea_ceremony: 'Чайная церемония',
  rest: 'Передышка',
  tomoe: 'Способность Томоэ',
  turn_draw: 'Начало хода',
  initial_hand: 'Раздача',
};
function FlyingCard({ flight }: { flight: Flight }) {
  const element = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const { from, to, width, tilt } = flight,
      height = width * 1.55;
    const at = (x: number, y: number, angle: number) =>
      `translate3d(${x - width / 2}px,${y - height / 2}px,0) rotate(${angle}deg)`;
    const animation = element.current?.animate(
      [
        { transform: at(from.x, from.y, -6), opacity: 0, offset: 0 },
        { transform: at(from.x, from.y, -6), opacity: 1, offset: 0.08 },
        {
          transform: at((from.x + to.x) / 2, (from.y + to.y) / 2 - 24, tilt),
          opacity: 1,
          offset: 0.52,
        },
        { transform: at(to.x, to.y, 0), opacity: 1, offset: 0.91 },
        { transform: at(to.x, to.y, 0), opacity: 0, offset: 1 },
      ],
      { duration: 650, delay: flight.delay, easing: 'cubic-bezier(.22,.68,.2,1)', fill: 'both' },
    );
    return () => animation?.cancel();
  }, [flight]);
  return (
    <div
      ref={element}
      className="deal-flight"
      style={
        {
          '--flight-width': `${flight.width}px`,
          '--flight-height': `${flight.width * 1.55}px`,
        } as CSSProperties
      }
    >
      <GameCardBack size="hand" />
    </div>
  );
}
/** Animate confirmed draw receipts, not changes in hand size (a played card can hide a draw). */
export function DeckAndDeal({
  game,
  boardRef,
  hiddenDiscardIds = [],
}: {
  game: GameState;
  boardRef: RefObject<HTMLDivElement | null>;
  hiddenDiscardIds?: number[];
}) {
  const deck = useRef<HTMLDivElement>(null),
    cursor = useRef<number | null>(null),
    timers = useRef(new Set<ReturnType<typeof setTimeout>>());
  const [batches, setBatches] = useState<Batch[]>([]);
  useEffect(() => {
    const activeTimers = timers.current;
    const clear = () => {
      for (const timer of activeTimers) clearTimeout(timer);
      activeTimers.clear();
      setBatches([]);
    };
    const visibility = () => {
      if (document.hidden) clear();
    };
    window.addEventListener('resize', clear);
    document.addEventListener('visibilitychange', visibility);
    return () => {
      window.removeEventListener('resize', clear);
      document.removeEventListener('visibilitychange', visibility);
      for (const timer of activeTimers) clearTimeout(timer);
      activeTimers.clear();
    };
  }, []);
  useLayoutEffect(() => {
    const receipts = game.recentDraws ?? [],
      last = Math.max(0, ...receipts.map((item) => item.eventId));
    if (cursor.current === null) {
      cursor.current = last;
      return;
    }
    const next = receipts.filter(
      (item) =>
        item.eventId > cursor.current! &&
        item.count > 0 &&
        Date.parse(game.serverTime) - Date.parse(item.createdAt) < 10000,
    );
    cursor.current = Math.max(cursor.current, last);
    if (!next.length || document.hidden) return;
    const bounds = deck.current?.getBoundingClientRect(),
      board = boardRef.current;
    if (!bounds || !board) return;
    const from = { x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2 },
      width = Math.max(30, Math.min(72, bounds.width));
    const reduced =
      matchMedia('(prefers-reduced-motion: reduce)').matches ||
      document.documentElement.dataset.reducedMotion === 'true';
    const flights: Flight[] = [],
      badges: Batch['badges'] = [];
    for (const item of next) {
      const seat = board
        .querySelector(`[data-player-id="${item.playerId}"]`)
        ?.getBoundingClientRect();
      if (seat)
        badges.push({
          id: item.eventId,
          at: { x: seat.x + seat.width / 2, y: Math.max(64, seat.y - 28) },
          count: item.count,
        });
    }
    // Deal around the table in rounds, with short staggered departures like a card table.
    if (!reduced)
      for (
        let round = 0;
        round < Math.min(20, Math.max(...next.map((item) => item.count)));
        round++
      )
        for (const item of next) {
          if (round >= item.count) continue;
          const seat = board
            .querySelector(`[data-player-id="${item.playerId}"]`)
            ?.getBoundingClientRect();
          const ownHand =
            item.playerId === game.me.playerId
              ? board.querySelector('.board-own-hand__group:last-child')?.getBoundingClientRect()
              : null;
          if (!seat) continue;
          const to = ownHand
            ? { x: ownHand.x + ownHand.width / 2, y: ownHand.y + ownHand.height / 2 }
            : { x: seat.x + seat.width / 2, y: seat.bottom - 10 };
          flights.push({
            id: `${item.eventId}-${round}`,
            from,
            to,
            width,
            delay: flights.length * 100,
            tilt: round % 2 ? 9 : -9,
          });
        }
    const batch = { id: last, flights, receipts: next, badges };
    setBatches((previous) => [...previous, batch].slice(-3));
    const timer = setTimeout(
      () => {
        setBatches((previous) => previous.filter((item) => item.id !== batch.id));
        timers.current.delete(timer);
      },
      Math.max(2800, flights.length * 100 + 1500),
    );
    timers.current.add(timer);
  }, [game, boardRef]);
  return (
    <>
      <div className={`board-piles board-piles--cards${batches.length ? ' is-dealing' : ''}`}>
        <div className="board-deck" aria-label={`Колода: ${cardCount(game.deckCount)}`}>
          <div
            ref={deck}
            className={`board-deck__cards${game.deckCount === 0 ? ' is-empty' : ''}`}
            aria-hidden="true"
          >
            {game.deckCount > 0 ? (
              <>
                <GameCardBack size="hand" />
                <GameCardBack size="hand" />
                <GameCardBack size="hand" />
              </>
            ) : (
              <span>Пусто</span>
            )}
          </div>
          <span>
            Колода <b>{game.deckCount}</b>
          </span>
        </div>
        <div className="board-discard" aria-label={`Сброс: ${cardCount(game.discardCount)}`}>
          <div className="board-discard__cards">
            {game.discardTop && !hiddenDiscardIds.includes(game.discardTop.cardInstanceId) ? (
              <GameCardFace {...cardFace(game.discardTop)} size="hand" />
            ) : (
              <span>Сброс</span>
            )}
          </div>
          <span>
            Сброс <b>{game.discardCount}</b>
          </span>
        </div>
      </div>
      {createPortal(
        <div className="deal-layer" aria-hidden="true">
          {batches.flatMap((batch) =>
            batch.flights.map((flight) => <FlyingCard key={flight.id} flight={flight} />),
          )}
          {batches.flatMap((batch) =>
            batch.badges.map((badge) => (
              <span
                className="deal-badge"
                key={badge.id}
                style={{ left: badge.at.x, top: badge.at.y }}
              >
                +{cardCount(badge.count)}
              </span>
            )),
          )}
        </div>,
        document.body,
      )}
      <div className="deal-announcement" role="status" aria-live="polite" aria-atomic="true">
        {batches
          .at(-1)
          ?.receipts.map(
            (item) =>
              `${sources[item.source] ?? 'Добор'}: ${item.playerId === game.me.playerId ? 'вы' : (game.players.find((player) => player.playerId === item.playerId)?.name ?? 'игрок')} +${item.count}`,
          )
          .join(' · ')}
      </div>
    </>
  );
}
