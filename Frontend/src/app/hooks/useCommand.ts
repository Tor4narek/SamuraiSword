import { useRef, useState } from 'react';
import { errorText } from '../../shared/api/httpClient';

export function useCommand() {
  const [busy, setBusy] = useState(false),
    [error, setError] = useState('');
  const locked = useRef(false);
  const run = async <T>(action: () => Promise<T>): Promise<T | undefined> => {
    if (locked.current) return;
    locked.current = true;
    setBusy(true);
    setError('');
    try {
      return await action();
    } catch (e) {
      setError(errorText(e));
    } finally {
      locked.current = false;
      setBusy(false);
    }
  };
  return { busy, error, run };
}
