import type { ReactNode } from 'react';
import { Crown, UserRound } from 'lucide-react';
import { Badge, Button } from '../../../shared/ui/index';

export type LobbyPlayer = { userId: string; name: string; isHost: boolean; isCurrentUser: boolean };

export function LobbySeat({ player, seatNumber }: { player?: LobbyPlayer; seatNumber: number }) {
  return (
    <article
      className={`lobby-seat${player ? ' lobby-seat--occupied' : ' lobby-seat--empty'}`}
      aria-label={player ? `Место ${seatNumber}: ${player.name}` : `Свободное место ${seatNumber}`}
    >
      <div className="lobby-seat__avatar">
        {player ? player.name.slice(0, 1).toLocaleUpperCase('ru') : <UserRound size={19} />}
      </div>
      <div className="lobby-seat__identity">
        <strong>{player?.name ?? 'Свободное место'}</strong>
        <span>
          {player
            ? player.isHost
              ? 'Хост комнаты'
              : player.isCurrentUser
                ? 'Вы'
                : 'Участник'
            : `Место ${seatNumber}`}
        </span>
      </div>
      {player?.isHost && <Crown className="lobby-seat__host" size={17} aria-label="Хост" />}
      {!player && <Badge tone="neutral">Свободно</Badge>}
    </article>
  );
}

export function LobbyRoster({
  players,
  maxPlayers,
}: {
  players: readonly LobbyPlayer[];
  maxPlayers: 4 | 5 | 6 | 7;
}) {
  return (
    <div
      className={`lobby-roster lobby-roster--${maxPlayers}`}
      aria-label={`Участники: ${players.length} из ${maxPlayers}`}
    >
      {Array.from({ length: maxPlayers }, (_, index) => (
        <LobbySeat
          key={players[index]?.userId ?? `empty-${index}`}
          player={players[index]}
          seatNumber={index + 1}
        />
      ))}
    </div>
  );
}

export function LobbyStartPanel({
  playerCount,
  minPlayers = 4,
  isHost,
  onStart,
  loading = false,
}: {
  playerCount: number;
  minPlayers?: number;
  isHost: boolean;
  onStart: () => void;
  loading?: boolean;
}) {
  const canStart = isHost && playerCount >= minPlayers && !loading;
  const hint =
    playerCount < minPlayers
      ? `Для начала нужно ещё ${minPlayers - playerCount}.`
      : isHost
        ? 'Можно начать партию.'
        : 'Ожидаем запуска хостом.';
  return (
    <section className="lobby-start-panel">
      <div>
        <strong>Готовность партии</strong>
        <span>{hint}</span>
      </div>
      {isHost && (
        <Button type="button" variant="primary" disabled={!canStart} onClick={onStart}>
          {loading ? 'Запускаем…' : 'Начать игру'}
        </Button>
      )}
    </section>
  );
}

export function LobbyActions({ onLeave, children }: { onLeave: () => void; children?: ReactNode }) {
  return (
    <div className="lobby-actions">
      {children}
      <Button type="button" variant="ghost" onClick={onLeave}>
        Покинуть комнату
      </Button>
    </div>
  );
}
