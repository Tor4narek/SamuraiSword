import type { GameState } from '../api/contracts';
import { useSeconds } from '../../../app/runtime';

/** Public response information. No cards in other players' hands are disclosed. */
export function ResponseStatus({ game, receivedAt }: { game: GameState; receivedAt: number }) {
  const effect = game.publicEffect;
  const seconds = useSeconds(
    effect?.status === 'active' ? effect.activeDecisionSecondsRemaining : null,
    receivedAt,
  );
  if (game.status !== 'active' || effect?.status !== 'active') return null;
  const active = effect.decisions.find((decision) => decision.status === 'active');
  if (!active) return null;
  const name = (id: number) =>
    game.players.find((player) => player.playerId === id)?.name ?? 'Игрок';
  const queued = effect.decisions
    .filter((decision) => decision.status === 'pending')
    .map((decision) => name(decision.playerId));
  return (
    <div className="response-status">
      <span className="response-status__label" role="status">
        {active.playerId === game.me.playerId ? 'Ваш ответ' : 'Ожидаем ответ'} ·{' '}
        {name(active.playerId)}
      </span>
      {seconds != null && <span className="response-status__time">{seconds} сек.</span>}
      {queued.length > 0 && (
        <span className="response-status__queue">Далее: {queued.join(', ')}</span>
      )}
    </div>
  );
}
