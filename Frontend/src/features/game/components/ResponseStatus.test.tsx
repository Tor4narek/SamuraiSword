import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import type { GameState } from '../api/contracts';
import { ResponseStatus } from './ResponseStatus';

function state(): GameState {
  return {
    status: 'active',
    me: { playerId: 1 },
    players: [
      { playerId: 1, name: 'Акира' },
      { playerId: 2, name: 'Мусаси' },
      { playerId: 3, name: 'Юки' },
    ],
    publicEffect: {
      status: 'active',
      activeDecisionSecondsRemaining: 20,
      decisions: [
        { playerId: 2, status: 'active' },
        { playerId: 3, status: 'pending' },
      ],
    },
  } as unknown as GameState;
}

describe('response status', () => {
  afterEach(cleanup);
  it('shows the responding player, time and queue to everyone', () => {
    render(<ResponseStatus game={state()} receivedAt={Date.now()} />);
    expect(screen.getByRole('status').textContent).toContain('Ожидаем ответ · Мусаси');
    expect(screen.getByText('20 сек.')).toBeTruthy();
    expect(screen.getByText('Далее: Юки')).toBeTruthy();
  });

  it('identifies the current player’s response and clears labels after the game', () => {
    const game = state();
    game.me.playerId = 2;
    const view = render(<ResponseStatus game={game} receivedAt={Date.now()} />);
    expect(screen.getByRole('status').textContent).toContain('Ваш ответ');
    view.rerender(
      <ResponseStatus game={{ ...game, status: 'finished' }} receivedAt={Date.now()} />,
    );
    expect(screen.queryByRole('status')).toBeNull();
  });
});
