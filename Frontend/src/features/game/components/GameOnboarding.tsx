import { useEffect, useState, type CSSProperties } from 'react';
import {
  ArrowDownToLine,
  ArrowLeft,
  ArrowRight,
  Heart,
  HeartPulse,
  Layers3,
  Shield,
  Sparkles,
  Swords,
  Target,
  UsersRound,
} from 'lucide-react';
import { cardCatalog } from '../../cards/cardCatalog';
import { GameCardBack, GameCardFace } from '../../cards/components/GameCardFace';
import { Button } from '../../../shared/ui';
import { Dialog } from '../../../shared/ui/Dialog';
import { Link } from '../../../app/shared/Link';
import './GameOnboarding.css';

const cards = Object.fromEntries(cardCatalog.map((card) => [card.code, card]));

const lessons = [
  {
    title: 'Твоя роль — секрет',
    copy: 'Тебе случайно досталась одна из ролей. Самураи помогают Сёгуну, Ниндзя сражаются против него, а Ронин играет за себя. Роль видна только тебе — кроме Сёгуна, его знают все. Когда чести не останется у кого-либо, роли раскроются, а победит команда с большим счётом.',
    icon: UsersRound,
    visual: 'roles',
  },
  {
    title: 'Ход проходит в четыре шага',
    copy: 'Восстановление и добор выполняются автоматически. Затем разыграй карты и в конце оставь в руке не больше семи.',
    icon: Layers3,
    visual: 'phases',
  },
  {
    title: 'Кликни карту — она сыграет',
    copy: 'Оружие и действия попадают в центр поля; если нужен соперник, выбери его прямо на поле. Голубые свойства выкладываются рядом с твоим персонажем.',
    icon: Sparkles,
    visual: 'cards',
  },
  {
    title: 'Атакуй и отвечай',
    copy: 'Выбери доступную цель на поле. Если на тебя напали, сыграй Защиту из руки или прими удар. На Дзюдзюцу нужно отвечать оружием.',
    icon: Swords,
    visual: 'combat',
  },
  {
    title: 'Береги честь',
    copy: 'Стойкость — здоровье персонажа. При поражении потеряешь один жетон чести и сбросишь руку. Когда честь закончится у любого игрока, партия завершится и роли раскроются.',
    icon: Heart,
    visual: 'resources',
  },
];

function LessonVisual({ type }: { type: (typeof lessons)[number]['visual'] }) {
  if (type === 'roles')
    return (
      <div className="onboarding-roles" aria-hidden="true">
        <div className="onboarding-role-card">
          <GameCardFace {...cards.shogun} size="seat" />
          <span>Роль Сёгуна открыта</span>
        </div>
        <div className="onboarding-role-card onboarding-role-card--hidden">
          <GameCardBack size="seat" />
          <span>Роли остальных скрыты</span>
        </div>
      </div>
    );

  if (type === 'phases')
    return (
      <div className="onboarding-phases" aria-label="Четыре фазы хода">
        {[
          { icon: HeartPulse, label: 'Восстановление', note: 'если стойкость на нуле' },
          { icon: ArrowDownToLine, label: 'Добор', note: '2 карты' },
          { icon: Swords, label: 'Розыгрыш', note: 'твои решения' },
          { icon: Layers3, label: 'Сброс', note: 'оставь до 7' },
        ].map(({ icon: Icon, label, note }, index) => (
          <div
            className="onboarding-phase"
            key={label}
            style={{ animationDelay: `${100 + index * 120}ms` } as CSSProperties}
          >
            <span className="onboarding-phase__icon">
              <Icon size={22} />
            </span>
            <strong>{label}</strong>
            <small>{note}</small>
          </div>
        ))}
      </div>
    );

  if (type === 'cards')
    return (
      <div className="onboarding-card-types" aria-hidden="true">
        {[
          { face: cards.naginata, label: 'Оружие', sub: 'в центр поля' },
          { face: cards.rest, label: 'Действие', sub: 'примени эффект' },
          { face: cards.armor, label: 'Свойство', sub: 'к персонажу' },
        ].map(({ face, label, sub }) => (
          <div className="onboarding-type-card" key={label}>
            <GameCardFace {...face} size="seat" />
            <strong>{label}</strong>
            <span>{sub}</span>
          </div>
        ))}
      </div>
    );

  if (type === 'combat')
    return (
      <div className="onboarding-combat" aria-hidden="true">
        <div className="onboarding-combat__player">
          <span className="onboarding-combat__avatar">
            <Target size={23} />
          </span>
          <strong>Ты</strong>
          <span>атака →</span>
        </div>
        <div className="onboarding-combat__line">
          <Swords size={28} />
        </div>
        <div className="onboarding-combat__player onboarding-combat__player--target">
          <span className="onboarding-combat__avatar">
            <Shield size={23} />
          </span>
          <strong>Соперник</strong>
          <span>Защита или удар</span>
        </div>
        <div className="onboarding-combat__card">
          <GameCardFace {...cards.parry} size="seat" />
        </div>
      </div>
    );

  return (
    <div className="onboarding-resources" aria-hidden="true">
      <div className="onboarding-resource onboarding-resource--honor">
        <span className="onboarding-resource__icon">
          <Heart size={25} fill="currentColor" />
        </span>
        <div>
          <strong>Честь</strong>
          <small>не дай ей закончиться</small>
        </div>
        <span className="onboarding-resource__marks">♥ ♥ ♥</span>
      </div>
      <div className="onboarding-resource onboarding-resource--health">
        <span className="onboarding-resource__icon">
          <HeartPulse size={25} />
        </span>
        <div>
          <strong>Стойкость</strong>
          <small>здоровье персонажа</small>
        </div>
        <span className="onboarding-resource__marks">✿ ✿ ✿</span>
      </div>
    </div>
  );
}

export function GameOnboarding({ open, onClose }: { open: boolean; onClose: () => void }) {
  const [step, setStep] = useState(0);

  useEffect(() => {
    if (open) setStep(0);
  }, [open]);

  const lesson = lessons[step];
  const LessonIcon = lesson.icon;
  const finish = () => onClose();

  return (
    <Dialog open={open} title="Быстрый старт" onClose={finish} size="wide">
      <div className="game-onboarding" aria-live="polite">
        <div className="onboarding-progress" aria-label={`Шаг ${step + 1} из ${lessons.length}`}>
          <div className="onboarding-progress__track">
            <span style={{ width: `${((step + 1) / lessons.length) * 100}%` }} />
          </div>
          <span>
            {String(step + 1).padStart(2, '0')} / {String(lessons.length).padStart(2, '0')}
          </span>
        </div>
        <div className="onboarding-stage" key={step}>
          <div className="onboarding-stage__copy">
            <span className="onboarding-stage__kicker">
              <LessonIcon size={16} /> КАК ИГРАТЬ
            </span>
            <h3>{lesson.title}</h3>
            <p>{lesson.copy}</p>
            {step === 2 && (
              <p className="onboarding-stage__tip">
                Нажми карту в руке — кнопка «Разыграть» не нужна. Голубые свойства выкладывай к
                своему персонажу.
              </p>
            )}
            {step === 3 && (
              <p className="onboarding-stage__tip">
                Если в оружии на карте указана максимальная сложность, цель доступна, когда
                дистанция с защитой не выше этого числа.
              </p>
            )}
            {step === 4 && (
              <p className="onboarding-stage__tip">
                Пустая рука сама по себе не отнимает честь. Следи за таймером действия внизу поля.
              </p>
            )}
            {step === 4 && (
              <Link to="/rules" className="text-link">
                Все правила и описания карт
              </Link>
            )}
          </div>
          <div className={`onboarding-stage__visual onboarding-stage__visual--${lesson.visual}`}>
            <LessonVisual type={lesson.visual} />
          </div>
        </div>
        <div className="onboarding-step-dots" aria-label="Шаги обучения">
          {lessons.map((item, index) => (
            <button
              key={item.title}
              type="button"
              className={index === step ? 'is-active' : ''}
              aria-label={`Шаг ${index + 1}: ${item.title}`}
              aria-current={index === step ? 'step' : undefined}
              onClick={() => setStep(index)}
            />
          ))}
        </div>
        <footer className="onboarding-controls">
          <Button variant="ghost" onClick={finish}>
            Пропустить
          </Button>
          <div>
            {step > 0 && (
              <Button icon={ArrowLeft} onClick={() => setStep((current) => current - 1)}>
                Назад
              </Button>
            )}
            {step < lessons.length - 1 ? (
              <Button
                variant="primary"
                icon={ArrowRight}
                onClick={() => setStep((current) => current + 1)}
              >
                Дальше
              </Button>
            ) : (
              <Button variant="primary" onClick={finish}>
                Начать игру
              </Button>
            )}
          </div>
        </footer>
      </div>
    </Dialog>
  );
}
