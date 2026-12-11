import type { ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';
import { AlertCircle, CircleHelp, Info, TriangleAlert } from 'lucide-react';
import { Button } from './index';

export function Skeleton({
  width,
  height = 12,
  className = '',
}: {
  width?: string | number;
  height?: string | number;
  className?: string;
}) {
  return <span className={`skeleton ${className}`} aria-hidden="true" style={{ width, height }} />;
}

export function SkeletonList({ rows = 3 }: { rows?: number }) {
  return (
    <div className="skeleton-stack" role="status" aria-label="Загружается список">
      <Skeleton className="skeleton--title" />
      {Array.from({ length: rows }, (_, index) => (
        <Skeleton className="skeleton--row" key={index} />
      ))}
    </div>
  );
}

export function EmptyState({
  icon: Icon = CircleHelp,
  title,
  description,
  action,
}: {
  icon?: LucideIcon;
  title: string;
  description?: string;
  action?: ReactNode;
}) {
  return (
    <div className="empty-state">
      <div className="empty-state__icon">
        <Icon size={22} />
      </div>
      <b>{title}</b>
      {description && <span>{description}</span>}
      {action}
    </div>
  );
}

export function ErrorState({
  title = 'Не удалось загрузить данные',
  description = 'Проверьте соединение и попробуйте ещё раз.',
  onRetry,
  loading = false,
}: {
  title?: string;
  description?: string;
  onRetry: () => void;
  loading?: boolean;
}) {
  return (
    <div className="error-state" role="alert">
      <AlertCircle size={20} />
      <div>
        <b>{title}</b>
        <span>{description}</span>
      </div>
      <Button size="sm" onClick={onRetry} disabled={loading}>
        {loading ? 'Загружаем…' : 'Повторить'}
      </Button>
    </div>
  );
}

const noticeIcon = { info: Info, warning: TriangleAlert, error: AlertCircle } as const;

export function InlineNotice({
  tone = 'info',
  title,
  children,
  action,
}: {
  tone?: 'info' | 'warning' | 'error';
  title?: string;
  children: ReactNode;
  action?: ReactNode;
}) {
  const Glyph = noticeIcon[tone];
  return (
    <aside className={`notice notice--${tone}`} role={tone === 'error' ? 'alert' : 'status'}>
      <Glyph size={17} />
      <div>
        {title && <b>{title}</b>}
        <span>{children}</span>
      </div>
      {action}
    </aside>
  );
}

export function Toast({
  tone = 'success',
  children,
  onClose,
}: {
  tone?: 'success' | 'error' | 'info';
  children: ReactNode;
  onClose?: () => void;
}) {
  return (
    <div
      className={`toast toast--${tone}`}
      role={tone === 'error' ? 'alert' : 'status'}
      aria-live="polite"
    >
      <span className="toast__mark" aria-hidden="true">
        {tone === 'error' ? '!' : '✓'}
      </span>
      <span>{children}</span>
      {onClose && (
        <button type="button" onClick={onClose} aria-label="Закрыть уведомление">
          ×
        </button>
      )}
    </div>
  );
}
