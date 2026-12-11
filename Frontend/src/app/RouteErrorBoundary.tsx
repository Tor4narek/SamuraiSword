import { Component, type ReactNode } from 'react';
import { Button } from '../shared/ui/index';

export class RouteErrorBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };
  static getDerivedStateFromError() {
    return { failed: true };
  }
  render() {
    if (this.state.failed)
      return (
        <main className="app-page">
          <h1>Не удалось открыть страницу</h1>
          <p role="alert">Обновите страницу, чтобы заново получить данные с сервера.</p>
          <Button onClick={() => location.reload()}>Обновить страницу</Button>{' '}
          <a className="text-link" href="/games">
            К играм
          </a>
        </main>
      );
    return this.props.children;
  }
}
