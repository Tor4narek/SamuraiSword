import { request } from '../../../shared/api/httpClient';
import type { Page } from '../../../shared/api/contracts';
import type { Room } from '../contracts';

export type RoomStatus = 'waiting' | 'active' | 'finished';

export const roomsApi = {
  available: (limit: number, offset: number, signal?: AbortSignal) =>
    request<Page<Room>>(`/games?status=waiting&limit=${limit}&offset=${offset}`, { signal }),
  mine: (status: RoomStatus, limit: number, offset: number, signal?: AbortSignal) =>
    request<Page<Room>>(`/me/games?status=${status}&limit=${limit}&offset=${offset}`, { signal }),
  findByCode: (code: string) => request<Room>(`/games/by-code/${encodeURIComponent(code)}`),
  join: (gameId: number) =>
    request<{ status: string }>(`/games/${gameId}/join`, { method: 'POST' }),
  joinByCode: (code: string) =>
    request<{ status: string }>(`/games/by-code/${encodeURIComponent(code)}/join`, {
      method: 'POST',
    }),
  create: (maxPlayers: 4 | 5 | 6 | 7, isPrivate = false) =>
    request<Room>('/games', { method: 'POST', body: { maxPlayers, isPrivate } }),
  start: (gameId: number) => request(`/games/${gameId}/start`, { method: 'POST' }),
  leave: (gameId: number) => request(`/games/${gameId}/players/me`, { method: 'DELETE' }),
};
