import type { GameMode, GameStatus, Role } from '../game/api/contracts';

export interface RoomSettings {
  mode?: GameMode;
  maxPlayers: 4 | 5 | 6 | 7;
  isPrivate: boolean;
  actionSeconds: number;
  reactionSeconds: number;
}

export interface Room {
  mode?: GameMode;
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

export interface JoinedRoom {
  gameId: number;
  status: GameStatus;
  mode?: GameMode;
}
