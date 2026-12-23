import { describe, expect, it } from 'vitest';
import type { Card, GameState, Player } from '../api/contracts';
import { targetReason } from './selectors';

const player = (id: number, overrides: Partial<Player> = {}) =>
  ({
    playerId: id,
    seatPosition: id,
    resilience: 5,
    handCount: 3,
    table: [],
    characterCode: null,
    ...overrides,
  }) as Player;
const weapon = { type: 'weapon', effectCode: 'shuriken', attackDifficulty: 1 } as Card;
const state = (players: Player[], characterCode: string | null = null) =>
  ({
    me: { playerId: 1, characterCode },
    players,
  }) as GameState;

describe('targetReason', () => {
  it('rejects self, empty hands, and targets beyond range', () => {
    const players = [player(1), player(2, { handCount: 0 }), player(3), player(4)];
    const game = state(players);
    expect(targetReason(game, weapon, players[0])).toBeTruthy();
    expect(targetReason(game, weapon, players[1])).toBeTruthy();
    expect(targetReason(game, weapon, players[2])).toBeNull();
    expect(targetReason(game, weapon, players[3])).toBeNull();
    const all = [player(1), player(2), player(3), player(4)];
    expect(targetReason(state(all), weapon, all[2])).toContain('Сложность 2');
  });
  it('accounts for armor, character abilities and action target requirements', () => {
    const target = player(2, { characterCode: 'benkei' });
    const players = [player(1), target];
    expect(targetReason(state(players), weapon, target)).toContain('Сложность 2');
    expect(targetReason(state(players, 'kojiro'), weapon, target)).toBeNull();
    const empty = player(2, { handCount: 0, table: [] });
    expect(
      targetReason(state([player(1), empty]), { effectCode: 'trick' } as Card, empty),
    ).toBeTruthy();
    expect(
      targetReason(state([player(1), empty]), { effectCode: 'geisha' } as Card, empty),
    ).toBeTruthy();
  });
});
