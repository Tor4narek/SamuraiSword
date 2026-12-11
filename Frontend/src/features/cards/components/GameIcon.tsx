export type GameIconName =
  'honor' | 'resilience' | 'range' | 'damage' | 'extra-weapon' | 'recover' | 'extra-card';
const icons: Record<GameIconName, string> = {
  honor: '/game-icons/honor.svg',
  resilience: '/game-icons/resilience-shape.svg',
  range: '/figma/range.svg',
  damage: '/figma/damage.svg',
  'extra-weapon': '/game-icons/extra-weapon-base.svg',
  recover: '/game-icons/recover-base.svg',
  'extra-card': '/game-icons/card-plus-base.svg',
};
export function GameIcon({
  name,
  value,
  label,
  className = '',
}: {
  name: GameIconName;
  value?: number;
  label: string;
  className?: string;
}) {
  const number = value ?? (name === 'extra-weapon' || name === 'extra-card' ? 1 : undefined);
  const plus =
    name === 'range' || name === 'extra-weapon' || name === 'extra-card' || name === 'recover';
  return (
    <span
      className={`game-icon game-icon--${name} ${className}`}
      role="img"
      aria-label={value === undefined ? label : `${label}: ${value}`}
    >
      <img src={icons[name]} alt="" draggable={false} />
      {name === 'resilience' && (
        <>
          <img
            className="game-icon__shine game-icon__shine--left"
            src="/game-icons/resilience-shine-left.svg"
            alt=""
          />
          <img
            className="game-icon__shine game-icon__shine--right"
            src="/game-icons/resilience-shine-right.svg"
            alt=""
          />
        </>
      )}
      {name === 'range' && (
        <>
          <img
            className="game-icon__cross game-icon__cross--horizontal"
            src="/game-icons/range-horizontal.svg"
            alt=""
          />
          <img
            className="game-icon__cross game-icon__cross--vertical"
            src="/game-icons/range-vertical.svg"
            alt=""
          />
        </>
      )}
      {(number !== undefined || plus) && (
        <span className="game-icon__value">
          {plus && <span className="game-icon__plus">+</span>}
          {number}
        </span>
      )}
    </span>
  );
}
