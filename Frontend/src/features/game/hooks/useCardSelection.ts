import { useCallback, useMemo, useReducer } from 'react';
import type { GameState } from '../api/contracts';

export type CardSelection =
  | { kind: 'idle' }
  | { kind: 'selectTarget'; cardInstanceId: number }
  | { kind: 'selectZone'; cardInstanceId: number; targetPlayerId: number }
  | { kind: 'selectCard'; cardInstanceId: number; targetPlayerId: number; zone: 'hand' | 'table' }
  | { kind: 'discard'; selectedCardIds: number[] };

type SelectionAction =
  | { type: 'clear' }
  | { type: 'beginTarget'; cardInstanceId: number }
  | { type: 'targetZone'; targetPlayerId: number }
  | { type: 'chooseCard'; zone: 'hand' | 'table' }
  | { type: 'toggleDiscard'; cardInstanceId: number }
  | { type: 'removeMissingCards'; cardInstanceIds: number[] };

const initialSelection: CardSelection = { kind: 'idle' };

export function cardSelectionReducer(state: CardSelection, action: SelectionAction): CardSelection {
  switch (action.type) {
    case 'clear':
      return initialSelection;
    case 'beginTarget':
      return { kind: 'selectTarget', cardInstanceId: action.cardInstanceId };
    case 'targetZone':
      return state.kind === 'selectTarget'
        ? {
            kind: 'selectZone',
            cardInstanceId: state.cardInstanceId,
            targetPlayerId: action.targetPlayerId,
          }
        : state;
    case 'chooseCard':
      return state.kind === 'selectZone'
        ? {
            kind: 'selectCard',
            cardInstanceId: state.cardInstanceId,
            targetPlayerId: state.targetPlayerId,
            zone: action.zone,
          }
        : state;
    case 'toggleDiscard': {
      const selectedCardIds = state.kind === 'discard' ? state.selectedCardIds : [];
      return {
        kind: 'discard',
        selectedCardIds: selectedCardIds.includes(action.cardInstanceId)
          ? selectedCardIds.filter((id) => id !== action.cardInstanceId)
          : [...selectedCardIds, action.cardInstanceId],
      };
    }
    case 'removeMissingCards': {
      if (state.kind !== 'discard') return state;
      const selectedCardIds = state.selectedCardIds.filter((id) =>
        action.cardInstanceIds.includes(id),
      );
      return selectedCardIds.length === state.selectedCardIds.length
        ? state
        : { ...state, selectedCardIds };
    }
  }
}

export function useCardSelection(game: GameState) {
  const [selection, dispatch] = useReducer(cardSelectionReducer, initialSelection);
  const handIds = useMemo(() => game.me.hand.map((card) => card.cardInstanceId), [game.me.hand]);
  const selectedCardId =
    selection.kind === 'idle' || selection.kind === 'discard' ? null : selection.cardInstanceId;
  const selectedCard = useMemo(
    () => game.me.hand.find((card) => card.cardInstanceId === selectedCardId) ?? null,
    [game.me.hand, selectedCardId],
  );
  const targetId =
    selection.kind === 'selectZone' || selection.kind === 'selectCard'
      ? selection.targetPlayerId
      : null;
  const discard = selection.kind === 'discard' ? selection.selectedCardIds : [];
  const isDiscarding = game.turn?.phase === 'discard';
  const clear = useCallback(() => dispatch({ type: 'clear' }), []);
  const beginTarget = useCallback(
    (cardInstanceId: number) => dispatch({ type: 'beginTarget', cardInstanceId }),
    [],
  );
  const chooseTarget = useCallback(
    (targetPlayerId: number) => dispatch({ type: 'targetZone', targetPlayerId }),
    [],
  );
  const chooseCard = useCallback(
    (zone: 'hand' | 'table') => dispatch({ type: 'chooseCard', zone }),
    [],
  );
  const toggleDiscard = useCallback(
    (cardInstanceId: number) => dispatch({ type: 'toggleDiscard', cardInstanceId }),
    [],
  );
  const retainCardsInHand = useCallback(
    () => dispatch({ type: 'removeMissingCards', cardInstanceIds: handIds }),
    [handIds],
  );

  return {
    selection,
    selectedCard,
    targetId,
    discard,
    clear,
    beginTarget,
    chooseTarget,
    chooseCard,
    toggleDiscard,
    retainCardsInHand,
    isDiscarding,
  };
}
