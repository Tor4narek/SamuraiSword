import { useEffect, useLayoutEffect, useRef, useState, type RefObject } from 'react';
import { createPortal } from 'react-dom';
import type { GameState } from '../api/contracts';
import { GameIcon } from '../../cards/components/GameIcon';

type Point = { x: number; y: number };
type Resource = 'honor' | 'resilience';
type Particle = {
  id: string;
  resource: Resource;
  kind: 'loss' | 'gain' | 'transfer';
  from: Point;
  to: Point;
  delay: number;
  size: number;
};
type Badge = { id: number; at: Point; resource: Resource; delta: number };
type Batch = { id: number; particles: Particle[]; badges: Badge[]; message: string };
function ResourceParticle({ particle }: { particle: Particle }) {
  const element = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const { from, to, size, kind } = particle;
    const transform = (x: number, y: number, scale: number, rotate: number) =>
      `translate3d(${x - size / 2}px,${y - size / 2}px,0) rotate(${rotate}deg) scale(${scale})`;
    const frames =
      kind === 'transfer'
        ? [
            { transform: transform(from.x, from.y, 1, 0), opacity: 0, offset: 0 },
            { transform: transform(from.x, from.y, 1.1, -12), opacity: 1, offset: 0.08 },
            {
              transform: transform((from.x + to.x) / 2, (from.y + to.y) / 2 - 65, 1.2, 140),
              opacity: 1,
              offset: 0.5,
            },
            { transform: transform(to.x, to.y, 1, 300), opacity: 1, offset: 0.92 },
            { transform: transform(to.x, to.y, 0.7, 360), opacity: 0, offset: 1 },
          ]
        : kind === 'gain'
          ? [
              { transform: transform(from.x, from.y, 0.4, 0), opacity: 0 },
              {
                transform: transform((from.x + to.x) / 2, (from.y + to.y) / 2, 1, 0),
                opacity: 1,
                offset: 0.6,
              },
              { transform: transform(to.x, to.y, 1.15, 0), opacity: 0 },
            ]
          : [
              { transform: transform(from.x, from.y, 1, 0), opacity: 1 },
              { transform: transform(to.x, to.y, 0.35, -25), opacity: 0 },
            ];
    const animation = element.current?.animate(frames, {
      duration: kind === 'transfer' ? 800 : 700,
      delay: particle.delay,
      easing: 'cubic-bezier(.22,.68,.2,1)',
      fill: 'both',
    });
    return () => animation?.cancel();
  }, [particle]);
  return (
    <div
      ref={element}
      className={`resource-particle resource-particle--${particle.kind}`}
      style={{ width: particle.size, height: particle.size }}
    >
      <GameIcon
        name={particle.resource}
        label={particle.resource === 'honor' ? 'Жетон чести' : 'Стойкость'}
      />
    </div>
  );
}
/** Public counter changes retain losses and gains even when their net delta is zero. */
export function ResourceAnimations({
  game,
  boardRef,
}: {
  game: GameState;
  boardRef: RefObject<HTMLDivElement | null>;
}) {
  const cursor = useRef<number | null>(null),
    timers = useRef(new Set<ReturnType<typeof setTimeout>>()),
    animations = useRef<Animation[]>([]);
  const [batches, setBatches] = useState<Batch[]>([]);
  useEffect(() => {
    const activeTimers = timers.current;
    const clear = () => {
      for (const timer of activeTimers) clearTimeout(timer);
      activeTimers.clear();
      for (const animation of animations.current) animation.cancel();
      animations.current = [];
      setBatches([]);
    };
    const hidden = () => {
      if (document.hidden) clear();
    };
    window.addEventListener('resize', clear);
    document.addEventListener('visibilitychange', hidden);
    return () => {
      window.removeEventListener('resize', clear);
      document.removeEventListener('visibilitychange', hidden);
      for (const timer of activeTimers) clearTimeout(timer);
      for (const animation of animations.current) animation.cancel();
    };
  }, []);
  useLayoutEffect(() => {
    const events = game.recentResourceEvents ?? [],
      last = Math.max(0, ...events.map((event) => event.eventId));
    if (cursor.current === null) {
      cursor.current = last;
      return;
    }
    const next = events.filter(
      (event) =>
        event.eventId > cursor.current! &&
        Date.parse(game.serverTime) - Date.parse(event.createdAt) < 10000,
    );
    cursor.current = Math.max(cursor.current, last);
    const board = boardRef.current;
    if (!board || document.hidden || !next.length) return;
    const reduced =
      matchMedia('(prefers-reduced-motion: reduce)').matches ||
      document.documentElement.dataset.reducedMotion === 'true';
    const counter = (id: number, resource: Resource) =>
      board.querySelector<HTMLElement>(`[data-player-id="${id}"] .player-tableau__${resource}`);
    const position = (id: number, resource: Resource): Point | null => {
      const element = counter(id, resource);
      if (!element) return null;
      const box = element.getBoundingClientRect();
      return { x: box.x + box.width / 2, y: box.y + box.height / 2 };
    };
    const transfers = next.filter(
      (event) =>
        event.type === 'honor_transfer' &&
        event.payload.fromPlayerId != null &&
        event.payload.toPlayerId != null &&
        (event.payload.amount ?? 0) > 0,
    );
    const transferred = new Set(
      transfers.flatMap((event) => [event.payload.fromPlayerId!, event.payload.toPlayerId!]),
    );
    const particles: Particle[] = [],
      badges: Badge[] = [],
      messages: string[] = [];
    const track = (animation: Animation | undefined) => {
      if (animation) animations.current.push(animation);
    };
    animations.current = animations.current.filter(
      (animation) => animation.playState !== 'finished' && animation.playState !== 'idle',
    );
    for (const event of next) {
      const { resource, delta } = event.payload;
      if (event.type !== 'resource_change' || !resource || !delta) continue;
      const at = position(event.playerId, resource);
      if (!at) continue;
      const same = badges.filter(
        (badge) => badge.at.x === at.x && badge.resource === resource,
      ).length;
      badges.push({
        id: event.eventId,
        at: { x: at.x, y: at.y - 34 - same * 28 },
        resource,
        delta,
      });
      const name =
        event.playerId === game.me.playerId
          ? 'Вы'
          : (game.players.find((player) => player.playerId === event.playerId)?.name ?? 'Игрок');
      messages.push(
        `${name}: ${delta > 0 ? '+' : ''}${delta} ${resource === 'honor' ? 'чести' : 'стойкости'}`,
      );
      if (reduced) continue;
      const element = counter(event.playerId, resource),
        size = Math.max(18, Math.min(30, element?.getBoundingClientRect().height ?? 24));
      if (delta < 0) {
        track(
          element?.animate(
            [
              { filter: 'brightness(1)' },
              { filter: 'brightness(1.7)' },
              { filter: 'brightness(1)' },
            ],
            { duration: 450, easing: 'ease-out' },
          ),
        );
        if (resource === 'resilience')
          track(
            board
              .querySelector(`[data-player-id="${event.playerId}"] .player-tableau__cards`)
              ?.animate(
                [
                  { transform: 'translateX(0)' },
                  { transform: 'translateX(-5px)' },
                  { transform: 'translateX(5px)' },
                  { transform: 'translateX(-3px)' },
                  { transform: 'translateX(0)' },
                ],
                { duration: 360, easing: 'cubic-bezier(.22,.68,.2,1)' },
              ),
          );
      } else {
        const added = [...(element?.querySelectorAll<HTMLElement>('.game-icon') ?? [])].slice(
          -Math.min(delta, 5),
        );
        added.forEach((icon, index) =>
          track(
            icon.animate(
              [
                { transform: 'scale(.25)', opacity: 0.25 },
                { transform: 'scale(1.35)', opacity: 1, offset: 0.65 },
                { transform: 'scale(1)', opacity: 1 },
              ],
              {
                duration: 500,
                delay:
                  (resource === 'honor' && transferred.has(event.playerId) ? 650 : 0) + index * 90,
                easing: 'cubic-bezier(.2,.8,.2,1)',
                fill: 'backwards',
              },
            ),
          ),
        );
      }
      if (resource === 'honor' && transferred.has(event.playerId)) continue;
      for (let i = 0; i < Math.min(Math.abs(delta), 5); i++)
        particles.push({
          id: `${event.eventId}-${i}`,
          resource,
          kind: delta < 0 ? 'loss' : 'gain',
          from: { x: at.x + (i - 1) * 9, y: at.y + (delta > 0 ? 30 : 0) },
          to: { x: at.x + (i - 1) * 18, y: at.y + (delta < 0 ? -55 : 0) },
          delay: i * 70,
          size,
        });
    }
    if (!reduced)
      for (const event of transfers) {
        const from = position(event.payload.fromPlayerId!, 'honor'),
          to = position(event.payload.toPlayerId!, 'honor');
        if (!from || !to) continue;
        for (let i = 0; i < Math.min(event.payload.amount!, 5); i++)
          particles.push({
            id: `transfer-${event.eventId}-${i}`,
            resource: 'honor',
            kind: 'transfer',
            from,
            to,
            delay: i * 100,
            size: 30,
          });
      }
    if (!badges.length && !particles.length) return;
    const batch = { id: last, particles, badges, message: messages.join(' · ') };
    setBatches((previous) => [...previous, batch].slice(-3));
    const timer = setTimeout(() => {
      setBatches((previous) => previous.filter((item) => item.id !== last));
      timers.current.delete(timer);
    }, 2200);
    timers.current.add(timer);
  }, [game, boardRef]);
  return (
    <>
      {createPortal(
        <div className="resource-layer" aria-hidden="true">
          {batches.flatMap((batch) =>
            batch.particles.map((particle) => (
              <ResourceParticle key={particle.id} particle={particle} />
            )),
          )}
          {batches.flatMap((batch) =>
            batch.badges.map((badge) => (
              <span
                key={badge.id}
                className={`resource-badge resource-badge--${badge.delta > 0 ? 'gain' : 'loss'}`}
                style={{ left: badge.at.x, top: badge.at.y }}
              >
                <GameIcon name={badge.resource} label="" />
                {badge.delta > 0 ? '+' : '−'}
                {Math.abs(badge.delta)}
              </span>
            )),
          )}
        </div>,
        document.body,
      )}
      <span className="sr-only" role="status" aria-live="polite" aria-atomic="true">
        {batches.at(-1)?.message}
      </span>
    </>
  );
}
