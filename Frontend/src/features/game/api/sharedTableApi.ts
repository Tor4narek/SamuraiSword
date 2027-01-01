import { request } from '../../../shared/api/httpClient';
import type { Card, GameStatus, Phase } from './contracts';

type TableCard = Pick<Card, 'name' | 'effectCode' | 'type'>;
type TableSnapshot = { gameId: number; stateVersion: number; snapshotAt: string };

export type SharedTableState = TableSnapshot &
  (
    | {
        status: 'waiting';
        joinCode: string;
        maxPlayers: number;
        actionSeconds: number;
        reactionSeconds: number;
        players: { seat: number; name: string; ready: boolean }[];
      }
    | {
        status: 'active';
        turn: {
          number: number;
          playerName: string;
          phase: Phase;
          secondsRemaining: number | null;
        } | null;
        played:
          (TableCard & { eventId: number; sourceName: string; targetName: string | null }) | null;
        responding: { playerName: string; secondsRemaining: number } | null;
        response: { playerName: string; choice: string; card: TableCard | null } | null;
      }
    | { status: 'finished' | 'cancelled' }
  );

export const sharedTableApi = {
  state: (id: number, signal: AbortSignal) =>
    request<SharedTableState>(`/games/${id}/table-state`, { signal }),
  ready: (id: number, ready: boolean) =>
    request<{ status: GameStatus }>(`/games/${id}/controller/ready`, {
      method: 'PUT',
      body: { ready },
    }),
};
