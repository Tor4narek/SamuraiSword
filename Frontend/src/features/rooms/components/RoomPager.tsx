import { Pagination } from '../../../shared/ui/Pagination';

export const LIMIT = 20;

export function Pager({
  total,
  page,
  onChange,
}: {
  total: number;
  page: number;
  onChange: (page: number) => void;
}) {
  return total > LIMIT ? (
    <Pagination page={page} pageCount={Math.ceil(total / LIMIT)} onChange={onChange} />
  ) : null;
}
