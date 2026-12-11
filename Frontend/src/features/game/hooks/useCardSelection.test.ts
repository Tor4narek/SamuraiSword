import { describe, expect, it } from 'vitest';
import { cardSelectionReducer } from './useCardSelection';

describe('cardSelectionReducer', () => {
  it('moves through target, zone, and card selection states', () => {
    const selectingTarget = cardSelectionReducer(
      { kind: 'idle' },
      { type: 'beginTarget', cardInstanceId: 31 },
    );
    expect(selectingTarget).toEqual({ kind: 'selectTarget', cardInstanceId: 31 });

    const selectingZone = cardSelectionReducer(selectingTarget, {
      type: 'targetZone',
      targetPlayerId: 8,
    });
    expect(selectingZone).toEqual({ kind: 'selectZone', cardInstanceId: 31, targetPlayerId: 8 });

    const selectingTableCard = cardSelectionReducer(selectingZone, {
      type: 'chooseCard',
      zone: 'table',
    });
    expect(selectingTableCard).toEqual({
      kind: 'selectCard',
      cardInstanceId: 31,
      targetPlayerId: 8,
      zone: 'table',
    });
  });

  it('tracks discard selection by card instance ID and ignores missing IDs', () => {
    const one = cardSelectionReducer(
      { kind: 'idle' },
      { type: 'toggleDiscard', cardInstanceId: 31 },
    );
    const two = cardSelectionReducer(one, { type: 'toggleDiscard', cardInstanceId: 32 });
    expect(two).toEqual({ kind: 'discard', selectedCardIds: [31, 32] });

    const afterHandUpdate = cardSelectionReducer(two, {
      type: 'removeMissingCards',
      cardInstanceIds: [32],
    });
    expect(afterHandUpdate).toEqual({ kind: 'discard', selectedCardIds: [32] });
    expect(
      cardSelectionReducer(afterHandUpdate, { type: 'toggleDiscard', cardInstanceId: 32 }),
    ).toEqual({ kind: 'discard', selectedCardIds: [] });
  });

  it('does not transition into a target zone without a selected card', () => {
    const idle = { kind: 'idle' } as const;
    expect(cardSelectionReducer(idle, { type: 'targetZone', targetPlayerId: 8 })).toBe(idle);
  });
});
