import { useTableCards, TableCardView } from './TableCards';
import { ResourceAnimations } from '../animations/ResourceAnimations';
import { GeishaDialog } from './dialogs/GeishaDialog';
import { DeckAndDeal } from '../animations/DeckAndDeal';
import { useCallback, useEffect, useRef, useState, type CSSProperties } from 'react';
import { CircleHelp, List, ArrowLeft, RefreshCw } from 'lucide-react';
import type { Card, GameState } from '../api/contracts';
import { Button, IconButton } from '../../../shared/ui/index';
import { AppLogo } from '../../../app/layout/AppLogo';
import { GameCardFace } from '../../cards/components/GameCardFace';
import { artwork } from '../../cards/artwork.generated';
import { BoardTargetPicker, type BoardPlayer } from './BoardTargetPicker';
import { useCardHint } from './CardHint';
import { cardFace, targetReason } from '../model/selectors';
import { SettingsButton } from '../../../app/layout/SettingsButton';
import { Link } from '../../../app/shared/Link';
import { useRemote, useSeconds } from '../../../app/runtime';
import { GameLog } from './GameLog';
import { ResponseStatus } from './ResponseStatus';
import { useCardSelection } from '../hooks/useCardSelection';
import { useCardDrag } from '../hooks/useCardDrag';
import { useGameActions } from '../hooks/useGameActions';
import { useBoardScale } from '../hooks/useBoardScale';
import { useDecisionSound } from '../hooks/useDecisionSound';
import { GameOnboarding } from './GameOnboarding';
import { cardCount, russianPlural } from '../../../shared/lib/russianNumbers';
import { markOnboardingSeen } from '../model/onboarding';

const phaseNames: Record<string, string> = {
  recover: 'Восстановление',
  draw: 'Добор карт',
  play: 'Розыгрыш карт',
  waiting_reaction: 'Ожидание ответа',
  discard: 'Сброс лишних карт',
  finished: 'Партия завершена',
};
type Remote = ReturnType<typeof useRemote<GameState>>;
export function LiveBoard({ game, remote }: { game: GameState; remote: Remote }) {
  const cardHint = useCardHint();
  const viewport = useRef<HTMLDivElement>(null),
    center = useRef<HTMLDivElement>(null);
  const [onboardingOpen, setOnboardingOpen] = useState(false),
    [log, setLog] = useState(false),
    [hint, setHint] = useState('');
  const closeOnboarding = useCallback(() => {
    markOnboardingSeen(game.me.userId);
    setOnboardingOpen(false);
  }, [game.me.userId]);
  const cardSelection = useCardSelection(game),
    {
      selection,
      selectedCard: selected,
      targetId,
      discard,
      clear: clearSelection,
      retainCardsInHand,
    } = cardSelection;
  const hideCardHint = cardHint.hide;
  const scale = useBoardScale(viewport);
  const seconds = useSeconds(
    game.status !== 'active'
      ? null
      : game.requiresResponse
        ? game.decision?.secondsRemaining
        : game.turn?.actionSecondsRemaining,
    remote.receivedAt,
  );
  const reload = remote.reload;
  const ownTurn = game.turn?.playerId === game.me.playerId,
    discarding = ownTurn && game.turn?.phase === 'discard';
  const expired = seconds === 0,
    blocked = remote.busy || !!remote.error || expired || game.status !== 'active';
  const canPlay = ownTurn && game.turn?.phase === 'play' && !game.requiresResponse && !blocked;
  const { allowed, send, choose, chooseTarget, acceptDecision, discardCards, endTurn } =
    useGameActions({
      game,
      remote,
      cardSelection,
      blocked,
      ownTurn,
      discarding,
      canPlay,
      setHint,
      hideCardHint,
    });
  const activePlayer = game.players.find((p) => p.playerId === game.turn?.playerId);
  const selectedTarget = game.players.find((p) => p.playerId === targetId);
  const requiredDiscard = Math.max(0, game.me.hand.length - 7);
  const decisionId = game.decision?.decisionId ?? null;
  const soundEnabled = localStorage.getItem('samurai.sound') === 'true';
  useDecisionSound(decisionId, soundEnabled);
  useEffect(() => {
    clearSelection();
    setHint('');
    hideCardHint();
    if (game.requiresResponse) {
      if (onboardingOpen) closeOnboarding();
      setLog(false);
      window.dispatchEvent(new Event('samurai:interrupt'));
    }
  }, [
    game.turn?.turnId,
    game.turn?.phase,
    game.decision?.decisionId,
    game.requiresResponse,
    onboardingOpen,
    closeOnboarding,
    clearSelection,
    hideCardHint,
  ]);
  useEffect(() => {
    if (
      selection.kind !== 'idle' &&
      selection.kind !== 'discard' &&
      !game.me.hand.some((c) => c.cardInstanceId === selection.cardInstanceId)
    )
      clearSelection();
    retainCardsInHand();
  }, [game.me.hand, selection, clearSelection, retainCardsInHand]);
  const hasTargets =
    !selected || game.players.some((player) => !targetReason(game, selected, player));
  useEffect(() => {
    if (!hasTargets) {
      clearSelection();
      setHint('Доступные цели изменились. Выберите другую карту.');
    }
  }, [hasTargets, clearSelection]);
  useEffect(() => {
    if (expired) void reload();
  }, [expired, reload]);
  const ordered = [...game.players].sort((a, b) => a.seatPosition - b.seatPosition),
    selfIndex = ordered.findIndex((p) => p.playerId === game.me.playerId);
  const rotated = [
    ...ordered.slice(selfIndex + 1),
    ...ordered.slice(0, selfIndex),
    ordered[selfIndex],
  ].filter(Boolean);
  const players: BoardPlayer[] = rotated.map((p) => ({
    ...p,
    isSelf: p.playerId === game.me.playerId,
    visibleRole: p.playerId === game.me.playerId ? game.me.role : p.role,
    roleVariant: p.playerId === game.me.playerId ? game.me.roleVariant : p.roleVariant,
    targetable: !!selected && !targetReason(game, selected, p) && !blocked,
    unavailableReason: selected ? (targetReason(game, selected, p) ?? undefined) : undefined,
    active: p.playerId === game.turn?.playerId,
    needsResponse:
      game.publicEffect?.decisions.some(
        (d) => d.playerId === p.playerId && d.status === 'active',
      ) ?? false,
  }));
  const hit = (card: Card, x: number, y: number) => {
    const element =
      card.type === 'property' && !game.requiresResponse
        ? viewport.current?.querySelector('.board-seat--self')
        : center.current;
    const bounds = element?.getBoundingClientRect();
    return (
      !!bounds && x >= bounds.left && x <= bounds.right && y >= bounds.top && y <= bounds.bottom
    );
  };
  const cardDrag = useCardDrag<Card>({
    hitTest: hit,
    onDrop: choose,
    onDragStart: cardHint.hide,
    onMiss: (card) =>
      setHint(
        card.type === 'property'
          ? 'Перенесите свойство к своему персонажу.'
          : 'Карта осталась в руке. Перенесите её в зону розыгрыша.',
      ),
  });
  const drag = cardDrag.drag;
  const propertyDrag = drag?.card.type === 'property' && !game.requiresResponse;
  const table = useTableCards(game, selected);
  const message =
    game.status === 'finished'
      ? 'Партия завершена. Переходим к результатам…'
      : remote.busy
        ? 'Сервер обрабатывает действие…'
        : expired
          ? 'Время истекло. Ожидаем решения сервера.'
          : game.requiresResponse
            ? `${game.decision!.sourcePlayerName}: ${cardFace({ effectCode: game.decision!.effectCode, name: game.decision!.cardName }).name}. ${game.decision!.allowedChoices.includes('discard_weapon') ? 'Ответьте оружием из руки' : 'Ответьте Защитой'} или примите удар.`
            : discarding
              ? `Выберите ровно ${cardCount(requiredDiscard, true)} для сброса. Выбрано ${discard.length}.`
              : hint ||
                `${ownTurn ? 'Ваш ход' : `Ход: ${activePlayer?.name ?? '—'}`} · ${phaseNames[game.turn?.phase ?? ''] ?? 'Ожидание'}${canPlay ? ' · Нажмите карту или перетащите её.' : ''}`;
  return (
    <section className="live-game">
      <div className="live-game__top">
        <Link to="/games">
          <ArrowLeft size={16} /> Игры
        </Link>
        <span>
          Партия №{game.gameId} · {game.playerCount} игроков · Ход {game.turn?.number ?? '—'}
        </span>
        <div>
          <IconButton
            icon={RefreshCw}
            label="Обновить партию"
            disabled={remote.busy}
            onClick={() => void remote.reload()}
          />
          <IconButton icon={List} label="Журнал партии" onClick={() => setLog(true)} />
          <IconButton
            icon={CircleHelp}
            label="Как играть"
            onClick={() => setOnboardingOpen(true)}
          />
          <SettingsButton />
        </div>
      </div>
      {remote.error && (
        <div className="connection-banner" role="alert">
          {remote.error}
          <Button size="sm" onClick={() => void remote.reload()}>
            Переподключиться
          </Button>
        </div>
      )}
      {remote.commandError && (
        <div className="connection-banner" role="alert">
          {remote.commandError}
        </div>
      )}
      <div ref={viewport} className="target-board-viewport live-board-viewport">
        <div
          className={`target-board${propertyDrag ? ' is-property-dragging' : ''}${propertyDrag && drag?.over ? ' is-property-over' : ''}`}
          data-player-count={players.length}
          style={{ zoom: scale, '--table-scale': scale } as CSSProperties}
        >
          <img className="target-board__background" src={artwork.courtyard} alt="" fetchPriority="high" decoding="async" />
          <div className="target-board__vignette" />
          <header className="target-board__header">
            <AppLogo />
            <span className="board-phase">{phaseNames[game.turn?.phase ?? '']}</span>
          </header>
          <img className="target-board__outline" src="/artwork/table-outline.svg" alt="" />
          <BoardTargetPicker
            players={players}
            selecting={!!selected && !blocked}
            selectedId={targetId}
            onSelect={chooseTarget}
          />
          <DeckAndDeal
            game={game}
            boardRef={viewport}
            hiddenDiscardIds={table.cards.map((card) => card.id)}
          />
          <div
            ref={center}
            className={`table-center${drag && !propertyDrag ? ' is-dragging' : ''}${drag?.over && !propertyDrag ? ' is-over' : ''}`}
            role="region"
            aria-label="Зона розыгрыша"
          >
            {game.requiresResponse && (
              <span className="table-center__label">{game.decision!.sourcePlayerName} → Вы</span>
            )}
            <div className="table-center__cards">
              {table.cards.map((card) => (
                <TableCardView
                  key={card.key}
                  card={card}
                  boardRef={viewport}
                  onSettled={table.settle}
                />
              ))}
            </div>
          </div>
          <div className="board-own-hand" aria-label="Карты в вашей руке">
            {[
              game.me.hand.slice(0, Math.ceil(game.me.hand.length / 2)),
              game.me.hand.slice(Math.ceil(game.me.hand.length / 2)),
            ].map((cards, index) => (
              <div className="board-own-hand__group" key={index}>
                {cards.map((card) => (
                  <button
                    type="button"
                    draggable={false}
                    key={card.cardInstanceId}
                    className={`card-select${selected?.cardInstanceId === card.cardInstanceId || discard.includes(card.cardInstanceId) ? ' is-selected' : ''}${!allowed(card) ? ' is-ineligible' : ''}`}
                    aria-label={`${discarding ? 'Выбрать для сброса' : 'Разыграть'}: ${cardFace(card).name}`}
                    aria-pressed={
                      selected?.cardInstanceId === card.cardInstanceId ||
                      discard.includes(card.cardInstanceId)
                    }
                    aria-disabled={!allowed(card)}
                    aria-describedby={cardHint.id}
                    onPointerEnter={(event) => {
                      if (!drag && !selected) cardHint.show(event.currentTarget, cardFace(card));
                    }}
                    onPointerLeave={cardHint.hide}
                    onFocus={(event) => {
                      if (!selected) cardHint.show(event.currentTarget, cardFace(card));
                    }}
                    onBlur={cardHint.hide}
                    onKeyDown={(event) => {
                      if (event.key === 'Escape') cardHint.hide();
                    }}
                    onClick={() => {
                      if (!cardDrag.shouldSuppressClick()) choose(card);
                    }}
                    onPointerDown={(event) => {
                      cardDrag.start(card, event, allowed(card) && !discarding);
                    }}
                    onPointerMove={cardDrag.move}
                    onPointerUp={cardDrag.end}
                    onPointerCancel={cardDrag.cancel}
                  >
                    <GameCardFace {...cardFace(card)} size="hand" />
                  </button>
                ))}
              </div>
            ))}
          </div>
        </div>
      </div>
      <footer className="board-command-bar live-command-bar">
        <div className="live-command-bar__information">
          <span role="status">{message}</span>
          <ResponseStatus game={game} receivedAt={remote.receivedAt} />
        </div>
        <div>
          {seconds != null &&
            !(
              game.publicEffect?.status === 'active' &&
              game.publicEffect.activeDecisionSecondsRemaining != null
            ) && (
              <span
                className={`game-countdown${seconds <= 15 ? ' is-urgent' : ''}`}
                aria-label={`Осталось ${seconds} ${russianPlural(seconds, ['секунда', 'секунды', 'секунд'])}`}
              >
                {seconds} сек.
              </span>
            )}
          {game.status === 'active' && selected && (
            <Button
              disabled={remote.busy}
              onClick={() => {
                cardSelection.clear();
                setHint('');
              }}
            >
              Отмена
            </Button>
          )}
          {game.status === 'active' &&
            game.requiresResponse &&
            game.decision?.allowedChoices.includes('accept') && (
              <Button disabled={blocked} onClick={acceptDecision}>
                Принять удар
              </Button>
            )}
          {game.status === 'active' &&
            (discarding ? (
              <Button
                variant="primary"
                disabled={blocked || discard.length !== requiredDiscard}
                onClick={() => discardCards(discard, requiredDiscard)}
              >
                Сбросить {requiredDiscard}
              </Button>
            ) : (
              ownTurn && (
                <Button variant="primary" disabled={!canPlay} onClick={endTurn}>
                  Завершить ход
                </Button>
              )
            ))}
        </div>
      </footer>
      {selected && ['geisha', 'trick'].includes(selected.effectCode) && selectedTarget && (
        <GeishaDialog
          mode={selected.effectCode === 'trick' ? 'trick' : 'geisha'}
          key={selectedTarget.playerId}
          target={selectedTarget}
          busy={remote.busy}
          blocked={blocked}
          error={
            remote.commandError ||
            remote.error ||
            (expired ? 'Время действия истекло. Ожидаем обновления.' : '')
          }
          onClose={() => {
            cardSelection.clear();
            setHint('');
          }}
          onChoose={(choice) => {
            cardSelection.chooseCard(choice.targetZone);
            void send(
              selected,
              selectedTarget.playerId,
              selected.effectCode === 'trick' ? undefined : choice,
            );
          }}
        />
      )}
      <ResourceAnimations game={game} boardRef={viewport} />
      {cardHint.tooltip}
      {drag && (
        <div
          className="table-drag-preview"
          aria-hidden="true"
          style={{ left: drag.x, top: drag.y, transform: `translate(-50%, -60%) scale(${scale})` }}
        >
          <GameCardFace {...cardFace(drag.card)} size="hand" />
        </div>
      )}
      <GameOnboarding open={onboardingOpen} onClose={closeOnboarding} />
      {log && <GameLog game={game} onClose={() => setLog(false)} />}
    </section>
  );
}
