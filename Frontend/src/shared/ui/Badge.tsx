import type { ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';

export function Badge({
  children,
  tone = 'neutral',
  dot = false,
}: {
  children: ReactNode;
  tone?: 'neutral' | 'success' | 'warning' | 'danger' | 'accent';
  dot?: boolean;
}) {
  return (
    <span className={`badge badge--${tone}`}>
      {dot && <i className="badge__dot" />}
      {children}
    </span>
  );
}

export function Counter({
  icon: Icon,
  value,
  label,
  tone = 'default',
}: {
  icon: LucideIcon;
  value: number | string;
  label: string;
  tone?: 'default' | 'red';
}) {
  return (
    <span className={`counter counter--${tone}`} aria-label={`${label}: ${value}`}>
      <Icon size={17} fill={tone === 'red' ? 'currentColor' : 'none'} />
      <b>{value}</b>
    </span>
  );
}

export function Status({
  children,
  status = 'waiting',
}: {
  children: ReactNode;
  status?: 'waiting' | 'active' | 'finished';
}) {
  const tone = status === 'active' ? 'success' : status === 'finished' ? 'neutral' : 'warning';
  return (
    <Badge tone={tone} dot>
      {children}
    </Badge>
  );
}
