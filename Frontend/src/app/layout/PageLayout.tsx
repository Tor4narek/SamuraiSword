import { type ReactNode } from 'react';
import { Header } from './Header';

export function PageLayout({
  title,
  children,
  actions,
}: {
  title: string;
  children: ReactNode;
  actions?: ReactNode;
}) {
  return (
    <>
      <Header />
      <main className="app-page">
        <div className="app-page__heading">
          <h1>{title}</h1>
          {actions}
        </div>
        {children}
      </main>
    </>
  );
}
