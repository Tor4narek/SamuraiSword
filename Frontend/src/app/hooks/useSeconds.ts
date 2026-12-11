import { useEffect, useState } from 'react';

export function useSeconds(seconds: number | null | undefined, receivedAt: number) {
  const [now, setNow] = useState(Date.now());
  useEffect(() => {
    setNow(Date.now());
    const timer = setInterval(() => setNow(Date.now()), 250);
    return () => clearInterval(timer);
  }, [seconds, receivedAt]);
  return seconds == null
    ? null
    : Math.max(0, seconds - Math.floor(Math.max(0, now - receivedAt) / 1000));
}
