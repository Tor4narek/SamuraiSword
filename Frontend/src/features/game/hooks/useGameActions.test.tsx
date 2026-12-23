import { act, renderHook } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import type { Card, GameState } from '../api/contracts';
import { useCardSelection } from './useCardSelection';
import { useGameActions } from './useGameActions';

const card = {
  cardInstanceId: 10,
  type: 'weapon',
  effectCode: 'shuriken',
  attackDifficulty: 1,
} as Card;

function setup(targetCharacter: string | null) {
  const game = {
    me: { playerId: 1, hand: [card], weaponLimit: 1 },
    turn: { weaponsPlayed: 0 },
    requiresResponse: false,
    players: [
      { playerId: 1, seatPosition: 1, resilience: 5, handCount: 1, table: [] },
      {
        playerId: 2,
        seatPosition: 2,
        resilience: 5,
        handCount: 2,
        table: [],
        characterCode: targetCharacter,
      },
    ],
  } as unknown as GameState;
  const setHint = vi.fn();
  const mutate = vi.fn();
  const { result } = renderHook(() => {
    const selection = useCardSelection(game);
    const actions = useGameActions({
      game,
      remote: { mutate } as never,
      cardSelection: selection,
      blocked: false,
      ownTurn: true,
      discarding: false,
      canPlay: true,
      setHint,
      hideCardHint: vi.fn(),
    });
    return { ...actions, selection: selection.selection };
  });
  return { result, setHint, mutate };
}

describe('weapon selection', () => {
  it('explains that no target is available without entering target selection', () => {
    const { result, setHint, mutate } = setup('benkei');
    act(() => result.current.choose(card));
    expect(result.current.selection.kind).toBe('idle');
    expect(setHint).toHaveBeenCalledWith(expect.stringContaining('Нет доступных целей'));
    expect(mutate).not.toHaveBeenCalled();
  });
  it('allows selection when a target is in range', () => {
    const { result } = setup(null);
    act(() => result.current.choose(card));
    expect(result.current.selection.kind).toBe('selectTarget');
  });
});
