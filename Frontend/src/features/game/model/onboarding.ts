const key = (userId: number) => `samurai.onboarding.v1.${userId}`;

export function hasSeenOnboarding(userId: number): boolean {
  try {
    return localStorage.getItem(key(userId)) === 'done';
  } catch {
    return false;
  }
}

export function markOnboardingSeen(userId: number): void {
  try {
    localStorage.setItem(key(userId), 'done');
  } catch {
    // The guide can still be closed when storage is unavailable.
  }
}
