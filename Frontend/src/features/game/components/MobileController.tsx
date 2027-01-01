import { useEffect, useState, type ReactNode } from 'react';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import { useRemote, useSeconds } from '../../../app/runtime';
import { Link } from '../../../app/shared/Link';
import { Message } from '../../../app/shared/Feedback';
import { Button, IconButton } from '../../../shared/ui';
import { Dialog } from '../../../shared/ui/Dialog';
import { GameCardFace } from '../../cards/components/GameCardFace';
import type { Card, GameState } from '../api/contracts';
import { useCardSelection } from '../hooks/useCardSelection';
import { useDecisionSound } from '../hooks/useDecisionSound';
import { useGameActions } from '../hooks/useGameActions';
import {
  cardFace,
  characterFace,
  roleFace,
  targetReason,
  weaponDistance,
} from '../model/selectors';
import { PlayerTableau } from './PlayerTableau';

type Remote = ReturnType<typeof useRemote<GameState>>;
const needsTarget = (card: Card) =>
  card.type === 'weapon' || ['rest', 'trick', 'geisha'].includes(card.effectCode);
const keepCardPreview = () => undefined;
const handPageSize = 8;

export function MobileController({ game, remote }: { game: GameState; remote: Remote }) {
  const seconds = useSeconds(
    game.decision?.secondsRemaining ?? game.turn?.actionSecondsRemaining,
    remote.receivedAt,
  );
  const { reload } = remote;
  useDecisionSound(
    game.decision?.decisionId ?? null,
    localStorage.getItem('samurai.sound') === 'true',
  );
  useEffect(() => {
    if (seconds === 0) void reload();
  }, [seconds, reload]);
  const self = game.players.find((player) => player.playerId === game.me.playerId);
  const active = game.players.find((player) => player.playerId === game.turn?.playerId);
  return (
    <main className="mobile-controller">
      <header className="mobile-controller__status">
        <Link className="text-link" to="/games">
          Игры
        </Link>
        <strong>
          {game.requiresResponse
            ? 'Ваш ответ'
            : game.turn?.phase === 'waiting_reaction'
              ? 'Ожидание ответа'
              : active?.playerId === game.me.playerId
                ? 'Ваш ход'
                : `Ход · ${active?.name ?? 'Ожидание'}`}
        </strong>
        {seconds != null && <span>{seconds} с</span>}
      </header>
      <ControllerActions
        key={`${game.turn?.turnId}:${game.turn?.phase}:${game.decision?.decisionId}`}
        game={game}
        remote={remote}
        expired={seconds === 0}
      >
        {self && (
          <section className="mobile-controller__place" aria-label="Ваше место">
            <h2>{self.name} · Вы</h2>
            <PlayerTableau
              layout="phone"
              self
              character={characterFace(self)}
              role={game.me.role ? roleFace(game.me.role, game.me.roleVariant) : undefined}
              properties={self.table.map((card) => ({
                cardInstanceId: card.cardInstanceId,
                face: cardFace({ ...card, type: 'property' }),
              }))}
              honor={game.me.honorTokens}
              resilience={game.me.resilience}
            />
          </section>
        )}
      </ControllerActions>
    </main>
  );
}

function ControllerActions({
  game,
  remote,
  expired,
  children,
}: {
  game: GameState;
  remote: Remote;
  expired: boolean;
  children: ReactNode;
}) {
  const [selectedId, setSelectedId] = useState<number>();
  const [geishaTarget, setGeishaTarget] = useState<number>();
  const [propertyZone, setPropertyZone] = useState(false);
  const [handPage, setHandPage] = useState(0);
  const [hint, setHint] = useState('');
  const cardSelection = useCardSelection(game);
  const ownTurn = game.turn?.playerId === game.me.playerId;
  const discarding = ownTurn && game.turn?.phase === 'discard';
  const blocked = remote.busy || !!remote.error || expired;
  const canPlay = ownTurn && game.turn?.phase === 'play' && !game.requiresResponse && !blocked;
  const actions = useGameActions({
    game,
    remote,
    cardSelection,
    ownTurn,
    discarding,
    blocked,
    canPlay,
    setHint,
    hideCardHint: keepCardPreview,
  });
  const selected = game.me.hand.find((card) => card.cardInstanceId === selectedId);
  const target = game.players.find((player) => player.playerId === geishaTarget);
  const decision = game.decision;
  const required = Math.max(0, game.me.hand.length - 7);
  const marked = cardSelection.discard.filter((id) =>
    game.me.hand.some((card) => card.cardInstanceId === id),
  );
  const pageCount = Math.max(1, Math.ceil(game.me.hand.length / handPageSize));
  const page = Math.min(handPage, pageCount - 1);
  const pageCards = game.me.hand.slice(page * handPageSize, (page + 1) * handPageSize);

  const pickCard = (card: Card) => {
    setHint('');
    if (discarding) {
      if (!blocked) cardSelection.toggleDiscard(card.cardInstanceId);
      return;
    }
    if (decision && actions.allowed(card)) {
      void actions.send(card);
      return;
    }
    setSelectedId(card.cardInstanceId);
    setGeishaTarget(undefined);
    setPropertyZone(false);
  };
  return (
    <div className="mobile-controller__play">
      <div className="mobile-controller__content">
        {remote.error && <Message error>Переподключаемся. {remote.error}</Message>}
        {remote.commandError && <Message error>{remote.commandError}</Message>}
        {children}
        <section className="controller-hand" aria-label="Карты в руке">
          <div className="controller-hand__header">
            <h2>Рука · {game.me.hand.length}</h2>
            {pageCount > 1 && (
              <div className="controller-hand__pages" aria-label="Страницы руки">
                <IconButton
                  icon={ChevronLeft}
                  label="Предыдущие карты"
                  disabled={page === 0}
                  onClick={() => setHandPage(page - 1)}
                />
                <span aria-live="polite">
                  {page + 1} / {pageCount}
                </span>
                <IconButton
                  icon={ChevronRight}
                  label="Следующие карты"
                  disabled={page === pageCount - 1}
                  onClick={() => setHandPage(page + 1)}
                />
              </div>
            )}
          </div>
          <div className="controller-card-grid controller-hand__grid">
            {pageCards.map((card) => (
              <button
                key={card.cardInstanceId}
                className="controller-card"
                data-response-available={!!decision && actions.allowed(card) ? true : undefined}
                type="button"
                aria-pressed={
                  discarding
                    ? marked.includes(card.cardInstanceId)
                    : selected?.cardInstanceId === card.cardInstanceId
                }
                onClick={() => pickCard(card)}
              >
                <GameCardFace {...cardFace(card)} size="seat" />
              </button>
            ))}
          </div>
        </section>
      </div>
      {selected && !discarding && (
        <Dialog
          open
          appearance="drawer"
          title={cardFace(selected).name}
          description={cardFace(selected).detail}
          dismissible={!remote.busy}
          onClose={() => setSelectedId(undefined)}
        >
          {remote.commandError && <Message error>{remote.commandError}</Message>}
          {!decision && actions.allowed(selected) && !needsTarget(selected) && (
            <Button variant="primary" onClick={() => void actions.send(selected)}>
              Разыграть
            </Button>
          )}
          {selected && !decision && needsTarget(selected) && (canPlay || remote.busy) && (
            <section className="controller-targets">
              <h2>
                {target && selected.effectCode === 'geisha'
                  ? `Гейша · ${target.name}`
                  : 'Выберите цель'}
              </h2>
              {selected.effectCode === 'geisha' &&
              target &&
              !targetReason(game, selected, target) ? (
                <>
                  <div className="controller-targets__options">
                    <Button
                      disabled={blocked || target.handCount === 0}
                      onClick={() =>
                        void actions.send(selected, target.playerId, { targetZone: 'hand' })
                      }
                    >
                      Из руки
                    </Button>
                    <Button
                      disabled={blocked || target.table.length === 0}
                      onClick={() => setPropertyZone(true)}
                    >
                      Открытые свойства
                    </Button>
                    <Button
                      disabled={blocked}
                      onClick={() => {
                        setGeishaTarget(undefined);
                        setPropertyZone(false);
                      }}
                    >
                      Сменить цель
                    </Button>
                  </div>
                  {propertyZone && (
                    <div className="controller-card-grid" aria-label="Свойства цели">
                      {target.table.map((card) => (
                        <button
                          className="controller-card"
                          key={card.cardInstanceId}
                          type="button"
                          disabled={blocked}
                          onClick={() =>
                            void actions.send(selected, target.playerId, {
                              targetZone: 'table',
                              targetCardInstanceId: card.cardInstanceId,
                            })
                          }
                        >
                          <GameCardFace {...cardFace({ ...card, type: 'property' })} size="seat" />
                        </button>
                      ))}
                    </div>
                  )}
                </>
              ) : (
                game.players
                  .filter((player) => player.playerId !== game.me.playerId)
                  .map((player) => {
                    const reason = targetReason(game, selected, player);
                    const distance =
                      selected.type === 'weapon' ? weaponDistance(game, player) : null;
                    return (
                      <Button
                        key={player.playerId}
                        disabled={!!reason || !actions.allowed(selected)}
                        onClick={() => {
                          if (selected.effectCode === 'geisha') setGeishaTarget(player.playerId);
                          else void actions.send(selected, player.playerId);
                        }}
                      >
                        {player.name} · {characterFace(player).name}
                        {distance != null ? ` · Дистанция ${distance}` : ''}
                        {reason ? ` · ${reason}` : ''}
                      </Button>
                    );
                  })
              )}
            </section>
          )}
        </Dialog>
      )}
      <footer className="mobile-controller__actions">
        {hint && <p role="status">{hint}</p>}
        {remote.busy && <span role="status">Обрабатываем действие…</span>}
        {expired && <span role="status">Время истекло. Обновляем ход.</span>}
        {decision ? (
          <>
            <div className="controller-response" aria-label="Ответ на карту">
              <strong>
                {decision.sourcePlayerName} ·{' '}
                {cardFace({ name: decision.cardName, effectCode: decision.effectCode }).name}
              </strong>
              {decision.allowedChoices.includes('discard_weapon') && <p>Можно сбросить оружие</p>}
              {decision.allowedChoices.includes('parry') && <p>Можно сыграть Защиту</p>}
            </div>
            <Button
              aria-label="Принять эффект"
              disabled={blocked || !decision.allowedChoices.includes('accept')}
              onClick={actions.acceptDecision}
            >
              Принять
            </Button>
          </>
        ) : discarding ? (
          <Button
            variant="primary"
            disabled={blocked || marked.length !== required}
            onClick={() => actions.discardCards(marked, required)}
          >
            Сбросить {marked.length} из {required}
          </Button>
        ) : (
          <Button disabled={!canPlay} onClick={actions.endTurn}>
            Завершить ход
          </Button>
        )}
      </footer>
    </div>
  );
}
