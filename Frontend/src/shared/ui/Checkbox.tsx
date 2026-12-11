import type { ReactNode } from 'react';

export function Checkbox({
  checked,
  onChange,
  children,
}: {
  checked: boolean;
  onChange: (checked: boolean) => void;
  children: ReactNode;
}) {
  return (
    <label className="check-option">
      <input
        type="checkbox"
        checked={checked}
        onChange={(event) => onChange(event.target.checked)}
      />
      <span className="check-option__box">{checked && <span aria-hidden="true">✓</span>}</span>
      <span>{children}</span>
    </label>
  );
}
