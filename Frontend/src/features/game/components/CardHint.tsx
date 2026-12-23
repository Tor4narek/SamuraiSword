import { useCallback, useId, useLayoutEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import type { GameCardFaceProps } from '../../cards/components/GameCardFace';
export function useCardHint() {
  const [active, setActive] = useState<{ element: HTMLElement; card: GameCardFaceProps } | null>(
    null,
  );
  const [position, setPosition] = useState({ left: 0, top: 0 });
  const ref = useRef<HTMLDivElement>(null),
    id = useId();
  useLayoutEffect(() => {
    if (!active) return;
    const place = () => {
      const bounds = active.element.getBoundingClientRect(),
        hand = active.element.closest('.board-own-hand')?.getBoundingClientRect(),
        tip = ref.current?.getBoundingClientRect(),
        width = tip?.width ?? 220,
        height = tip?.height ?? 90;
      let left = hand ? bounds.left + (bounds.width - width) / 2 : bounds.right + 10;
      let top = hand ? hand.top - height - 12 : bounds.top;
      if (hand && top < 10) top = hand.bottom + 12;
      if (!hand && left + width > innerWidth - 10) left = bounds.left - width - 10;
      setPosition({
        left: Math.max(10, Math.min(left, innerWidth - width - 10)),
        top: Math.max(10, Math.min(top, innerHeight - height - 10)),
      });
    };
    place();
    window.addEventListener('resize', place);
    window.addEventListener('scroll', place, true);
    return () => {
      window.removeEventListener('resize', place);
      window.removeEventListener('scroll', place, true);
    };
  }, [active]);
  const hide = useCallback(() => setActive(null), []);
  const show = useCallback(
    (element: HTMLElement, card: GameCardFaceProps) => setActive({ element, card }),
    [],
  );
  return {
    id,
    show,
    hide,
    tooltip: active
      ? createPortal(
          <div ref={ref} role="tooltip" id={id} className="tableau-tooltip" style={position}>
            <strong>{active.card.name}</strong>
            <p>{active.card.detail}</p>
          </div>,
          document.body,
        )
      : null,
  };
}
