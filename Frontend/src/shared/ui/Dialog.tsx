import {
  createContext,
  useContext,
  useEffect,
  useId,
  useRef,
  useState,
  type ReactNode,
} from 'react';
import { createPortal } from 'react-dom';
import { X } from 'lucide-react';
import { Button } from './index';

const ModalTargetContext = createContext<HTMLElement | null>(null);

export function ModalHost({ children }: { children: ReactNode }) {
  const [target, setTarget] = useState<HTMLElement | null>(null);
  useEffect(() => {
    const node = document.createElement('div');
    node.className = 'modal-host';
    document.body.append(node);
    setTarget(node);
    return () => node.remove();
  }, []);
  return (
    <ModalTargetContext.Provider value={target}>
      {target ? children : null}
    </ModalTargetContext.Provider>
  );
}

export function DialogHeader({
  title,
  description,
  onClose,
  dismissible = true,
  labelledBy = 'dialog-title',
}: {
  title: string;
  description?: string;
  onClose?: () => void;
  dismissible?: boolean;
  labelledBy?: string;
}) {
  return (
    <header className="dialog__header">
      <div>
        <h2 id={labelledBy}>{title}</h2>
        {description && <p id={`${labelledBy}-description`}>{description}</p>}
      </div>
      {dismissible && onClose && (
        <button type="button" className="icon-button" aria-label="Закрыть окно" onClick={onClose}>
          <X size={20} />
        </button>
      )}
    </header>
  );
}

export function DialogBody({ children }: { children: ReactNode }) {
  return <div className="dialog__body">{children}</div>;
}
export function DialogFooter({ children }: { children: ReactNode }) {
  return <footer className="dialog__footer">{children}</footer>;
}

export function Dialog({
  open,
  title,
  description,
  children,
  onClose,
  labelledBy,
  dismissible = true,
  appearance = 'dialog',
  size = 'default',
}: {
  open: boolean;
  title: string;
  description?: string;
  children: ReactNode;
  onClose: () => void;
  labelledBy?: string;
  dismissible?: boolean;
  appearance?: 'dialog' | 'drawer';
  size?: 'default' | 'wide' | 'compact';
}) {
  const generatedId = useId();
  const titleId = labelledBy ?? `dialog-${generatedId}`;
  const portalTarget = useContext(ModalTargetContext);
  const panelRef = useRef<HTMLElement>(null);
  const returnFocusRef = useRef<HTMLElement | null>(null);
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;
  useEffect(() => {
    if (!open) return;
    returnFocusRef.current =
      document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const previousOverflow = document.body.style.overflow;
    const root = document.getElementById('root');
    const previousInert = root?.inert ?? false;
    if (root) root.inert = true;
    document.body.style.overflow = 'hidden';
    const firstControl = panelRef.current?.querySelector<HTMLElement>(
      '[data-autofocus],input:not(:disabled),button:not(:disabled)',
    );
    (firstControl ?? panelRef.current)?.focus();
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape' && dismissible) onCloseRef.current();
      if (event.key === 'Tab' && panelRef.current) {
        const items = Array.from(
          panelRef.current.querySelectorAll<HTMLElement>(
            'button:not(:disabled), a[href], input:not(:disabled), select:not(:disabled), textarea:not(:disabled), [tabindex]:not([tabindex="-1"])',
          ),
        ).filter((element) => element.getClientRects().length > 0);
        if (!items.length) {
          event.preventDefault();
          return;
        }
        const first = items[0],
          last = items[items.length - 1];
        if (
          event.shiftKey &&
          (document.activeElement === first || document.activeElement === panelRef.current)
        ) {
          event.preventDefault();
          last.focus();
        } else if (!event.shiftKey && document.activeElement === last) {
          event.preventDefault();
          first.focus();
        }
      }
    };
    document.addEventListener('keydown', onKeyDown);
    return () => {
      document.removeEventListener('keydown', onKeyDown);
      document.body.style.overflow = previousOverflow;
      if (root) root.inert = previousInert;
      returnFocusRef.current?.focus();
    };
  }, [open, dismissible]);
  if (!open) return null;
  return createPortal(
    <div
      className={`dialog-overlay${appearance === 'drawer' ? ' dialog-overlay--drawer' : ''}`}
      onMouseDown={(event) => {
        if (dismissible && event.target === event.currentTarget) onClose();
      }}
    >
      <section
        className={`dialog dialog--${size}${appearance === 'drawer' ? ' dialog--drawer' : ''}`}
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        aria-describedby={description ? `${titleId}-description` : undefined}
        tabIndex={-1}
        ref={panelRef}
      >
        <DialogHeader
          title={title}
          description={description}
          onClose={onClose}
          dismissible={dismissible}
          labelledBy={titleId}
        />
        <DialogBody>{children}</DialogBody>
      </section>
    </div>,
    portalTarget ?? document.body,
  );
}

export function Drawer(props: Omit<Parameters<typeof Dialog>[0], 'appearance'>) {
  return <Dialog {...props} appearance="drawer" />;
}

export function ConfirmDialog({
  open,
  title = 'Подтвердите действие',
  description,
  confirmLabel = 'Подтвердить',
  cancelLabel = 'Отмена',
  danger = false,
  loading = false,
  onConfirm,
  onClose,
}: {
  open: boolean;
  title?: string;
  description: string;
  confirmLabel?: string;
  cancelLabel?: string;
  danger?: boolean;
  loading?: boolean;
  onConfirm: () => void;
  onClose: () => void;
}) {
  return (
    <Dialog
      open={open}
      title={title}
      description={description}
      onClose={onClose}
      dismissible={!loading}
      size="compact"
    >
      <DialogFooter>
        <Button type="button" variant="ghost" disabled={loading} onClick={onClose}>
          {cancelLabel}
        </Button>
        <Button
          type="button"
          variant={danger ? 'danger' : 'primary'}
          disabled={loading}
          onClick={onConfirm}
        >
          {loading ? 'Подождите…' : confirmLabel}
        </Button>
      </DialogFooter>
    </Dialog>
  );
}
