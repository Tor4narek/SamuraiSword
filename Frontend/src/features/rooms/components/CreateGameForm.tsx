import { useState, type FormEvent } from 'react';
import { Button } from '../../../shared/ui/index';
import { PlayerCountSelector } from './RoomForms';
import { SegmentedControl } from '../../../shared/ui/forms';
import type { RoomSettings } from '../contracts';
import type { GameMode } from '../../game/api/contracts';
import './CreateGameForm.css';

export function CreateGameForm({
  onCreate,
  onCancel,
  pending = false,
  showTitle = true,
}: {
  onCreate: (settings: RoomSettings) => void;
  onCancel: () => void;
  pending?: boolean;
  showTitle?: boolean;
}) {
  const [count, setCount] = useState<4 | 5 | 6 | 7>(6);
  const [isPrivate, setPrivate] = useState(false);
  const [mode, setMode] = useState<GameMode>('classic');
  const [actionSeconds, setActionSeconds] = useState(60);
  const [reactionSeconds, setReactionSeconds] = useState(20);
  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (!pending)
      onCreate({
        maxPlayers: count,
        isPrivate: mode === 'shared_table' || isPrivate,
        actionSeconds,
        reactionSeconds,
        ...(mode === 'shared_table' ? { mode } : {}),
      });
  };
  return (
    <form className="create-game-form" onSubmit={submit}>
      {showTitle && <h2>Создать игру</h2>}
      <div className="create-game-form__controls">
        <label className="field">
          <span className="field__label">Режим игры</span>
          <select
            className="input"
            value={mode}
            disabled={pending}
            onChange={(event) => setMode(event.target.value as GameMode)}
          >
            <option value="classic">Обычная игра</option>
            <option value="shared_table">Общий стол</option>
          </select>
        </label>
        <PlayerCountSelector value={count} onChange={setCount} disabled={pending} />
        <fieldset className="room-timer-field">
          <legend className="field__label">Время на действие</legend>
          <SegmentedControl
            label="Секунды на действие"
            value={actionSeconds}
            options={[30, 60, 90, 120].map((value) => ({ value, label: `${value} с` }))}
            onChange={setActionSeconds}
            disabled={pending}
          />
          <span className="field__hint">Отсчёт начинается заново после каждого действия.</span>
        </fieldset>
        <fieldset className="room-timer-field">
          <legend className="field__label">Время на ответ</legend>
          <SegmentedControl
            label="Секунды на ответ"
            value={reactionSeconds}
            options={[15, 20, 30].map((value) => ({ value, label: `${value} с` }))}
            onChange={setReactionSeconds}
            disabled={pending}
          />
          <span className="field__hint">Время игроку на ответ на эффект карты.</span>
        </fieldset>
        {mode === 'classic' && (
          <label className="private-room-option">
            <input
              type="checkbox"
              checked={isPrivate}
              disabled={pending}
              onChange={(event) => setPrivate(event.target.checked)}
            />
            <span>
              <strong>Закрытая комната</strong>
              <small>Видна только участникам. Подключение по коду приглашения.</small>
            </span>
          </label>
        )}
        <p>
          {mode === 'shared_table'
            ? 'Стол откроется на компьютере. Игроки присоединятся по QR-коду и подтвердят готовность с телефонов.'
            : `Когда войдут ${count} игроков, партия начнётся автоматически. Хост может начать раньше.`}
        </p>
      </div>
      <div className="create-game-form__actions">
        <Button onClick={onCancel} disabled={pending}>
          Отмена
        </Button>
        <Button type="submit" variant="primary" disabled={pending}>
          {pending ? 'Создаём…' : 'Создать игру'}
        </Button>
      </div>
    </form>
  );
}
