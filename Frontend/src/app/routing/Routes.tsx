import { lazy, Suspense, useEffect } from 'react';
import { useRoute, navigate, useSession } from '../runtime';
import { AuthPage } from '../../pages/auth/AuthPage';
import { CreatePage } from '../../pages/games/CreatePage';
import { GamesPage } from '../../pages/games/GamesPage';
import { HistoryPage } from '../../pages/history/HistoryPage';
import { LobbyPage } from '../../pages/lobby/LobbyPage';
import { ProfilePage } from '../../pages/profile/ProfilePage';
import { ResultPage } from '../../pages/result/ResultPage';
import { RulesPage } from '../../pages/rules/RulesPage';
import { Failure, Loading } from '../shared/Feedback';
import { Link } from '../shared/Link';
import { GamePage } from '../../pages/game/GamePage';
import { SharedTablePage } from '../../pages/game/SharedTablePage';
import { ControllerPage } from '../../pages/game/ControllerPage';
import { JoinRoomPage } from '../../pages/games/JoinRoomPage';

const ComponentsPage = import.meta.env.DEV
  ? lazy(() => import('../ComponentsPage').then((module) => ({ default: module.ComponentsPage })))
  : null;

function Redirect({ to }: { to: string }) {
  useEffect(() => navigate(to, true), [to]);
  return <Loading />;
}

export function Routes() {
  const path = useRoute();
  const session = useSession();

  useEffect(() => {
    document.documentElement.dataset.reducedMotion = String(
      localStorage.getItem('samurai.reducedMotion') === 'true',
    );
  }, []);

  if (session.loading)
    return (
      <main className="app-page">
        <Loading />
      </main>
    );
  if (path === '/login' || path === '/register') {
    return session.user ? (
      <Redirect to="/games" />
    ) : (
      <AuthPage key={path} register={path === '/register'} />
    );
  }
  if (session.error && !session.user) {
    return (
      <main className="app-page">
        <Failure message={session.error} retry={session.retry} />
        <Link to="/login" className="text-link">
          К форме входа
        </Link>
      </main>
    );
  }
  if (path === '/rules') return <RulesPage />;
  if (!session.user) return <Redirect to={`/login?returnTo=${encodeURIComponent(path)}`} />;
  if (path === '/' || path === '/dev/board') return <Redirect to="/games" />;
  if (path === '/games') return <GamesPage />;
  if (path === '/games/new') return <CreatePage />;
  if (path === '/history') return <HistoryPage />;
  if (path === '/profile') return <ProfilePage />;
  if (path === '/dev/components' && ComponentsPage)
    return (
      <Suspense fallback={<Loading />}>
        <ComponentsPage />
      </Suspense>
    );

  const invitation = path.match(/^\/games\/join(?:\/([a-z0-9]{6}))?$/i);
  if (invitation) return <JoinRoomPage key={path} code={invitation[1]} />;

  const match = path.match(/^\/games\/(\d+)(?:\/(lobby|result|table|controller))?$/);
  if (match && Number.isSafeInteger(Number(match[1])) && Number(match[1]) > 0) {
    const id = Number(match[1]);
    if (match[2] === 'lobby') return <LobbyPage key={id} id={id} />;
    if (match[2] === 'result') return <ResultPage key={id} id={id} />;
    if (match[2] === 'table') return <SharedTablePage key={id} id={id} />;
    if (match[2] === 'controller') return <ControllerPage key={id} id={id} />;
    return <GamePage key={id} id={id} />;
  }
  return (
    <main className="app-page">
      <Failure message="Страница не найдена." />
    </main>
  );
}
