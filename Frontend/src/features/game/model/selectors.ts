import type { Card, GameState, Player, Role } from '../api/contracts';
import { cardCatalog } from '../../cards/cardCatalog';
import type { GameCardFaceProps } from '../../cards/components/GameCardFace';
export function cardFace(
  card: Pick<Card, 'effectCode' | 'name'> & Partial<Card>,
): GameCardFaceProps {
  const known = cardCatalog.find((item) => item.code === card.effectCode);
  return {
    ...known,
    kind: card.type ?? known?.kind ?? 'action',
    name: known?.name ?? card.name,
    image: known?.image ?? '/figma/pattern.svg',
    statistics:
      card.type === 'weapon' && card.attackDifficulty != null && card.wounds != null
        ? [
            {
              icon: 'range',
              value: card.attackDifficulty,
              label: `Максимальная сложность: ${card.attackDifficulty}`,
            },
            { icon: 'damage', value: card.wounds, label: `Раны: ${card.wounds}` },
          ]
        : known?.statistics,
  };
}
export function characterFace(player: Player): GameCardFaceProps {
  const known = cardCatalog.find((card) => card.code === player.characterCode);
  return {
    ...known,
    kind: 'character',
    name: known?.name ?? player.characterName ?? 'Персонаж',
    image: known?.image ?? '/figma/pattern.svg',
    detail: known?.detail ?? player.abilityDescription ?? undefined,
  };
}
export function roleFace(role: Role, variant?: string | null): GameCardFaceProps {
  const known = cardCatalog.find((card) => card.code === role)!;
  return {
    ...known,
    detail:
      role === 'ninja' && variant
        ? `${known.detail} ${variant === 'large_star' ? 'Большой знак: множитель 2 в партии на четверых.' : 'Малый знак: множитель 1.'}`
        : known.detail,
  };
}
export const harmless = (player: Player) => player.resilience === 0 || player.handCount === 0;
export function weaponDistance(game: GameState, target: Player): number | null {
  const ranked = game.players
    .filter((player) => !harmless(player))
    .sort((a, b) => a.seatPosition - b.seatPosition);
  const actor = ranked.findIndex((player) => player.playerId === game.me.playerId);
  const other = ranked.findIndex((player) => player.playerId === target.playerId);
  if (actor < 0 || other < 0) return null;
  const distance = Math.abs(actor - other);
  return Math.min(distance, ranked.length - distance);
}

export function targetReason(game: GameState, card: Card, target: Player): string | null {
  if (target.playerId === game.me.playerId) return 'Нельзя выбрать себя';
  if (card.type === 'weapon') {
    if (harmless(target)) return 'Обескровлен — недоступен для оружия';
    if (game.me.characterCode === 'kojiro') return null;
    const distance = weaponDistance(game, target);
    if (distance == null) return 'Оружие сейчас недоступно';
    const difficulty =
      distance +
      target.table.filter((c) => c.effectCode === 'armor').length +
      (target.characterCode === 'benkei' ? 1 : 0);
    const max =
      card.attackDifficulty ??
      cardCatalog
        .find((c) => c.code === card.effectCode)
        ?.statistics?.find((s) => s.icon === 'range')?.value;
    return max != null && difficulty > max
      ? `Сложность ${difficulty}, оружие допускает ${max}`
      : null;
  }
  if (card.effectCode === 'trick' && target.handCount === 0) return 'В руке нет карт';
  if (card.effectCode === 'geisha' && target.handCount === 0 && target.table.length === 0)
    return 'Нет карт для сброса';
  return null;
}
