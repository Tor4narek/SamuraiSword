import { cardCatalog, type CatalogCard } from '../features/cards/cardCatalog';
import { GameCardFace } from '../features/cards/components/GameCardFace';
import { GameIcon } from '../features/cards/components/GameIcon';
import type { ReactNode } from 'react';

const navigation = [
  'Команды',
  'Состав',
  'Подготовка',
  'Ваш ход',
  'Бой',
  'Карты',
  'Персонажи',
  'Победа',
  'Советы',
];
const card = (code: string) => cardCatalog.find((item) => item.code === code)!;
const supported = (kind: CatalogCard['kind']) =>
  cardCatalog.filter((item) => item.supported && item.kind === kind);
const teams = [
  {
    code: 'shogun',
    team: 'Сёгун и самураи',
    note: 'Открытая роль',
    text: 'Сёгун начинает игру и получает 5 жетонов чести. Его роль видят все.',
  },
  {
    code: 'samurai',
    team: 'Сёгун и самураи',
    note: 'Скрытая роль',
    text: 'Союзник сёгуна. Начинает с 4 жетонами чести, вчетвером — с 3.',
  },
  {
    code: 'ninja',
    team: 'Команда ниндзя',
    note: 'Скрытая роль',
    text: 'Сражается против команды сёгуна. Начинает с 4 жетонами чести, вчетвером — с 3.',
  },
  {
    code: 'ronin',
    team: 'Сам за себя',
    note: 'Скрытая роль',
    text: 'Играет один против всех. Начинает с 4 жетонами чести.',
  },
];
const phases = [
  {
    title: 'Восстановление',
    lead: 'Верните стойкость',
    text: 'Если в начале хода у вас 0 стойкости, восстановите её полностью. Если остался хотя бы один жетон — пропустите эту фазу.',
  },
  {
    title: 'Набор',
    lead: 'Возьмите 2 карты',
    text: 'Возьмите две верхние карты колоды. Хидэёси вместо двух берёт три.',
  },
  {
    title: 'Розыгрыш',
    lead: 'Оружие — один раз',
    text: 'Сыграйте любое число карт, но не более одного оружия. Каждое открытое Хладнокровие позволяет сыграть ещё одно. Свои роли называть нельзя, блефовать можно.',
  },
  {
    title: 'Сброс',
    lead: 'Оставьте до 7 карт',
    text: 'В конце хода сбросьте лишние карты. До этой фазы карт в руке может быть больше семи.',
  },
];
function Section({
  number,
  title,
  lead,
  children,
}: {
  number: number;
  title: string;
  lead?: string;
  children: ReactNode;
}) {
  return (
    <section
      className="guide-section"
      id={`rule-${number}`}
      aria-labelledby={`rule-title-${number}`}
    >
      <header className="guide-section__heading">
        <span className="guide-index">{String(number).padStart(2, '0')}</span>
        <div>
          <h2 id={`rule-title-${number}`}>{title}</h2>
          {lead && <p>{lead}</p>}
        </div>
      </header>
      {children}
    </section>
  );
}
function Note({
  title,
  children,
  icon = 'honor',
}: {
  title: string;
  children: ReactNode;
  icon?: 'honor' | 'resilience';
}) {
  return (
    <aside className="guide-note">
      <GameIcon name={icon} label={icon === 'honor' ? 'Честь' : 'Стойкость'} />
      <div>
        <h3>{title}</h3>
        <p>{children}</p>
      </div>
    </aside>
  );
}
export function RulesContent({ text }: { text: string }) {
  const sections = text
    .split(/^[一二三四五六七八九]\s*$/m)
    .slice(1)
    .map((part) =>
      part
        .trim()
        .split('\n')
        .slice(1)
        .filter((line) => line.trim() && line !== '✦ ✦ ✦'),
    );
  const preparation = sections[2] ?? [],
    tips = sections[8] ?? [];
  return (
    <>
      <header className="guide-hero">
        <div className="guide-hero__copy">
          <span className="guide-eyebrow">Меч самурая / Правила игры</span>
          <h1>
            <span>У каждого — роль.</span>
            <span>
              <em>Честь решает всё.</em>
            </span>
          </h1>
          <p>
            Скрывайте намерения, выбирайте союзников и берегите честь. Пошаговая игра о тайных
            командах и открытом противостоянии.
          </p>
          <div className="guide-hero__facts">
            <span>4–7 игроков</span>
            <span>До 3 команд</span>
            <span>4 фазы хода</span>
          </div>
          <a className="button button--primary" href="#rule-3">
            Как начать
          </a>
          <a className="guide-hero__catalog text-link" href="#all-cards">
            Посмотреть карты <span aria-hidden="true">↗</span>
          </a>
        </div>
        <div className="guide-hero__art" aria-hidden="true">
          <div className="guide-hero__ring" />
          <div className="guide-hero__card guide-hero__card--left">
            <GameCardFace {...card('shogun')} />
          </div>
          <div className="guide-hero__card guide-hero__card--right">
            <GameCardFace {...card('geisha')} />
          </div>
          <div className="guide-hero__card guide-hero__card--front">
            <GameCardFace {...card('musashi')} />
          </div>
          <span className="guide-hero__seal">
            МЕЧ
            <br />
            САМУРАЯ
          </span>
        </div>
      </header>
      <nav className="guide-navigation" aria-label="Разделы правил">
        {navigation.map((title, index) => (
          <a key={title} href={`#rule-${index + 1}`}>
            <span>{String(index + 1).padStart(2, '0')}</span>
            {title}
          </a>
        ))}
      </nav>
      <Section
        number={1}
        title="Одна цель. Три команды."
        lead="В конце партии побеждает команда с наибольшим количеством очков. Но до этого почти все роли остаются тайной."
      >
        <div className="guide-roles">
          {teams.map((role) => (
            <article className="guide-role" key={role.code}>
              <div className="guide-role__art">
                <GameCardFace {...card(role.code)} size="seat" />
              </div>
              <span className="guide-eyebrow">{role.note}</span>
              <h3>{card(role.code).name}</h3>
              <span className="guide-role__team">{role.team}</span>
              <p>{role.text}</p>
            </article>
          ))}
        </div>
        <Note title="Честь — ваш ресурс и будущие очки">
          Когда у любого игрока заканчивается честь, партия немедленно завершается. Все раскрывают
          роли и считают очки.
        </Note>
      </Section>
      <Section
        number={2}
        title="Соберите свой круг"
        lead="Состав тайных команд зависит от количества участников."
      >
        <div className="guide-table-wrap">
          <table className="guide-table">
            <caption className="sr-only">Распределение ролей по числу игроков</caption>
            <thead>
              <tr>
                <th scope="col">Игроков</th>
                <th scope="col">Сёгун</th>
                <th scope="col">Самураи</th>
                <th scope="col">Ниндзя</th>
                <th scope="col">Ронин</th>
              </tr>
            </thead>
            <tbody>
              {[
                [4, 1, 1, 2, '—'],
                [5, 1, 1, 2, 1],
                [6, 1, 1, 3, 1],
                [7, 1, 2, 3, 1],
              ].map((row) => (
                <tr key={row[0]}>
                  {row.map((value, index) =>
                    index === 0 ? (
                      <th key={index} scope="row">
                        {value}
                      </th>
                    ) : (
                      <td key={index}>{value}</td>
                    ),
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <p className="guide-footnote">
          Вчетвером все, кроме сёгуна, начинают с 3 жетонами чести. В остальных партиях — с 4. У
          сёгуна всегда 5.
        </p>
      </Section>
      <Section
        number={3}
        title="До первого удара"
        lead="Роли, персонажи и начальные карты распределяются сервером случайно."
      >
        <ol className="guide-steps">
          {preparation.map((step, index) => (
            <li key={step}>
              <span>{String(index + 1).padStart(2, '0')}</span>
              <p>{step}</p>
            </li>
          ))}
        </ol>
        <p className="guide-footnote">
          В текущем наборе шесть персонажей. В партии на семь игроков персонаж может повториться.
          При заполнении комнаты игра начинается автоматически; хост может начать раньше, когда
          соберутся хотя бы четверо.
        </p>
      </Section>
      <Section
        number={4}
        title="Ваш ход — четыре фазы"
        lead="Выполняйте по порядку. Восстановление и добор происходят автоматически."
      >
        <div className="guide-phases">
          {phases.map((phase, index) => (
            <article key={phase.title}>
              <span className="guide-phase-number">{index + 1}</span>
              <h3>{phase.title}</h3>
              <strong>{phase.lead}</strong>
              <p>{phase.text}</p>
            </article>
          ))}
        </div>
        <Note title="Колода закончилась">
          Сброс перемешивается и становится новой колодой. Каждый игрок теряет 1 жетон чести в
          запас. Если у кого-то стало 0 чести, игра сразу завершается.
        </Note>
        <div className="guide-howto">
          <h3>На игровом поле</h3>
          <p>
            Нажмите на карту или перетащите её. Для оружия и направленного действия выберите игрока
            прямо на поле. Ответьте на атаку картой из руки либо примите удар. Оставшееся время
            действия отображается в секундах; по истечении срока решение принимает сервер.
          </p>
        </div>
      </Section>
      <Section
        number={5}
        title="Выбирайте цель с умом"
        lead="Оружие должно доставать до противника. Считайте дистанцию по кратчайшей стороне круга."
      >
        <div className="guide-combat">
          <div>
            <div className="guide-formula">
              <span>Сложность атаки</span>
              <strong>
                Дистанция <span className="guide-math">+</span> доспехи цели
              </strong>
              <p>
                Бэнкэй добавляет ещё 1. Кодзиро игнорирует ограничение сложности. Обескровленные
                игроки при подсчёте дистанции не учитываются.
              </p>
            </div>
            <div className="guide-table-wrap">
              <table className="guide-table">
                <caption className="sr-only">Характеристики оружия</caption>
                <thead>
                  <tr>
                    <th scope="col">Оружие</th>
                    <th scope="col">Макс. сложность</th>
                    <th scope="col">Ран</th>
                  </tr>
                </thead>
                <tbody>
                  {supported('weapon').map((weapon) => (
                    <tr key={weapon.code}>
                      <th scope="row">{weapon.name}</th>
                      <td>{weapon.statistics?.find((s) => s.icon === 'range')?.value}</td>
                      <td>{weapon.statistics?.find((s) => s.icon === 'damage')?.value}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
          <aside className="guide-defense">
            <GameCardFace {...card('parry')} />
            <h3>Одной Защиты достаточно</h3>
            <p>
              Если сложность не больше верхнего числа оружия, цель доступна. При попадании цель
              теряет стойкость по нижнему числу. Защита отменяет весь удар, даже с усилениями.
              Оружие и сыгранная Защита уходят в сброс.
            </p>
            <p>
              Защиту играют в ответ на атаку вне своего хода. Дзюдзюцу требует другой ответ — карту
              оружия.
            </p>
          </aside>
        </div>
        <div className="guide-duo">
          <Note title="Обескровлен — но всё ещё в игре" icon="resilience">
            Если у вас 0 стойкости или нет карт в руке, оружие, Боевой клич и Дзюдзюцу на вас не
            действуют. Пустая рука сама по себе не отнимает честь.
          </Note>
          <Note title="Нулевая стойкость — поражение">
            Отдайте 1 жетон чести победившему вас игроку и сбросьте руку. Если честь закончилась —
            партия завершена. Если нет, оставайтесь в игре.
          </Note>
        </div>
      </Section>
      <Section
        number={6}
        title="У каждой карты — свой момент"
        lead="Если текст карты противоречит общим правилам, действует текст карты."
      >
        <div className="guide-type-heading">
          <span className="guide-card-dot guide-card-dot--action" />
          <h3>Действия</h3>
          <p>Сыграйте, примените эффект, отправьте в сброс.</p>
        </div>
        <div className="guide-actions">
          {supported('action').map((action) => (
            <article key={action.code}>
              <h4>{action.name}</h4>
              <p>{action.detail}</p>
            </article>
          ))}
        </div>
        <div className="guide-type-heading">
          <span className="guide-card-dot guide-card-dot--property" />
          <h3>Открытые свойства</h3>
          <p>Голубые карты остаются возле вашего персонажа. Эффекты копий суммируются.</p>
        </div>
        <div className="guide-properties">
          {supported('property').map((property) => (
            <article key={property.code}>
              <GameCardFace {...property} size="seat" />
              <div>
                <h4>{property.name}</h4>
                <p>{property.detail}</p>
              </div>
            </article>
          ))}
        </div>
        <p className="guide-footnote">
          Свойства не выкладываются в центр и не сбрасываются после применения бонуса. Они остаются
          открытыми, пока другой эффект, например Гейша, не заставит их сбросить. Для усиленного
          оружия по-прежнему достаточно одной Защиты.
        </p>
      </Section>
      <Section
        number={7}
        title="Шесть характеров боя"
        lead="Персонажи открыты всем. Их пассивные способности работают без отдельной кнопки и применяются каждый раз, когда выполнено условие."
      >
        <div className="guide-characters">
          {supported('character').map((character) => (
            <article key={character.code}>
              <GameCardFace {...character} size="seat" />
              <div>
                <h3>{character.name}</h3>
                <p>{character.detail}</p>
                {character.code === 'musashi' && (
                  <small>Не усиливает Дзюдзюцу и Боевой клич.</small>
                )}
                {character.code === 'tomoe' && (
                  <small>Одна карта за попадание, даже если ран несколько.</small>
                )}
              </div>
            </article>
          ))}
        </div>
      </Section>
      <Section
        number={8}
        title="Последний жетон. Итог партии."
        lead="Когда у любого игрока стало 0 чести, остановите игру, раскройте роли и сложите очки команд."
      >
        <div className="guide-score-formula">
          <GameIcon name="honor" label="Жетоны чести" />
          <span>Жетоны чести</span>
          <b>×</b>
          <span>Множитель роли</span>
          <b>=</b>
          <strong>Ваши очки</strong>
        </div>
        <div className="guide-table-wrap">
          <table className="guide-table">
            <caption className="sr-only">Множители очков ролей</caption>
            <thead>
              <tr>
                <th scope="col">Роль</th>
                {[4, 5, 6, 7].map((n) => (
                  <th key={n} scope="col">
                    {n} игрок{n === 4 ? 'а' : 'ов'}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {[
                ['Сёгун', '×1', '×1', '×1', '×1'],
                ['Самурай', '×2', '×1', '×2', '×1'],
                ['Ниндзя', '×1 / ×2*', '×1', '×1', '×1'],
                ['Ронин', '—', '×2', '×3', '×3'],
              ].map((row) => (
                <tr key={row[0]}>
                  {row.map((value, index) =>
                    index === 0 ? (
                      <th key={index} scope="row">
                        {value}
                      </th>
                    ) : (
                      <td key={index}>{value}</td>
                    ),
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <p className="guide-footnote">
          * Вчетвером ниндзя с большим числом звёзд получает ×2, второй — ×1. Очки сёгуна и самураев
          складываются, очки всех ниндзя — тоже. Ронин играет за свою команду.
        </p>
        <div className="guide-verdicts">
          <article>
            <h3>Кто побеждает при ничьей</h3>
            <p>
              Ниндзя побеждают при равенстве с любой другой командой. Если равны ронин и команда
              сёгуна, побеждают сёгун и самураи.
            </p>
          </article>
          <article>
            <span className="guide-penalty">−3</span>
            <h3>Удар по союзнику</h3>
            <p>
              Если партия закончилась из-за поражения от союзника, ваша общая команда теряет 3 очка.
            </p>
          </article>
        </div>
      </Section>
      <Section
        number={9}
        title="Побеждает не только клинок"
        lead="Несколько советов перед первой партией."
      >
        <ol className="guide-tips">
          {tips.map((tip, index) => (
            <li key={tip}>
              <span>{String(index + 1).padStart(2, '0')}</span>
              <p>{tip.replace('кладите на стол сразу', 'выкладывайте возле персонажа сразу')}</p>
            </li>
          ))}
        </ol>
      </Section>
      <div className="guide-catalog-intro">
        <span className="guide-eyebrow">Все детали — в картах</span>
        <p>Рассмотрите иллюстрации и найдите нужный эффект в полном каталоге ниже.</p>
        <a className="text-link" href="#rule-1">
          К началу правил ↑
        </a>
      </div>
    </>
  );
}
