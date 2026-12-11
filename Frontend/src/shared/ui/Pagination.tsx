import { ChevronLeft, ChevronRight } from 'lucide-react';
import { IconButton } from './index';

export function Pagination({
  page,
  pageCount,
  onChange,
  disabled = false,
}: {
  page: number;
  pageCount: number;
  onChange: (page: number) => void;
  disabled?: boolean;
}) {
  if (pageCount <= 1) return null;
  const safePage = Math.max(1, Math.min(page, pageCount));
  return (
    <nav className="pagination" aria-label="Страницы списка">
      <IconButton
        icon={ChevronLeft}
        label="Предыдущая страница"
        disabled={disabled || safePage <= 1}
        onClick={() => onChange(safePage - 1)}
      />
      <span aria-live="polite">
        Страница <b>{safePage}</b> из {pageCount}
      </span>
      <IconButton
        icon={ChevronRight}
        label="Следующая страница"
        disabled={disabled || safePage >= pageCount}
        onClick={() => onChange(safePage + 1)}
      />
    </nav>
  );
}
