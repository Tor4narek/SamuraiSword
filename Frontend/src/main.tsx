import React from 'react';
import { createRoot } from 'react-dom/client';
import { App } from './app/App.tsx';
import './ui/styles.css';
import './ui/cards.css';
import './app/app.css';
import './app/rules.css';
import './app/cardInteractions.css';
import './app/resourceAnimations.css';
import { ModalHost } from './shared/ui/Dialog';

createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <ModalHost>
      <App />
    </ModalHost>
  </React.StrictMode>,
);
