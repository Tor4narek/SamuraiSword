import { useCallback, useEffect, useLayoutEffect, useRef, useState, type RefObject } from 'react';
import { createPortal } from 'react-dom';
import type { Card, GameState } from '../api/contracts';
import { GameCardFace, type GameCardFaceProps } from '../../cards/components/GameCardFace';
import { cardFace } from '../model/selectors';
type TableCard = { key: string; id: number; face: GameCardFaceProps; done: boolean };
export function useTableCards(game: GameState, selected: Card | null) {
  const [cleared, setCleared] = useState<string[]>(() => {
    const effect = game.publicEffect;
    if (!effect) return [];
    return [
      ...(['resolved', 'cancelled'].includes(effect.status) ? [`${effect.effectId}-source`] : []),
      ...effect.decisions
        .filter((d) => d.responseCardCode)
        .map((d) => `${effect.effectId}-response-${d.playerId}-${d.responseCardInstanceId}`),
    ];
  });
  const settle = useCallback(
    (key: string) => setCleared((keys) => (keys.includes(key) ? keys : [...keys.slice(-63), key])),
    [],
  );
  const cards: TableCard[] = [];
  if (selected)
    return {
      cards: [
        {
          key: `preview-${selected.cardInstanceId}`,
          id: selected.cardInstanceId,
          face: cardFace(selected),
          done: false,
        },
      ],
      settle,
    };
  const effect = game.publicEffect,
    source = game.decision ?? effect;
  if (source && effect?.cardType !== 'property') {
    const key = `${effect?.effectId ?? source.cardInstanceId}-source`;
    if (!cleared.includes(key))
      cards.push({
        key,
        id: source.cardInstanceId,
        face: cardFace({ effectCode: source.effectCode, name: source.cardName }),
        done: !game.decision && !!effect && ['resolved', 'cancelled'].includes(effect.status),
      });
  }
  const response = effect?.decisions
    .filter((d) => d.responseCardCode && d.responseCardInstanceId)
    .at(-1);
  if (response) {
    const key = `${effect!.effectId}-response-${response.playerId}-${response.responseCardInstanceId}`;
    if (!cleared.includes(key))
      cards.push({
        key,
        id: response.responseCardInstanceId!,
        face: cardFace({
          effectCode: response.responseCardCode!,
          name: response.responseCardCode!,
        }),
        done: true,
      });
  }
  return { cards, settle };
}
export function TableCardView({
  card,
  boardRef,
  onSettled,
}: {
  card: TableCard;
  boardRef: RefObject<HTMLDivElement | null>;
  onSettled: (key: string) => void;
}) {
  const element = useRef<HTMLDivElement>(null),
    flight = useRef<HTMLDivElement>(null),
    [bounds, setBounds] = useState<DOMRect | null>(null);
  useEffect(() => {
    if (!card.done) return;
    const reduced =
      matchMedia('(prefers-reduced-motion: reduce)').matches ||
      document.documentElement.dataset.reducedMotion === 'true';
    const timer = setTimeout(
      () => {
        const box = element.current?.getBoundingClientRect();
        if (reduced || !box) onSettled(card.key);
        else setBounds(box);
      },
      card.key.endsWith('-source') ? 650 : 350,
    );
    return () => clearTimeout(timer);
  }, [card.done, card.key, onSettled]);
  useLayoutEffect(() => {
    if (!bounds) return;
    const target = boardRef.current
      ?.querySelector('.board-discard__cards')
      ?.getBoundingClientRect();
    if (!target) {
      onSettled(card.key);
      return;
    }
    const animation = flight.current?.animate(
      [
        { transform: `translate3d(${bounds.x}px,${bounds.y}px,0) scale(1)`, opacity: 1 },
        {
          transform: `translate3d(${(bounds.x + target.x) / 2}px,${(bounds.y + target.y) / 2 - 30}px,0) scale(.85) rotate(-8deg)`,
          opacity: 1,
          offset: 0.5,
        },
        {
          transform: `translate3d(${target.x}px,${target.y}px,0) scale(${target.width / bounds.width})`,
          opacity: 1,
        },
      ],
      { duration: 620, easing: 'cubic-bezier(.22,.68,.2,1)', fill: 'both' },
    );
    if (animation) animation.onfinish = () => onSettled(card.key);
    else onSettled(card.key);
    return () => animation?.cancel();
  }, [bounds, card.key, onSettled, boardRef]);
  return (
    <>
      <div
        ref={element}
        data-table-card-id={card.id}
        style={{ visibility: bounds ? 'hidden' : undefined }}
      >
        <GameCardFace {...card.face} size="hand" />
      </div>
      {bounds &&
        createPortal(
          <div
            ref={flight}
            className="card-discard-flight"
            aria-hidden="true"
            style={{ width: bounds.width, height: bounds.height }}
          >
            <GameCardFace {...card.face} size="hand" />
          </div>,
          document.body,
        )}
    </>
  );
}
