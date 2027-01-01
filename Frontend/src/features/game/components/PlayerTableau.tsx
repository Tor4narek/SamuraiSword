import { useEffect, useId, useLayoutEffect, useRef, useState, type CSSProperties } from 'react';
import { createPortal } from 'react-dom';
import { GameCardFace, type GameCardFaceProps } from '../../cards/components/GameCardFace';
import { GameIcon } from '../../cards/components/GameIcon';
import { Dialog } from '../../../shared/ui/Dialog';

type InspectedCard = { id: string; element: HTMLButtonElement };
type TableauProperty = { cardInstanceId: number; face: GameCardFaceProps };
export function PlayerTableau({
  character,
  properties = [],
  role,
  honor,
  resilience,
  self = false,
  inspectable = true,
  layout = 'desktop',
}: {
  character: GameCardFaceProps;
  properties?: readonly TableauProperty[];
  role?: GameCardFaceProps;
  honor: number;
  resilience: number;
  self?: boolean;
  inspectable?: boolean;
  layout?: 'desktop' | 'phone';
}) {
  const [hovered, setHovered] = useState<InspectedCard | null>(null);
  const [position, setPosition] = useState({ left: 0, top: 0 });
  const tooltipRef = useRef<HTMLDivElement>(null);
  const tooltipId = useId();
  const cards: { id: string; card: GameCardFaceProps }[] = [];
  if (self && role) cards.push({ id: 'role', card: role });
  cards.push(
    ...properties.map(({ cardInstanceId, face }) => ({
      id: `property-${cardInstanceId}`,
      card: face,
    })),
  );
  cards.push({ id: 'character', card: character });
  if (role && !self) cards.push({ id: 'role', card: role });
  const active = inspectable ? hovered : null;
  const activeCard = cards.find((item) => item.id === active?.id)?.card;
  const phone = layout === 'phone';
  const close = () => {
    setHovered(null);
  };
  useEffect(() => {
    if (!inspectable) {
      setHovered(null);
    }
  }, [inspectable]);
  useLayoutEffect(() => {
    if (!active || phone) return;
    const place = () => {
      const bounds = active.element.getBoundingClientRect();
      const tip = tooltipRef.current?.getBoundingClientRect();
      const width = tip?.width ?? 220;
      const height = tip?.height ?? 90;
      const gap = 10;
      let left = bounds.right + gap;
      let top = bounds.top;
      if (left + width > window.innerWidth - gap) left = bounds.left - width - gap;
      if (left < gap) {
        left = bounds.left;
        top = bounds.bottom + gap;
      }
      setPosition({
        left: Math.max(gap, Math.min(left, window.innerWidth - width - gap)),
        top: Math.max(gap, Math.min(top, window.innerHeight - height - gap)),
      });
    };
    place();
    window.addEventListener('resize', place);
    window.addEventListener('scroll', place, true);
    return () => {
      window.removeEventListener('resize', place);
      window.removeEventListener('scroll', place, true);
    };
  }, [active, activeCard?.detail, phone]);
  useEffect(() => {
    if (!active) return;
    const dismiss = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setHovered(null);
      }
    };
    document.addEventListener('keydown', dismiss);
    return () => {
      document.removeEventListener('keydown', dismiss);
    };
  }, [active]);
  if (phone) {
    const propertyGroups = new Map<
      string,
      { id: string; face: GameCardFaceProps; count: number }
    >();
    for (const property of properties) {
      const group = propertyGroups.get(property.face.name);
      if (group) group.count += 1;
      else
        propertyGroups.set(property.face.name, {
          id: `property-${property.cardInstanceId}`,
          face: property.face,
          count: 1,
        });
    }
    return (
      <div className="phone-tableau">
        <div className="phone-tableau__identity">
          <div className="phone-tableau__portraits" aria-label="Персонаж и роль">
            {[
              { id: 'character', face: character },
              ...(role ? [{ id: 'role', face: role }] : []),
            ].map(({ id, face }) => (
              <button
                key={id}
                type="button"
                className={`controller-card phone-tableau__${id}`}
                aria-label={`Описание: ${face.name}`}
                onClick={(event) => setHovered({ id, element: event.currentTarget })}
              >
                <GameCardFace {...face} size="seat" />
              </button>
            ))}
          </div>
          <div className="phone-tableau__resources">
            <span>
              <GameIcon name="honor" label="Честь" /> <strong>{honor}</strong>
            </span>
            <span>
              <GameIcon name="resilience" label="Стойкость" /> <strong>{resilience}</strong>
            </span>
          </div>
        </div>
        <section className="phone-tableau__properties" aria-label="Открытые свойства">
          <h3>Свойства</h3>
          {propertyGroups.size === 0 && <p>Пока нет</p>}
          {Array.from(propertyGroups.values(), ({ id, face, count }) => (
            <button
              key={id}
              type="button"
              className="phone-tableau__property"
              onClick={(event) => setHovered({ id, element: event.currentTarget })}
            >
              <span className="phone-tableau__thumbnail" aria-hidden="true">
                <GameCardFace {...face} size="seat" />
              </span>
              <span>{face.name}</span>
              {count > 1 && <strong>×{count}</strong>}
            </button>
          ))}
        </section>
        {activeCard && (
          <Dialog
            open
            title={activeCard.name}
            description={activeCard.detail ?? 'Описание пока недоступно.'}
            onClose={close}
            size="compact"
          >
            <div className="controller-preview">
              <GameCardFace {...activeCard} size="hand" />
            </div>
          </Dialog>
        )}
      </div>
    );
  }
  return (
    <div
      className={`player-tableau${self ? ' player-tableau--self' : ''}`}
      style={
        {
          '--tableau-step': `${Math.min(self ? 44 : 31, ((self ? 257 : 184) - 124) / Math.max(1, cards.length - 1))}px`,
        } as CSSProperties
      }
    >
      <div className="player-tableau__cards" onPointerLeave={() => setHovered(null)}>
        {cards.map(({ id, card }) =>
          inspectable ? (
            <button
              type="button"
              key={id}
              className={`tableau-card tableau-card--${card.kind}${active?.id === id ? ' is-inspected' : ''}`}
              aria-label={`Описание: ${card.name}`}
              aria-describedby={active?.id === id ? tooltipId : undefined}
              onPointerEnter={(event) => setHovered({ id, element: event.currentTarget })}
              onFocus={(event) => setHovered({ id, element: event.currentTarget })}
              onBlur={close}
              onPointerLeave={close}
              onClick={(event) => event.stopPropagation()}
            >
              <GameCardFace {...card} size="seat" />
            </button>
          ) : (
            <div className={`tableau-card tableau-card--${card.kind}`} key={id}>
              <GameCardFace {...card} size="seat" />
            </div>
          ),
        )}
      </div>
      <div className="player-tableau__honor" aria-label={`Честь: ${honor}`}>
        {Array.from({ length: Math.max(0, honor) }, (_, i) => (
          <GameIcon key={i} name="honor" label="Жетон чести" />
        ))}
      </div>
      <div className="player-tableau__resilience" aria-label={`Стойкость: ${resilience}`}>
        {resilience === 0 && (
          <span className="player-tableau__zero">
            <GameIcon name="resilience" value={0} label="Стойкость" />
            <span>Стойкость: 0</span>
          </span>
        )}
        {Array.from({ length: Math.max(0, resilience) }, (_, i) => (
          <GameIcon key={i} name="resilience" label="Жетон стойкости" />
        ))}
      </div>
      {activeCard &&
        createPortal(
          <div
            key={active?.id}
            ref={tooltipRef}
            role="tooltip"
            id={tooltipId}
            className="tableau-tooltip"
            style={position}
          >
            <strong>{activeCard.name}</strong>
            <p>{activeCard.detail ?? 'Описание этой карты пока не добавлено.'}</p>
          </div>,
          document.body,
        )}
    </div>
  );
}
