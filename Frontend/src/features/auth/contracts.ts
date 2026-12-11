import type { Room } from '../rooms/contracts';

export interface User {
  id: number;
  login: string;
  name: string;
  createdAt: string;
}

export interface AuthResponse {
  accessToken: string;
  expiresAt: string;
  user: User;
  games: Room[];
  gamesLoadFailed: boolean;
}
