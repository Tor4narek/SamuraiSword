import type { GameStatus, Role } from '../game/api/contracts';

export interface RoomSettings {
  maxPlayers: 4 | 5 | 6 | 7;
  isPrivate: boolean;
  actionSeconds: number;
  reactionSeconds: number;
}

export interface Room {
  gameId: number;
  joinCode: string;
  status: GameStatus;
  hostUserId: number;
  hostName: string;
  playerCount: number;
  maxPlayers: 4 | 5 | 6 | 7;
  isPrivate?: boolean;
  actionSeconds?: number;
  reactionSeconds?: number;
  createdAt?: string;
  startedAt?: string;
  finishedAt?: string;
  myRole?: Role;
  winnerTeam?: string;
}
