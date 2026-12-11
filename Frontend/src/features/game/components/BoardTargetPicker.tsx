import type { Player, Role } from '../api/contracts';
import { cardFace, characterFace, harmless, roleFace } from '../model/selectors';
import { PlayerTableau } from './PlayerTableau';
export type BoardPlayer = Player & {
  isSelf: boolean;
  visibleRole: Role | null;
  targetable: boolean;
  unavailableReason?: string;
  active: boolean;
  needsResponse: boolean;
};
export function BoardTargetPicker({
  players,
  selecting,
  selectedId,
  onSelect,
}: {
  players: readonly BoardPlayer[];
  selecting: boolean;
  selectedId: number | null;
  onSelect: (id: number) => void;
}) {
  return (
    <div className="board-seats" aria-label="Участники за игровым столом">
      {players.map((player, index) => {
        const enabled = selecting && player.targetable && !player.isSelf;
        return (
          <div
            key={player.playerId}
            data-player-id={player.playerId}
            className={`board-seat board-seat--${player.isSelf ? 'self' : index}${enabled ? ' board-seat--available' : ''}${selectedId === player.playerId ? ' board-seat--selected' : ''}${player.active ? ' board-seat--active' : ''}${harmless(player) ? ' board-seat--harmless' : ''}`}
          >
            <div
              role={enabled ? 'button' : undefined}
              tabIndex={enabled ? 0 : undefined}
              className="board-seat__select"
              aria-label={`${player.name}: ${enabled ? 'Доступная цель' : player.isSelf ? 'Ваше место' : (player.unavailableReason ?? 'Игрок')}`}
              onClick={() => {
                if (enabled) onSelect(player.playerId);
              }}
              onKeyDown={(event) => {
                if (enabled && (event.key === 'Enter' || event.key === ' ')) {
                  event.preventDefault();
                  onSelect(player.playerId);
                }
              }}
            >
              <span className="board-seat__name">
                {player.name}
                {player.isSelf ? ' · Вы' : ''}
                {player.active ? ' · Ход' : ''}
                {player.needsResponse ? ' · Ответ' : ''}
              </span>
              <PlayerTableau
                character={characterFace(player)}
                properties={player.table.map((card) => ({
                  cardInstanceId: card.cardInstanceId,
                  face: cardFace({ ...card, type: 'property' }),
                }))}
                role={
                  player.visibleRole ? roleFace(player.visibleRole, player.roleVariant) : undefined
                }
                honor={player.honorTokens}
                resilience={player.resilience}
                self={player.isSelf}
                inspectable={!selecting}
              />
            </div>
            <span className="board-seat__reason">
              {selecting && !enabled && !player.isSelf ? (
                player.unavailableReason
              ) : (
                <>
                  <span>Карт в руке: {player.handCount}</span>
                  {harmless(player) && (
                    <span className="board-seat__harmless">
                      {player.resilience === 0
                        ? 'Обескровлен: нет стойкости'
                        : 'Обескровлен: нет карт'}
                    </span>
                  )}
                </>
              )}
            </span>
          </div>
        );
      })}
    </div>
  );
}
