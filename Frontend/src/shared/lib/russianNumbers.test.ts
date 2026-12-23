import { describe, expect, it } from 'vitest';
import { cardCount } from './russianNumbers';

describe('cardCount', () => {
  it.each([
    [0, '0 карт'],
    [1, '1 карта'],
    [2, '2 карты'],
    [5, '5 карт'],
    [11, '11 карт'],
    [21, '21 карта'],
  ])('formats %i', (count, expected) => expect(cardCount(count)).toBe(expected));
  it('uses the accusative after a command', () => expect(cardCount(1, true)).toBe('1 карту'));
});
