import { Button } from '../../shared/ui/index';
import { navigate, useSession } from '../../app/runtime';
import { PageLayout } from '../../app/layout/PageLayout';

export function ProfilePage() {
  const session = useSession();
  return (
    <PageLayout title="Профиль">
      <dl className="profile-fields panel">
        <dt>Имя</dt>
        <dd>{session.user?.name}</dd>
        <dt>Логин</dt>
        <dd>{session.user?.login}</dd>
        <dt>Дата регистрации</dt>
        <dd>
          {session.user?.createdAt
            ? new Date(session.user.createdAt).toLocaleDateString('ru-RU')
            : ''}
        </dd>
      </dl>
      <div className="app-actions">
        <Button
          variant="danger"
          onClick={() => {
            session.logout();
            navigate('/login', true);
          }}
        >
          Выйти из аккаунта
        </Button>
      </div>
    </PageLayout>
  );
}
