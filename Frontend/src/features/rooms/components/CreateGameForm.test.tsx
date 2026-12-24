import { fireEvent, render, screen, within } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { CreateGameForm } from './CreateGameForm';

describe('CreateGameForm', () => {
  it('submits the selected room timers', () => {
    const onCreate = vi.fn();
    render(<CreateGameForm onCreate={onCreate} onCancel={() => {}} />);
    fireEvent.click(
      within(screen.getByRole('group', { name: 'Время на действие' })).getByRole('button', {
        name: '90 с',
      }),
    );
    fireEvent.click(
      within(screen.getByRole('group', { name: 'Время на ответ' })).getByRole('button', {
        name: '30 с',
      }),
    );
    fireEvent.click(screen.getByRole('button', { name: 'Создать игру' }));
    expect(onCreate).toHaveBeenCalledWith({
      maxPlayers: 6,
      isPrivate: false,
      actionSeconds: 90,
      reactionSeconds: 30,
    });
  });
});
