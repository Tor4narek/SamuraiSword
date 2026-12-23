import { useState, type FormEvent } from 'react';
import { Button } from '../../../shared/ui/index';
import { PlayerCountSelector } from './RoomForms';
import './CreateGameForm.css';

export function CreateGameForm({
  onCreate,
  onCancel,
  pending = false,
  showTitle = true,
}: {
  onCreate: (count: 4 | 5 | 6 | 7, isPrivate: boolean) => void;
  onCancel: () => void;
  pending?: boolean;
  showTitle?: boolean;
}) {
  const [count, setCount] = useState<4 | 5 | 6 | 7>(6);
  const [isPrivate, setPrivate] = useState(false);
  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (!pending) onCreate(count, isPrivate);
  };
  return (
    <form className="create-game-form" onSubmit={submit}>
      {showTitle && <h2>Создать игру</h2>}
      <div className="create-game-form__controls">
        <PlayerCountSelector value={count} onChange={setCount} disabled={pending} />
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
        <p>
          Когда войдут {count} игроков, партия начнётся автоматически. Хост может начать раньше.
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
