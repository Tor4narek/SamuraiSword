import { type ReactNode } from 'react';
import { Button } from '../../shared/ui/index';
import { Link } from './Link';

export function Message({ children, error = false }: { children: ReactNode; error?: boolean }) {
  return (
    <p
      className={`app-message${error ? ' app-message--error' : ''}`}
      role={error ? 'alert' : 'status'}
    >
      {children}
    </p>
  );
}

export function Loading() {
  return <Message>Загрузка…</Message>;
}

export function Failure({ message, retry }: { message: string; retry?: () => unknown }) {
  return (
    <div className="app-failure">
      <Message error>{message}</Message>
      {retry && <Button onClick={() => void retry()}>Повторить загрузку</Button>}
      <Link to="/games" className="text-link">
        К списку игр
      </Link>
    </div>
  );
}
