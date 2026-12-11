import { useRef, useState, type PointerEvent } from 'react';

export type CardDragState<T> = { card: T; x: number; y: number; over: boolean };
type PointerStart<T> = { card: T; x: number; y: number; moved: boolean };

export function useCardDrag<T>({
  hitTest,
  onDrop,
  onMiss,
  onDragStart,
}: {
  hitTest: (card: T, x: number, y: number) => boolean;
  onDrop: (card: T) => void;
  onMiss: (card: T) => void;
  onDragStart?: () => void;
}) {
  const [drag, setDrag] = useState<CardDragState<T> | null>(null);
  const pointer = useRef<PointerStart<T> | null>(null);
  const suppressClickUntil = useRef(0);

  const start = (card: T, event: PointerEvent<HTMLButtonElement>, enabled: boolean) => {
    if (enabled && event.button === 0)
      pointer.current = { card, x: event.clientX, y: event.clientY, moved: false };
  };

  const move = (event: PointerEvent<HTMLButtonElement>) => {
    const origin = pointer.current;
    if (!origin) return;
    if (!origin.moved && Math.hypot(origin.x - event.clientX, origin.y - event.clientY) < 8) return;
    origin.moved = true;
    onDragStart?.();
    event.currentTarget.setPointerCapture(event.pointerId);
    setDrag({
      card: origin.card,
      x: event.clientX,
      y: event.clientY,
      over: hitTest(origin.card, event.clientX, event.clientY),
    });
  };

  const end = (event: PointerEvent<HTMLButtonElement>) => {
    const origin = pointer.current;
    if (origin?.moved) {
      suppressClickUntil.current = Date.now() + 250;
      if (hitTest(origin.card, event.clientX, event.clientY)) onDrop(origin.card);
      else onMiss(origin.card);
    }
    pointer.current = null;
    setDrag(null);
  };

  const cancel = () => {
    pointer.current = null;
    setDrag(null);
  };

  return {
    drag,
    start,
    move,
    end,
    cancel,
    shouldSuppressClick: () => Date.now() <= suppressClickUntil.current,
  };
}
