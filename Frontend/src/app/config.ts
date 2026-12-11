function milliseconds(value: unknown, fallback: number) {
  const parsed = Number(value);
  return Number.isFinite(parsed) && parsed >= 500 && parsed <= 60000 ? parsed : fallback;
}
export const polling = {
  gameMs: milliseconds(import.meta.env.VITE_GAME_POLL_MS, 2000),
  listMs: milliseconds(import.meta.env.VITE_LIST_POLL_MS, 10000),
  hiddenMs: milliseconds(import.meta.env.VITE_HIDDEN_POLL_MS, 30000),
};
