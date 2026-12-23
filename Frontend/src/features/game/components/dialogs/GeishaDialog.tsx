import { useEffect, useRef, useState } from 'react';
import type { Player } from '../../api/contracts';
import { Button } from '../../../../shared/ui/index';
import { Dialog, DialogFooter } from '../../../../shared/ui/Dialog';
import { GameCardBack, GameCardFace } from '../../../cards/components/GameCardFace';
import { cardFace } from '../../model/selectors';
import { russianPlural } from '../../../../shared/lib/russianNumbers';

type Selection = { targetZone: 'hand' | 'table'; targetCardInstanceId?: number };
export function GeishaDialog({
  target,
  busy,
  blocked,
  error,
  onClose,
  onChoose,
  mode = 'geisha',
}: {
  mode?: 'geisha' | 'trick';
  target: Player;
  busy: boolean;
  blocked: boolean;
  error: string;
  onClose: () => void;
  onChoose: (selection: Selection) => void;
}) {
  const [zone, setZone] = useState<'hand' | 'table' | null>(mode === 'trick' ? 'hand' : null),
    [picked, setPicked] = useState<number | null>(null);
  const root = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (zone) root.current?.querySelector<HTMLButtonElement>('button:not(:disabled)')?.focus();
  }, [zone]);
  const choose = (selection: Selection, index: number) => {
    if (blocked) return;
    setPicked(index);
    onChoose(selection);
  };
  return (
    <Dialog
      open
      title={`${mode === 'trick' ? 'Уловка' : 'Гейша'} · ${target.name}`}
      description={
        zone === 'hand'
          ? 'Выберите одну закрытую карту из руки.'
          : zone === 'table'
            ? 'Выберите открытое свойство для сброса.'
            : 'Откуда соперник должен сбросить карту?'
      }
      size="wide"
      dismissible={!busy}
      onClose={onClose}
    >
      <div ref={root} className="geisha-picker">
        {!zone ? (
          <div className="geisha-zones">
            <button
              type="button"
              className="geisha-zone"
              disabled={blocked || target.handCount === 0}
              onClick={() => setZone('hand')}
            >
              <div aria-hidden="true">
                <GameCardBack size="seat" />
              </div>
              <strong>Из руки</strong>
              <span>
                {target.handCount
                  ? `${target.handCount} ${russianPlural(target.handCount, ['закрытая карта', 'закрытые карты', 'закрытых карт'])}`
                  : 'В руке нет карт'}
              </span>
            </button>
            <button
              type="button"
              className="geisha-zone"
              disabled={blocked || target.table.length === 0}
              onClick={() => setZone('table')}
            >
              <div aria-hidden="true">
                {target.table[0] ? (
                  <GameCardFace
                    {...cardFace({ ...target.table[0], type: 'property' })}
                    size="seat"
                  />
                ) : (
                  <GameCardBack size="seat" />
                )}
              </div>
              <strong>Открытые свойства</strong>
              <span>
                {target.table.length
                  ? `${target.table.length} возле персонажа`
                  : 'Нет открытых свойств'}
              </span>
            </button>
          </div>
        ) : (
          <>
            <div className="geisha-cards" key={zone}>
              {zone === 'hand'
                ? Array.from({ length: target.handCount }, (_, index) => (
                    <button
                      type="button"
                      key={index}
                      disabled={blocked}
                      className={`card-select${picked === index ? ' is-chosen' : ''}`}
                      aria-label={`Выбрать закрытую карту ${index + 1}`}
                      onClick={() => choose({ targetZone: 'hand' }, index)}
                    >
                      <GameCardBack size="hand" />
                      <span>Карта {index + 1}</span>
                    </button>
                  ))
                : target.table.map((item, index) => (
                    <button
                      type="button"
                      key={item.cardInstanceId}
                      disabled={blocked}
                      className={`card-select${picked === index ? ' is-chosen' : ''}`}
                      aria-label={`Сбросить ${cardFace(item).name}`}
                      onClick={() =>
                        choose(
                          { targetZone: 'table', targetCardInstanceId: item.cardInstanceId },
                          index,
                        )
                      }
                    >
                      <GameCardFace {...cardFace({ ...item, type: 'property' })} size="hand" />
                      <span>{cardFace(item).name}</span>
                    </button>
                  ))}
            </div>
            {zone === 'hand' && (
              <p className="geisha-picker__note">
                {mode === 'trick'
                  ? 'Вы получите одну карту из закрытой руки соперника. Остальные карты останутся скрыты.'
                  : 'Карты руки скрыты. Соперник сбросит одну карту, не раскрывая остальные.'}
              </p>
            )}
            {(zone === 'hand' ? target.handCount : target.table.length) === 0 && (
              <p role="status">В этой зоне больше нет карт. Выберите другую.</p>
            )}
          </>
        )}
        {busy && (
          <p role="status">
            {mode === 'trick' ? 'Забираем выбранную карту…' : 'Сбрасываем выбранную карту…'}
          </p>
        )}
        {error && (
          <p className="field__error" role="alert">
            {error}
          </p>
        )}
      </div>
      <DialogFooter>
        {zone && mode === 'geisha' && (
          <Button
            disabled={busy}
            onClick={() => {
              setZone(null);
              setPicked(null);
            }}
          >
            Назад к выбору зоны
          </Button>
        )}
        <Button disabled={busy} onClick={onClose}>
          Отмена
        </Button>
      </DialogFooter>
    </Dialog>
  );
}
