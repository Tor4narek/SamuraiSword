import { useState, type FormEvent } from 'react';
import { Button } from '../../../shared/ui/index';
import { PlayerCountSelector } from './RoomForms';

export function CreateGameForm({
  onCreate,
  onCancel,
  pending = false,
  showTitle = true,
}: {
  onCreate: (count: 4 | 5 | 6 | 7) => void;
  onCancel: () => void;
  pending?: boolean;
  showTitle?: boolean;
}) {
  const [count, setCount] = useState<4 | 5 | 6 | 7>(6);
  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (!pending) onCreate(count);
  };
  return (
    <form className="create-game-form" onSubmit={submit}>
      {showTitle && <h2>Создать игру</h2>}
      <div className="create-game-form__controls">
        <PlayerCountSelector value={count} onChange={setCount} disabled={pending} />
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
