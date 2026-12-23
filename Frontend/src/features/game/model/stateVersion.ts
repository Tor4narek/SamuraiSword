import type { GameState } from '../api/contracts';

export function newerSnapshot(previous: GameState | null, incoming: GameState): GameState {
  if (!previous || previous.gameId !== incoming.gameId) return incoming;
  if (incoming.stateVersion < previous.stateVersion) return previous;
  if (
    incoming.stateVersion === previous.stateVersion &&
    Date.parse(incoming.serverTime) < Date.parse(previous.serverTime)
  )
    return previous;
  return incoming;
}
