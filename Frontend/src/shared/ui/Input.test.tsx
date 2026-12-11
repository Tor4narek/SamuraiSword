import { fireEvent, render, screen } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { PasswordInput } from './Input';

describe('PasswordInput', () => {
  it('keeps the value controlled while toggling visibility', () => {
    const onChange = vi.fn();
    const { rerender } = render(
      <PasswordInput
        label="Пароль"
        value="secret-value"
        onChange={onChange}
        autoComplete="current-password"
      />,
    );

    const input = screen.getByLabelText('Пароль');
    expect((input as HTMLInputElement).type).toBe('password');
    expect((input as HTMLInputElement).value).toBe('secret-value');

    fireEvent.click(screen.getByRole('button', { name: 'Показать пароль' }));
    expect((screen.getByLabelText('Пароль') as HTMLInputElement).type).toBe('text');
    expect(screen.getByRole('button', { name: 'Скрыть пароль' })).toBeTruthy();

    fireEvent.change(input, { target: { value: 'next-value' } });
    expect(onChange).toHaveBeenCalledOnce();
    rerender(
      <PasswordInput
        label="Пароль"
        value="next-value"
        onChange={onChange}
        autoComplete="current-password"
      />,
    );
    expect((screen.getByLabelText('Пароль') as HTMLInputElement).value).toBe('next-value');
  });
});
