import { Link } from '../shared/Link';

export function AppLogo({ compact = false }: { compact?: boolean }) {
  return (
    <Link
      to="/games"
      className={`brand${compact ? ' brand--compact' : ''}`}
      aria-label="Меч самурая — к играм"
    >
      <img className="brand__sword" src="/figma/sword.png" alt="" />
      <span>
        МЕЧ
        <br />
        САМУРАЯ
      </span>
    </Link>
  );
}
