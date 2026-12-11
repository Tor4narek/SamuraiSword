import { request } from '../../../shared/api/httpClient';
import type { CardType, GameEvent, GameResult, GameState } from './contracts';
import type { Page } from '../../../shared/api/contracts';

export type CardPlayBody =
  | { cardInstanceId: number }
  | { cardInstanceId: number; targetPlayerId: number }
  | { cardInstanceId: number; targetPlayerId: number; targetZone: 'hand' }
  | {
      cardInstanceId: number;
      targetPlayerId: number;
      targetZone: 'table';
      targetCardInstanceId: number;
    };

export type DecisionBody =
  { choice: 'accept' } | { choice: 'parry' | 'discard_weapon'; cardInstanceId: number };

export const gamesApi = {
  state: (gameId: number, signal?: AbortSignal) =>
    request<GameState>(`/games/${gameId}/state`, { signal }),
  events: (gameId: number, limit: number, offset: number, signal?: AbortSignal) =>
    request<Page<GameEvent>>(`/games/${gameId}/events?limit=${limit}&offset=${offset}`, { signal }),
  result: (gameId: number, signal?: AbortSignal) =>
    request<GameResult>(`/games/${gameId}/result`, { signal }),
  playCard: (gameId: number, type: CardType, body: CardPlayBody) =>
    request(`/games/${gameId}/cards/${type}`, { method: 'POST', body }),
  resolveDecision: (gameId: number, decisionId: number, body: DecisionBody) =>
    request(`/games/${gameId}/decisions/${decisionId}`, { method: 'POST', body }),
  discard: (gameId: number, cardInstanceIds: number[]) =>
    request(`/games/${gameId}/turn/discard`, { method: 'POST', body: { cardInstanceIds } }),
  endTurn: (gameId: number) => request(`/games/${gameId}/turn/end`, { method: 'POST' }),
};
