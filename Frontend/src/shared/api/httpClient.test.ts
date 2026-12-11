import { afterEach, describe, expect, it, vi } from 'vitest';
import { ApiError, request, SESSION_KEY } from './httpClient';

describe('HTTP client', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    sessionStorage.clear();
  });

  it('clears an expired session even when the 401 response is HTML', async () => {
    const dispatch = vi.spyOn(window, 'dispatchEvent');
    sessionStorage.setItem(SESSION_KEY, 'expired-token');
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('<html>expired</html>', { status: 401 })),
    );

    await expect(request('/me')).rejects.toMatchObject({ status: 401 });
    await expect(request('/me')).rejects.toMatchObject({ status: 401 });
    expect(sessionStorage.getItem(SESSION_KEY)).toBeNull();
    expect(
      dispatch.mock.calls.filter(([event]) => event.type === 'samurai:unauthorized'),
    ).toHaveLength(1);
  });

  it('accepts a 204 response as an empty result', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response(null, { status: 204 })),
    );
    await expect(request('/games/1/turn/end', { method: 'POST' })).resolves.toBeNull();
  });

  it('rejects unsafe integer IDs in JSON payloads', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('{"id":9007199254740992}', { status: 200 })),
    );
    await expect(request('/me')).rejects.toBeInstanceOf(ApiError);
  });
});
