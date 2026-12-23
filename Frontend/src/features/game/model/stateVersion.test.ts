import { describe, expect, it } from 'vitest';
import type { GameState } from '../api/contracts';
import { newerSnapshot } from './stateVersion';

const state = (stateVersion: number, serverTime: string, gameId = 1) =>
  ({ gameId, stateVersion, serverTime }) as GameState;

describe('newerSnapshot', () => {
  const first = state(4, '2026-01-01T12:00:00Z');
  it('rejects older revisions and older responses at the same revision', () => {
    expect(newerSnapshot(first, state(3, '2026-01-01T12:00:01Z'))).toBe(first);
    expect(newerSnapshot(first, state(4, '2026-01-01T11:59:59Z'))).toBe(first);
  });
  it('accepts a newer revision or a newer timer snapshot', () => {
    const updated = state(5, '2026-01-01T12:00:01Z');
    const timer = state(4, '2026-01-01T12:00:01Z');
    expect(newerSnapshot(first, updated)).toBe(updated);
    expect(newerSnapshot(first, timer)).toBe(timer);
  });
  it('accepts a different game', () => {
    const other = state(1, '2026-01-01T12:00:00Z', 2);
    expect(newerSnapshot(first, other)).toBe(other);
  });
});
