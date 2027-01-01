export const SESSION_KEY = 'samurai.session';
export class ApiError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
  ) {
    super(message);
  }
}
let unauthorizedDispatchPending = false;
const translations: Record<string, string> = {
  'Not playable turn': 'Сейчас нельзя разыграть карту. Обновляем состояние партии.',
  'Weapon limit reached': 'Вы уже использовали доступное оружие за этот ход.',
  'Target is out of weapon range': 'Цель недоступна для этого оружия.',
  'Invalid target': 'Этого игрока нельзя выбрать целью.',
  'Decision unavailable': 'Время ответа истекло или решение уже принято.',
  'Game not found.': 'Игра не найдена.',
  'Game not found': 'Комната не найдена. Проверьте код.',
  'The room is full': 'В комнате уже заняты все места.',
  'The game has already started': 'Партия уже началась. Войти могут только её участники.',
  'Wait for all players to be ready': 'Дождитесь готовности всех участников.',
  'Only the host can open the shared table': 'Общий стол может открыть только хост.',
};
export function errorText(error: unknown) {
  if (error instanceof ApiError) {
    if (error.status === 409 && /login|users/i.test(error.message))
      return 'Этот логин уже занят. Выберите другой.';
    if (translations[error.message]) return translations[error.message];
    return (
      (
        {
          400: 'Проверьте введённые данные.',
          401: 'Неверный логин или пароль либо сеанс истёк.',
          403: 'У вас нет доступа к этой партии.',
          404: 'Игра или действие больше недоступны.',
          409: 'Состояние изменилось. Обновите данные и попробуйте снова.',
          422: 'Это действие сейчас недоступно. Проверьте карту и цель.',
          429: 'Слишком много попыток. Подождите минуту и попробуйте снова.',
        } as Record<number, string>
      )[error.status] ?? `Сервер не смог выполнить запрос (${error.code}).`
    );
  }
  return 'Не удалось связаться с сервером. Проверьте соединение и повторите загрузку.';
}
export async function request<T>(
  path: string,
  options: { method?: string; body?: unknown; signal?: AbortSignal } = {},
): Promise<T> {
  const token = sessionStorage.getItem(SESSION_KEY);
  const timeout = AbortSignal.timeout(15000);
  const response = await fetch(`/api${path}`, {
    method: options.method ?? 'GET',
    signal: options.signal ? AbortSignal.any([options.signal, timeout]) : timeout,
    headers: {
      Accept: 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(options.body !== undefined ? { 'Content-Type': 'application/json' } : {}),
    },
    body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
  });
  if (response.status === 401) {
    if (token && !path.startsWith('/auth/')) {
      sessionStorage.removeItem(SESSION_KEY);
      if (!unauthorizedDispatchPending) {
        unauthorizedDispatchPending = true;
        window.dispatchEvent(new Event('samurai:unauthorized'));
      }
    }
    throw new ApiError(401, 'UNAUTHORIZED', '');
  }
  const content = await response.text();
  let json: unknown = null;
  if (content) {
    try {
      json = JSON.parse(content, (_key, value) => {
        if (typeof value === 'number' && Number.isInteger(value) && !Number.isSafeInteger(value))
          throw new ApiError(500, 'UNSAFE_ID', '');
        return value;
      });
    } catch (error) {
      if (error instanceof ApiError) throw error;
      throw new ApiError(response.status || 502, 'INVALID_RESPONSE', '');
    }
  }
  if (!response.ok) {
    const payload = isErrorPayload(json) ? json : null;
    throw new ApiError(
      response.status,
      payload?.code ?? `HTTP_${response.status}`,
      payload?.message ?? '',
    );
  }
  if (token || path.startsWith('/auth/')) unauthorizedDispatchPending = false;
  return json as T;
}

function isErrorPayload(value: unknown): value is { code?: string; message?: string } {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}
