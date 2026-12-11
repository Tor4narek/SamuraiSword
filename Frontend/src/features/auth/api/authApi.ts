import { request } from '../../../shared/api/httpClient';
import type { AuthResponse, User } from '../contracts';

export const authApi = {
  login: (login: string, password: string) =>
    request<AuthResponse>('/auth/login', { method: 'POST', body: { login, password } }),
  register: (login: string, name: string, password: string) =>
    request<AuthResponse>('/auth/register', { method: 'POST', body: { login, name, password } }),
  currentUser: (signal?: AbortSignal) => request<User>('/me', { signal }),
};
