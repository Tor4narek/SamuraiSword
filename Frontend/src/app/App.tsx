import { SessionProvider } from './runtime';
import { Routes } from './routing/Routes';
import { RouteErrorBoundary } from './RouteErrorBoundary';

export function App() {
  return (
    <RouteErrorBoundary>
      <SessionProvider>
        <Routes />
      </SessionProvider>
    </RouteErrorBoundary>
  );
}
