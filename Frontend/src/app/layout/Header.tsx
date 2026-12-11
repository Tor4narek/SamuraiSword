import { Button } from '../../shared/ui/index';
import { AppLogo } from './AppLogo';
import { navigate } from '../runtime';
import { Link } from '../shared/Link';
import { SettingsButton } from './SettingsButton';

export function Header() {
  return (
    <header className="app-header">
      <AppLogo />
      <nav aria-label="Основная навигация">
        <Link to="/games">Игры</Link>
        <Link to="/history">История</Link>
        <Link to="/rules">Правила</Link>
        <Link to="/profile">Профиль</Link>
        <SettingsButton />
        <Button variant="primary" onClick={() => navigate('/games/new')}>
          Создать игру
        </Button>
      </nav>
    </header>
  );
}
