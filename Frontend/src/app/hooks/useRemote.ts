import { useCallback, useEffect, useRef, useState } from 'react';
import { polling } from '../config';
import { errorText } from '../../shared/api/httpClient';

function closeLifecycle(ref: { current: number }, owner: number) {
  if (ref.current === owner) ref.current = owner + 1;
}

/** One snapshot request at a time; abort stale reads before mutation, never retry a mutation. */
export function useRemote<T>(
  key: string,
  loader: (signal: AbortSignal) => Promise<T>,
  interval = 0,
  seed?: T,
  skipInitialLoad = false,
) {
  const [data, setData] = useState<T | undefined>(seed),
    [error, setError] = useState(''),
    [commandError, setCommandError] = useState(''),
    [loading, setLoading] = useState(!seed),
    [busy, setBusy] = useState(false),
    [receivedAt, setReceivedAt] = useState(0);
  const lastRead = useRef(0);
  const loaderRef = useRef(loader);
  loaderRef.current = loader;
  const seedRef = useRef(seed);
  seedRef.current = seed;
  const controller = useRef<AbortController | null>(null),
    sequence = useRef(0),
    lifecycle = useRef(0),
    paused = useRef(false),
    commandLock = useRef(false),
    alive = useRef(false),
    running = useRef(false);
  const reload = useCallback(async () => {
    if (paused.current || running.current || !alive.current) return;
    running.current = true;
    lastRead.current = Date.now();
    const serial = ++sequence.current;
    const owner = lifecycle.current;
    const abort = new AbortController();
    controller.current = abort;
    try {
      const next = await loaderRef.current(abort.signal);
      if (alive.current && owner === lifecycle.current && serial === sequence.current) {
        setData(next);
        setReceivedAt(Date.now());
        setError('');
      }
    } catch (e) {
      if (
        alive.current &&
        owner === lifecycle.current &&
        !abort.signal.aborted &&
        serial === sequence.current
      )
        setError(errorText(e));
    } finally {
      if (owner === lifecycle.current && serial === sequence.current) {
        running.current = false;
        if (alive.current) setLoading(false);
      }
    }
  }, []);
  const abortActiveRead = useCallback(() => controller.current?.abort(), []);
  const invalidateReads = useCallback(() => {
    sequence.current++;
  }, []);
  useEffect(() => {
    const owner = ++lifecycle.current;
    alive.current = true;
    paused.current = false;
    running.current = false;
    commandLock.current = false;
    setBusy(false);
    const currentSeed = seedRef.current;
    setData(currentSeed);
    setLoading(!currentSeed);
    setError('');
    setCommandError('');
    setReceivedAt(currentSeed ? Date.now() : 0);
    // A fresh seed (for example the game list returned by login) can be shown
    // immediately and refreshed by the interval, without an identical request on mount.
    if (!skipInitialLoad || currentSeed === undefined) void reload();
    const tick = window.setInterval(() => {
      if (
        document.visibilityState === 'visible' ||
        Date.now() - lastRead.current >= polling.hiddenMs
      )
        void reload();
    }, interval || 2147483647);
    const focus = () => void reload();
    window.addEventListener('focus', focus);
    window.addEventListener('online', focus);
    document.addEventListener('visibilitychange', focus);
    return () => {
      closeLifecycle(lifecycle, owner);
      alive.current = false;
      invalidateReads();
      abortActiveRead();
      running.current = false;
      clearInterval(tick);
      window.removeEventListener('focus', focus);
      window.removeEventListener('online', focus);
      document.removeEventListener('visibilitychange', focus);
    };
  }, [key, interval, reload, abortActiveRead, invalidateReads, skipInitialLoad]);
  const mutate = useCallback(
    async (action: () => Promise<unknown>) => {
      if (commandLock.current || !alive.current) return false;
      const owner = lifecycle.current;
      commandLock.current = true;
      paused.current = true;
      setBusy(true);
      setCommandError('');
      invalidateReads();
      abortActiveRead();
      running.current = false;
      let success = false;
      try {
        await action();
        success = true;
      } catch (e) {
        if (alive.current && owner === lifecycle.current) setCommandError(errorText(e));
      } finally {
        if (owner === lifecycle.current) {
          paused.current = false;
          try {
            if (alive.current) await reload();
          } finally {
            commandLock.current = false;
            if (alive.current) setBusy(false);
          }
        }
      }
      return success;
    },
    [reload, abortActiveRead, invalidateReads],
  );
  return { data, error, commandError, loading, busy, receivedAt, reload, mutate };
}
