import { useState, type FormEvent } from 'react';
import { Button, Input, PasswordInput } from '../../shared/ui/index';
import { AppLogo } from '../../app/layout/AppLogo';
import { authApi } from '../../features/auth/api/authApi';
import { navigate, useCommand, useSession } from '../../app/runtime';
import { Link } from '../../app/shared/Link';
import { Message } from '../../app/shared/Feedback';

export function AuthPage({ register = false }: { register?: boolean }) {
  const session = useSession(),
    command = useCommand();
  const [login, setLogin] = useState(''),
    [name, setName] = useState(''),
    [password, setPassword] = useState(''),
    [repeat, setRepeat] = useState(''),
    [validation, setValidation] = useState('');
  const returnTo = new URLSearchParams(location.search).get('returnTo');
  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setValidation('');
    if (register && password !== repeat) {
      setValidation('Пароли не совпадают.');
      return;
    }
    const normalizedLogin = login.trim(),
      normalizedName = name.trim();
    const result = await command.run(() =>
      register
        ? authApi.register(normalizedLogin, normalizedName, password)
        : authApi.login(normalizedLogin, password),
    );
    if (result) {
      session.login(result);
      navigate(
        returnTo && /^\/(games|history|profile)(\/|$)/.test(returnTo) ? returnTo : '/games',
        true,
      );
    }
  };
  return (
    <div className="auth-page">
      <AppLogo />
      <main className="auth-panel">
        <h1>{register ? 'Регистрация' : 'Вход'}</h1>
        <form onSubmit={submit} className="auth-form">
          {register && (
            <Input
              label="Имя"
              name="name"
              autoComplete="nickname"
              required
              minLength={1}
              maxLength={30}
              value={name}
              onChange={(e) => setName(e.target.value)}
            />
          )}
          <Input
            label="Логин"
            name="login"
            autoComplete="username"
            required
            minLength={3}
            maxLength={30}
            value={login}
            onChange={(e) => setLogin(e.target.value)}
          />
          <div className="auth-password">
            <PasswordInput
              label="Пароль"
              hint=""
              name="password"
              autoComplete={register ? 'new-password' : 'current-password'}
              required
              minLength={register ? 8 : 1}
              maxLength={128}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
          </div>
          {register && (
            <PasswordInput
              label="Повтор пароля"
              hint=""
              id="repeat-password"
              autoComplete="new-password"
              required
              minLength={8}
              maxLength={128}
              value={repeat}
              onChange={(e) => setRepeat(e.target.value)}
            />
          )}{' '}
          {(validation || command.error) && <Message error>{validation || command.error}</Message>}
          <Button type="submit" variant="primary" disabled={command.busy}>
            {command.busy ? 'Отправляем…' : register ? 'Создать аккаунт' : 'Войти'}
          </Button>
        </form>
        <p className="auth-switch">
          {register ? 'Уже есть аккаунт? ' : 'Ещё нет аккаунта? '}
          <Link
            className="text-link"
            to={`${register ? '/login' : '/register'}${returnTo ? `?returnTo=${encodeURIComponent(returnTo)}` : ''}`}
          >
            {register ? 'Войти' : 'Зарегистрироваться'}
          </Link>
        </p>
      </main>
    </div>
  );
}
