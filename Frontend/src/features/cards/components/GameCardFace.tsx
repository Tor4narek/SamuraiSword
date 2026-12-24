import type { CSSProperties, ReactNode } from 'react';
import { GameIcon, type GameIconName } from './GameIcon';
import { artworkBlurs } from '../artwork.generated';

export type GameCardKind = 'character' | 'role' | 'weapon' | 'action' | 'property';
export type CardSize = 'hand' | 'seat' | 'preview';
export type CardArtLayout = 'cover' | 'contain' | 'role' | 'focus';
export type CardStatistic = { icon: GameIconName; value?: number; label: string };
const labels: Record<GameCardKind, string> = {
  character: 'Персонаж',
  role: 'Роль',
  weapon: 'Оружие',
  action: 'Действие',
  property: 'Свойство',
};
export type GameCardFaceProps = {
  kind: GameCardKind;
  name: string;
  image: string;
  detail?: string;
  size?: CardSize;
  artLayout?: CardArtLayout;
  statistics?: readonly CardStatistic[];
  children?: ReactNode;
  artPosition?: string;
  artScale?: number;
};

export function GameCardFace({
  kind,
  name,
  image,
  detail,
  size = 'preview',
  artLayout = kind === 'role' ? 'role' : 'cover',
  statistics = [],
  children,
  artPosition = '50% 50%',
  artScale = 1,
}: GameCardFaceProps) {
  const blurImage = artworkBlurs[image];
  return (
    <div
      className={`sword-card sword-card--${kind} sword-card--${size}${name.length > 11 ? ' sword-card--long-title' : ''}`}
      style={{ '--art-position': artPosition, '--art-scale': artScale } as CSSProperties}
      role="group"
      aria-label={`${labels[kind]}: ${name}`}
    >
      <div className={`sword-card__art sword-card__art--${artLayout}`}>
        <img
          className="sword-card__foreground"
          src={image}
          alt=""
          loading={size === 'preview' ? 'lazy' : 'eager'}
          decoding="async"
          draggable={false}
        />
      </div>
      <div className={`sword-card__blur${blurImage ? ' sword-card__blur--optimized' : ''}`} aria-hidden="true">
        <img src={blurImage ?? image} alt="" loading={size === 'preview' ? 'lazy' : 'eager'} decoding="async" draggable={false} />
      </div>
      <div className="sword-card__statistics">
        {statistics.map((stat, index) => (
          <GameIcon
            key={`${stat.icon}-${index}`}
            name={stat.icon}
            value={stat.value}
            label={stat.label}
          />
        ))}
      </div>
      <div className="sword-card__caption">
        <strong>{name}</strong>
        {children}
      </div>
      {detail && <span className="sr-only">{detail}</span>}
    </div>
  );
}

export function GameCardBack({ size = 'preview' }: { kind?: GameCardKind; size?: CardSize }) {
  return (
    <div
      className={`sword-card sword-card--back sword-card--${size}`}
      role="img"
      aria-label="Скрытая карта"
    >
      <img className="sword-card__pattern" src="/figma/pattern.svg" alt="" />
      <div className="sword-card__logo" aria-hidden="true">
        <img src="/figma/sword.png" alt="" />
        <span>
          МЕЧ
          <br />
          САМУРАЯ
        </span>
      </div>
    </div>
  );
}
export { GameCardFace as CardFace, GameCardBack as CardBack };
