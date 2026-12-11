import { act, renderHook, waitFor } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { useRemote } from './useRemote';

function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (reason?: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
}

describe('useRemote lifecycle', () => {
  it('does not apply an old page response after the key changes', async () => {
    const oldRequest = deferred<string>();
    const loadOld = vi.fn(() => oldRequest.promise);
    const loadNew = vi.fn(async () => 'new page');
    const { result, rerender } = renderHook(
      ({ page, loader }: { page: string; loader: (signal: AbortSignal) => Promise<string> }) =>
        useRemote(page, loader),
      { initialProps: { page: 'old', loader: loadOld } },
    );

    await waitFor(() => expect(loadOld).toHaveBeenCalledOnce());
    rerender({ page: 'new', loader: loadNew });
    await waitFor(() => expect(result.current.data).toBe('new page'));

    await act(async () => oldRequest.resolve('stale page'));
    expect(result.current.data).toBe('new page');
  });

  it('does not refresh the new key when a previous key mutation finishes', async () => {
    const oldMutation = deferred<void>();
    const loadOld = vi.fn(async () => 'old page');
    const loadNew = vi.fn(async () => 'new page');
    const { result, rerender } = renderHook(
      ({ page, loader }: { page: string; loader: (signal: AbortSignal) => Promise<string> }) =>
        useRemote(page, loader),
      { initialProps: { page: 'old', loader: loadOld } },
    );
    await waitFor(() => expect(result.current.data).toBe('old page'));

    let mutation!: Promise<boolean>;
    act(() => {
      mutation = result.current.mutate(() => oldMutation.promise);
    });
    rerender({ page: 'new', loader: loadNew });
    await waitFor(() => expect(result.current.data).toBe('new page'));

    await act(async () => {
      oldMutation.resolve();
      await mutation;
    });
    expect(loadNew).toHaveBeenCalledOnce();
    expect(result.current.data).toBe('new page');
  });
});
