import { useId, useState, type InputHTMLAttributes } from 'react';
import { Eye, EyeOff } from 'lucide-react';
import { IconButton } from './Button';

type FieldProps = InputHTMLAttributes<HTMLInputElement> & {
  label: string;
  hint?: string;
  error?: string;
};

export function Input({ label, hint, error, ...props }: FieldProps) {
  const generatedId = useId();
  const id = props.id ?? `field-${generatedId.replaceAll(':', '')}`;
  return (
    <div className="field">
      <label className="field__label" htmlFor={id}>
        {label}
      </label>
      <input
        className={`input ${error ? 'input--error' : ''}`}
        id={id}
        aria-invalid={Boolean(error)}
        aria-describedby={error ? `${id}-error` : hint ? `${id}-hint` : undefined}
        {...props}
      />
      {error && (
        <span className="field__error" id={`${id}-error`}>
          {error}
        </span>
      )}
      {!error && hint && (
        <span className="field__hint" id={`${id}-hint`}>
          {hint}
        </span>
      )}
    </div>
  );
}

export function PasswordInput({
  id = 'password',
  label = 'Пароль',
  hint = 'От 8 до 128 символов',
  error,
  ...inputProps
}: Omit<FieldProps, 'label'> & { label?: string }) {
  const generatedId = useId();
  const inputId = id === 'password' ? `password-${generatedId.replaceAll(':', '')}` : id;
  const [visible, setVisible] = useState(false);
  return (
    <div className="field">
      <label className="field__label" htmlFor={inputId}>
        {label}
      </label>
      <div className="input-wrap">
        <input
          className="input"
          id={inputId}
          type={visible ? 'text' : 'password'}
          aria-invalid={Boolean(error)}
          aria-describedby={error ? `${inputId}-error` : hint ? `${inputId}-hint` : undefined}
          {...inputProps}
        />
        <IconButton
          type="button"
          icon={visible ? EyeOff : Eye}
          label={visible ? 'Скрыть пароль' : 'Показать пароль'}
          onClick={() => setVisible((value) => !value)}
        />
      </div>
      {error && (
        <span className="field__error" id={`${inputId}-error`}>
          {error}
        </span>
      )}
      {!error && hint && (
        <span className="field__hint" id={`${inputId}-hint`}>
          {hint}
        </span>
      )}
    </div>
  );
}
