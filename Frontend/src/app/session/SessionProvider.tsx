import { createContext, useCallback, useContext, useEffect, useState, type ReactNode } from 'react';
import { SESSION_KEY, errorText, ApiError } from '../../shared/api/httpClient';
import { authApi } from '../../features/auth/api/authApi';
import type { AuthResponse, User } from '../../features/auth/contracts';
import { navigate } from '../routing';

type Session = {
  user: User | null;
  loading: boolean;
  error: string;
  initial: AuthResponse | null;
  login: (value: AuthResponse) => void;
  logout: () => void;
  retry: () => void;
};

export const SessionContext = createContext<Session>(null!);

export const useSession = () => useContext(SessionContext);

export function SessionProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null>(null),
    [initial, setInitial] = useState<AuthResponse | null>(null),
    [loading, setLoading] = useState(true),
    [error, setError] = useState(''),
    [attempt, setAttempt] = useState(0);
  const logout = useCallback(() => {
    sessionStorage.removeItem(SESSION_KEY);
    setUser(null);
    setInitial(null);
    setError('');
  }, []);
  useEffect(() => {
    const handle = () => {
      logout();
      navigate(`/login?returnTo=${encodeURIComponent(location.pathname)}`, true);
    };
    window.addEventListener('samurai:unauthorized', handle);
    return () => window.removeEventListener('samurai:unauthorized', handle);
  }, [logout]);
  useEffect(() => {
    const controller = new AbortController();
    setLoading(true);
    setError('');
    if (!sessionStorage.getItem(SESSION_KEY)) {
      setLoading(false);
      return;
    }
    authApi
      .currentUser(controller.signal)
      .then(setUser)
      .catch((e) => {
        if (!controller.signal.aborted && !(e instanceof ApiError && e.status === 401))
          setError(errorText(e));
      })
      .finally(() => {
        if (!controller.signal.aborted) setLoading(false);
      });
    return () => controller.abort();
  }, [attempt]);
  return (
    <SessionContext.Provider
      value={{
        user,
        loading,
        error,
        initial,
        login: (value) => {
          sessionStorage.setItem(SESSION_KEY, value.accessToken);
          setUser(value.user);
          setInitial(value);
          setError('');
        },
        logout,
        retry: () => setAttempt((n) => n + 1),
      }}
    >
      {children}
    </SessionContext.Provider>
  );
}
