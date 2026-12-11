import { useState } from 'react';
import { ArrowRight, Copy, Check, Users } from 'lucide-react';
import { Button, Counter, Status } from '../../../shared/ui/index';
import type { ReactNode } from 'react';

export type GameListItemData = {
  id: string;
  code: string;
  players: number;
  maxPlayers: number;
  status: 'waiting' | 'active' | 'finished';
  hostName?: string;
};

export function GameListItem({
  game,
  onOpen,
  disabled = false,
  actionLabel,
}: {
  game: GameListItemData;
  onOpen?: (game: GameListItemData) => void;
  disabled?: boolean;
  actionLabel?: string;
}) {
  const title = `Партия #${game.id}`;
  const action = actionLabel ?? (game.status === 'active' ? 'Вернуться' : 'Подключиться');
  return (
    <article className="game-card">
      <div className="game-card__name">
        <h4>{title}</h4>
        <span>
          Код: {game.code}
          {game.hostName ? ` · Хост: ${game.hostName}` : ''}
        </span>
      </div>
      <div className="game-card__meta">
        <Counter icon={Users} value={`${game.players} / ${game.maxPlayers}`} label="Игроки" />
        <Status status={game.status}>
          {game.status === 'active'
            ? 'Идёт игра'
            : game.status === 'finished'
              ? 'Завершена'
              : 'Ожидание'}
        </Status>
      </div>
      {onOpen && (
        <Button
          type="button"
          variant="secondary"
          size="sm"
          icon={ArrowRight}
          disabled={disabled}
          onClick={() => onOpen(game)}
        >
          {action}
        </Button>
      )}
    </article>
  );
}

export function GameList({
  games,
  onOpen,
  empty,
  loading = false,
}: {
  games: readonly GameListItemData[];
  onOpen?: (game: GameListItemData) => void;
  empty?: ReactNode;
  loading?: boolean;
}) {
  if (loading)
    return (
      <div className="game-list" role="status" aria-label="Загружаются игры">
        <div className="skeleton skeleton--row" />
        <div className="skeleton skeleton--row" />
      </div>
    );
  if (games.length === 0) return <>{empty ?? <p className="field__hint">Игры не найдены.</p>}</>;
  return (
    <div className="game-list">
      {games.map((game) => (
        <GameListItem key={game.id} game={game} onOpen={onOpen} />
      ))}
    </div>
  );
}

export function InviteCodePanel({ code }: { code: string }) {
  const [copied, setCopied] = useState(false);
  const [copyFailed, setCopyFailed] = useState(false);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(code);
      setCopied(true);
      setCopyFailed(false);
    } catch {
      setCopied(false);
      setCopyFailed(true);
    }
    window.setTimeout(() => setCopied(false), 1500);
  };
  return (
    <div className="invite-row">
      <div>
        <span className="field__label">КОД ПРИГЛАШЕНИЯ</span>
        <strong>{code}</strong>
        {copyFailed && (
          <span className="field__hint">
            Не удалось скопировать. Выделите код и скопируйте вручную.
          </span>
        )}
      </div>
      <Button type="button" icon={copied ? Check : Copy} onClick={copy}>
        {copied ? 'Скопировано' : 'Копировать'}
      </Button>
    </div>
  );
}
