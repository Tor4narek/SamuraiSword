import { useState } from 'react';
import { Heart, Swords } from 'lucide-react';
import { Badge, Button, Checkbox, Counter, Input, PasswordInput, Status } from '../shared/ui/index';
import { AppLogo } from './layout/AppLogo';
import { Divider, Spinner, Typography } from '../shared/ui/foundations';
import { CardCatalog } from '../features/cards/components/CardCatalog';
import { CodeInput, PlayerCountSelector } from '../features/rooms/components/RoomForms';
import { RadioGroup } from '../shared/ui/forms';
import { EmptyState, ErrorState, InlineNotice, SkeletonList } from '../shared/ui/feedback';
import { Dialog, DialogFooter } from '../shared/ui/Dialog';
import { Pagination } from '../shared/ui/Pagination';
import { Link } from './shared/Link';

/** Presentation states only; game screens never consume sample users, rooms, or state. */
export function ComponentsPage() {
  const [code, setCode] = useState(''),
    [count, setCount] = useState<4 | 5 | 6 | 7>(6),
    [checked, setChecked] = useState(false),
    [radio, setRadio] = useState('first'),
    [page, setPage] = useState(1),
    [open, setOpen] = useState(false);
  return (
    <main className="app-page component-catalog">
      <Link to="/games" className="text-link">
        К играм
      </Link>
      <h1>Компоненты</h1>
      <section className="panel">
        <AppLogo />
        <Typography variant="title">Заголовок</Typography>
        <Typography>Текст интерфейса</Typography>
        <Divider />
        <div className="app-actions">
          <Button variant="primary">Основная</Button>
          <Button>Вторичная</Button>
          <Button variant="danger">Опасное действие</Button>
          <Button disabled>Недоступна</Button>
          <Spinner />
          <Badge>Метка</Badge>
          <Status status="waiting">Ожидание</Status>
          <Status status="active">Активна</Status>
          <Counter icon={Heart} value={0} label="Счётчик" />
        </div>
      </section>
      <section className="panel">
        <h2>Формы</h2>
        <Input label="Поле" placeholder="Введите текст" />
        <Input label="Ошибка поля" error="Проверьте значение" />
        <PasswordInput />
        <CodeInput value={code} onChange={setCode} />
        <PlayerCountSelector value={count} onChange={setCount} />
        <Checkbox checked={checked} onChange={setChecked}>
          Настройка
        </Checkbox>
        <RadioGroup
          label="Выбор варианта"
          value={radio}
          onChange={setRadio}
          options={[
            { value: 'first', label: 'Первый вариант' },
            { value: 'second', label: 'Второй вариант' },
          ]}
        />
      </section>
      <section className="panel">
        <h2>Состояния</h2>
        <SkeletonList rows={2} />
        <EmptyState icon={Swords} title="Пустой список" description="Состояние без данных" />
        <ErrorState title="Ошибка загрузки" onRetry={() => undefined} />
        <InlineNotice title="Информация">Образец уведомления</InlineNotice>
        <Pagination page={page} pageCount={3} onChange={setPage} />
        <Button onClick={() => setOpen(true)}>Открыть окно</Button>
      </section>
      <CardCatalog />
      <Dialog open={open} title="Окно" onClose={() => setOpen(false)}>
        <p>Проверка фокуса и закрытия по Escape.</p>
        <DialogFooter>
          <Button onClick={() => setOpen(false)}>Закрыть</Button>
        </DialogFooter>
      </Dialog>
    </main>
  );
}
