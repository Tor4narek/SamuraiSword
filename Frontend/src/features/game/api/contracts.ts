export type GameStatus = 'waiting' | 'active' | 'finished' | 'cancelled';
export type GameMode = 'classic' | 'shared_table';

export type CardType = 'weapon' | 'action' | 'property';

export type Role = 'shogun' | 'samurai' | 'ninja' | 'ronin';

export type Phase = 'recover' | 'draw' | 'play' | 'waiting_reaction' | 'discard' | 'finished';

export type Choice = 'accept' | 'parry' | 'discard_weapon';

export interface Card {
  cardInstanceId: number;
  cardId: number;
  name: string;
  type: CardType;
  effectCode: string;
  attackDifficulty?: number;
  wounds?: number;
}

export interface Player {
  playerId: number;
  userId: number;
  name: string;
  seatPosition: number;
  role: Role | null;
  roleVariant: string | null;
  characterId: number | null;
  characterName: string | null;
  characterCode: string | null;
  abilityDescription: string | null;
  maxResilience: number | null;
  honorTokens: number;
  resilience: number;
  handCount: number;
  table: Card[];
}

export interface Decision {
  decisionId: number;
  kind: 'weapon_reaction' | 'battle_cry' | 'jujutsu';
  allowedChoices: Choice[];
  secondsRemaining: number;
  sourcePlayerId: number;
  sourcePlayerName: string;
  cardInstanceId: number;
  cardName: string;
  effectCode: string;
  payload: { wounds?: number };
}

export interface PublicEffect {
  effectId: number;
  effectCode: string;
  sourcePlayerId: number;
  targetPlayerId: number | null;
  status: string;
  cardInstanceId: number;
  cardName: string;
  cardType: CardType;
  resolvedAt?: string | null;
  activeDecisionSecondsRemaining?: number | null;
  decisions: {
    playerId: number;
    status: string;
    choice: Choice | null;
    responseCardCode: string | null;
    responseCardInstanceId?: number | null;
  }[];
}

export interface DrawReceipt {
  eventId: number;
  playerId: number;
  count: number;
  source: string;
  createdAt: string;
}

export interface ResourceEvent {
  eventId: number;
  playerId: number;
  type: 'resource_change' | 'honor_transfer';
  createdAt: string;
  payload: {
    resource?: 'honor' | 'resilience';
    before?: number;
    after?: number;
    delta?: number;
    fromPlayerId?: number;
    toPlayerId?: number | null;
    amount?: number;
    reason?: string;
  };
}

export interface GameState {
  gameId: number;
  mode?: GameMode;
  controllerReady?: boolean;
  actionSeconds?: number;
  reactionSeconds?: number;
  stateVersion: number;
  stateChangedAt: string;
  snapshotAt: string;
  isPrivate?: boolean;
  status: GameStatus;
  serverTime: string;
  joinCode: string;
  hostUserId: number;
  maxPlayers: 4 | 5 | 6 | 7;
  playerCount: number;
  me: {
    playerId: number;
    userId: number;
    seatPosition: number;
    role: Role | null;
    roleVariant: string | null;
    characterCode: string | null;
    characterId: number | null;
    characterName: string | null;
    abilityDescription: string | null;
    maxResilience: number | null;
    honorTokens: number;
    resilience: number;
    weaponLimit: number;
    hand: Card[];
  };
  players: Player[];
  turn: {
    turnId: number;
    playerId: number;
    number: number;
    phase: Phase;
    actionSecondsRemaining: number | null;
    endRequested: boolean;
    weaponsPlayed: number;
  } | null;
  requiresResponse: boolean;
  decision: Decision | null;
  deckCount: number;
  discardCount: number;
  discardTop: Card | null;
  publicEffect: PublicEffect | null;
  recentDraws: DrawReceipt[];
  recentResourceEvents: ResourceEvent[];
}

export interface GameResult {
  gameId: number;
  reason: string;
  winnerTeam: string;
  finishedAt: string;
  teamScores: { team: string; score: number; penalty: number }[];
  players: {
    playerId: number;
    userId: number;
    name: string;
    role: Role;
    roleMultiplier: number;
    honorTokens: number;
    score: number;
    team: string;
  }[];
}

export interface GameEvent {
  id: number;
  type: string;
  playerId: number | null;
  createdAt: string;
  payload: {
    count?: number;
    sourcePlayerId?: number;
    targetPlayerId?: number;
    fromPlayerId?: number;
    toPlayerId?: number;
    effectCode?: string;
    reason?: string;
  };
}
