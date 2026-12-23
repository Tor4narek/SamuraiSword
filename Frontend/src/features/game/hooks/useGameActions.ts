import type { Dispatch, SetStateAction } from 'react';
import type { Card, GameState } from '../api/contracts';
import { gamesApi, type CardPlayBody } from '../api/gameApi';
import { targetReason } from '../model/selectors';
import type { useRemote } from '../../../app/hooks/useRemote';
import type { useCardSelection } from './useCardSelection';

type Remote = ReturnType<typeof useRemote<GameState>>;
type CardSelection = ReturnType<typeof useCardSelection>;

type GameActionsOptions = {
  game: GameState;
  remote: Remote;
  cardSelection: CardSelection;
  blocked: boolean;
  ownTurn: boolean;
  discarding: boolean;
  canPlay: boolean;
  setHint: Dispatch<SetStateAction<string>>;
  hideCardHint: () => void;
};

export function useGameActions({
  game,
  remote,
  cardSelection,
  blocked,
  ownTurn,
  discarding,
  canPlay,
  setHint,
  hideCardHint,
}: GameActionsOptions) {
  const allowed = (card: Card) => {
    if (blocked) return false;
    if (discarding) return true;
    if (game.requiresResponse && game.decision)
      return (
        (card.effectCode === 'parry' && game.decision.allowedChoices.includes('parry')) ||
        (card.type === 'weapon' && game.decision.allowedChoices.includes('discard_weapon'))
      );
    return (
      canPlay &&
      card.effectCode !== 'parry' &&
      (card.type !== 'weapon' || game.turn!.weaponsPlayed < game.me.weaponLimit)
    );
  };

  const send = async (
    card: Card,
    target?: number,
    selection?: { targetZone: 'hand' | 'table'; targetCardInstanceId?: number },
  ) => {
    if (!allowed(card)) return;
    hideCardHint();
    let ok: boolean;
    if (game.requiresResponse) {
      const body = {
        choice: card.effectCode === 'parry' ? 'parry' : 'discard_weapon',
        cardInstanceId: card.cardInstanceId,
      } as const;
      ok = await remote.mutate(() =>
        gamesApi.resolveDecision(game.gameId, game.decision!.decisionId, body),
      );
    } else {
      let body: CardPlayBody = { cardInstanceId: card.cardInstanceId };
      if (
        selection?.targetZone === 'table' &&
        selection.targetCardInstanceId != null &&
        target != null
      )
        body = {
          cardInstanceId: card.cardInstanceId,
          targetPlayerId: target,
          targetZone: 'table',
          targetCardInstanceId: selection.targetCardInstanceId,
        };
      else if (selection?.targetZone === 'hand' && target != null)
        body = { cardInstanceId: card.cardInstanceId, targetPlayerId: target, targetZone: 'hand' };
      else if (target != null)
        body = { cardInstanceId: card.cardInstanceId, targetPlayerId: target };
      ok = await remote.mutate(() => gamesApi.playCard(game.gameId, card.type, body));
    }
    if (ok) {
      cardSelection.clear();
      setHint('');
    }
  };

  const choose = (card: Card) => {
    hideCardHint();
    if (!allowed(card)) {
      setHint(
        blocked
          ? 'Дождитесь обновления состояния или окончания запроса.'
          : card.effectCode === 'parry'
            ? 'Защита используется только в ответ на атаку.'
            : ownTurn
              ? 'Эта карта сейчас недоступна.'
              : 'Сейчас ход другого игрока.',
      );
      return;
    }
    if (discarding) {
      cardSelection.toggleDiscard(card.cardInstanceId);
      return;
    }
    if (
      !game.requiresResponse &&
      (card.type === 'weapon' || ['rest', 'trick', 'geisha'].includes(card.effectCode))
    ) {
      if (!game.players.some((player) => !targetReason(game, card, player))) {
        cardSelection.clear();
        setHint('Нет доступных целей для этой карты. Выберите другую карту.');
        return;
      }
      cardSelection.beginTarget(card.cardInstanceId);
      setHint('Выберите подсвеченного игрока на поле.');
      return;
    }
    void send(card);
  };

  const chooseTarget = (id: number) => {
    const selected = cardSelection.selectedCard;
    if (!selected) return;
    const target = game.players.find((player) => player.playerId === id);
    if (!target || targetReason(game, selected, target)) return;
    if (['geisha', 'trick'].includes(selected.effectCode)) {
      cardSelection.chooseTarget(id);
      setHint('Выберите руку или открытое свойство соперника.');
    } else {
      cardSelection.clear();
      void send(selected, id);
    }
  };

  const acceptDecision = () => {
    if (!game.decision || blocked || !game.decision.allowedChoices.includes('accept')) return;
    void remote.mutate(() =>
      gamesApi.resolveDecision(game.gameId, game.decision!.decisionId, { choice: 'accept' }),
    );
  };

  const discardCards = (cardInstanceIds: number[], requiredCount: number) => {
    if (blocked || cardInstanceIds.length !== requiredCount) return;
    void remote.mutate(() => gamesApi.discard(game.gameId, cardInstanceIds));
  };

  const endTurn = () => {
    if (!canPlay) return;
    void remote.mutate(() => gamesApi.endTurn(game.gameId));
  };

  return { allowed, send, choose, chooseTarget, acceptDecision, discardCards, endTurn };
}
