export function russianPlural(count: number, forms: readonly [string, string, string]): string {
  const number = Math.abs(Math.trunc(count));
  const lastTwo = number % 100;
  const last = number % 10;
  return forms[
    lastTwo >= 11 && lastTwo <= 14 ? 2 : last === 1 ? 0 : last >= 2 && last <= 4 ? 1 : 2
  ];
}

export function cardCount(count: number, accusative = false): string {
  return `${count} ${russianPlural(count, [accusative ? 'карту' : 'карта', 'карты', 'карт'])}`;
}
