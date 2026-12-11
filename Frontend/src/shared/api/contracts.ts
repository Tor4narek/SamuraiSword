export interface Page<T> {
  items: T[];
  limit: number;
  offset: number;
  total: number;
}
