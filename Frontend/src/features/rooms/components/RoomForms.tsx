import { useId, useState, type FormEvent } from 'react';
import { Search } from 'lucide-react';
import { Button } from '../../../shared/ui';
import { FieldError, SegmentedControl } from '../../../shared/ui/forms';

export function CodeInput({
  value,
  onChange,
  label = 'Код игры',
  error,
  disabled = false,
}: {
  value: string;
  onChange: (value: string) => void;
  label?: string;
  error?: string;
  disabled?: boolean;
}) {
  const id = useId();
  const describedBy = error ? `${id}-error` : `${id}-hint`;
  return (
    <div className="field">
      <label className="field__label" htmlFor={id}>
        {label}
      </label>
      <input
        id={id}
        className={`input code-input${error ? ' input--error' : ''}`}
        value={value
          .toUpperCase()
          .replace(/[^A-Z0-9]/g, '')
          .slice(0, 6)}
        onChange={(event) =>
          onChange(
            event.target.value
              .toUpperCase()
              .replace(/[^A-Z0-9]/g, '')
              .slice(0, 6),
          )
        }
        autoComplete="off"
        autoCapitalize="characters"
        inputMode="text"
        maxLength={6}
        aria-invalid={Boolean(error)}
        aria-describedby={describedBy}
        disabled={disabled}
      />
      {error ? (
        <FieldError id={`${id}-error`}>{error}</FieldError>
      ) : (
        <span className="field__hint" id={`${id}-hint`}>
          Шесть символов из приглашения
        </span>
      )}
    </div>
  );
}

export function PlayerCountSelector({
  value,
  onChange,
  disabled = false,
}: {
  value: 4 | 5 | 6 | 7;
  onChange: (value: 4 | 5 | 6 | 7) => void;
  disabled?: boolean;
}) {
  return (
    <fieldset className="player-count">
      <legend className="field__label">Количество игроков</legend>
      <SegmentedControl
        value={value}
        label="Максимум игроков"
        disabled={disabled}
        options={[4, 5, 6, 7].map((count) => ({
          value: count as 4 | 5 | 6 | 7,
          label: String(count),
        }))}
        onChange={onChange}
      />
      <span className="field__hint">При заполнении комнаты партия начнётся автоматически.</span>
    </fieldset>
  );
}

export function JoinByCodeForm({
  onFind,
  loading = false,
  initialCode = '',
  submitLabel = 'Найти игру',
}: {
  onFind: (code: string) => void;
  loading?: boolean;
  initialCode?: string;
  submitLabel?: string;
}) {
  const [code, setCode] = useState(initialCode.toUpperCase().slice(0, 6));
  const [error, setError] = useState('');
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const normalized = code
      .toUpperCase()
      .replace(/[^A-Z0-9]/g, '')
      .slice(0, 6);
    if (normalized.length !== 6) {
      setError('Введите код из шести символов.');
      return;
    }
    setError('');
    onFind(normalized);
  };
  return (
    <form className="join-code-form" onSubmit={submit} noValidate>
      <CodeInput
        value={code}
        onChange={(next) => {
          setCode(next);
          if (error) setError('');
        }}
        error={error}
        disabled={loading}
      />
      <div className="join-code-form__action">
        <Button type="submit" variant="primary" icon={Search} disabled={loading}>
          {loading ? 'Подождите…' : submitLabel}
        </Button>
      </div>
    </form>
  );
}
