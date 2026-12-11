import type { AnchorHTMLAttributes, HTMLAttributes, ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';

export function Typography({
  as: Tag = 'p',
  variant = 'body',
  children,
  className = '',
  ...props
}: {
  as?: 'h1' | 'h2' | 'h3' | 'p' | 'span' | 'small';
  variant?: 'display' | 'title' | 'body' | 'muted' | 'eyebrow';
  children: ReactNode;
  className?: string;
} & HTMLAttributes<HTMLElement>) {
  return (
    <Tag className={`type type--${variant} ${className}`} {...props}>
      {children}
    </Tag>
  );
}

export function Divider({ label }: { label?: string }) {
  return label ? (
    <div className="divider divider--label">
      <span>{label}</span>
    </div>
  ) : (
    <hr className="divider" />
  );
}

export function Surface({
  as: Tag = 'section',
  children,
  className = '',
  ...props
}: {
  as?: 'section' | 'div' | 'article';
  children: ReactNode;
  className?: string;
} & HTMLAttributes<HTMLElement>) {
  return (
    <Tag className={`surface ${className}`} {...props}>
      {children}
    </Tag>
  );
}

export function PageContainer({
  children,
  className = '',
  ...props
}: { children: ReactNode; className?: string } & HTMLAttributes<HTMLElement>) {
  return (
    <main className={`page-container ${className}`} {...props}>
      {children}
    </main>
  );
}

export function TextLink({ children, ...props }: AnchorHTMLAttributes<HTMLAnchorElement>) {
  return (
    <a className="text-link" {...props}>
      {children}
    </a>
  );
}

export function Tooltip({ label, children }: { label: string; children: ReactNode }) {
  return (
    <span className="tooltip" tabIndex={0} aria-label={label}>
      <span className="tooltip__trigger">{children}</span>
      <span className="tooltip__content" role="tooltip">
        {label}
      </span>
    </span>
  );
}

export function Spinner({ label = 'Загрузка' }: { label?: string }) {
  return <span className="spinner" role="status" aria-label={label} />;
}

export function Icon({
  glyph: Glyph,
  label,
  size = 18,
}: {
  glyph: LucideIcon;
  label?: string;
  size?: number;
}) {
  return (
    <Glyph
      size={size}
      aria-hidden={label ? undefined : true}
      aria-label={label}
      role={label ? 'img' : undefined}
    />
  );
}
