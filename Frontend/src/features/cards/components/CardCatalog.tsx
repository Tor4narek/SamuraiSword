import { useMemo, useState } from 'react';
import { SearchField } from '../../../shared/ui/forms';
import { Dialog, DialogFooter } from '../../../shared/ui/Dialog';
import { Button } from '../../../shared/ui/index';
import { GameCardFace, type GameCardKind } from './GameCardFace';
import { cardCatalog, type CatalogCard } from '../cardCatalog';

const categories: { key: GameCardKind | 'all'; label: string }[] = [
  { key: 'all', label: 'Все' },
  { key: 'weapon', label: 'Оружие' },
  { key: 'action', label: 'Действия' },
  { key: 'property', label: 'Свойства' },
  { key: 'character', label: 'Персонажи' },
  { key: 'role', label: 'Роли' },
];
export function CardCatalog({ supportedOnly = false }: { supportedOnly?: boolean }) {
  const [category, setCategory] = useState<GameCardKind | 'all'>('all');
  const [search, setSearch] = useState('');
  const [selected, setSelected] = useState<CatalogCard | null>(null);
  const [baseOnly, setBaseOnly] = useState(supportedOnly);
  const cards = useMemo(
    () =>
      cardCatalog.filter(
        (card) =>
          (category === 'all' || card.kind === category) &&
          (!(baseOnly || supportedOnly) || card.supported) &&
          card.name.toLocaleLowerCase('ru').includes(search.trim().toLocaleLowerCase('ru')),
      ),
    [category, search, baseOnly, supportedOnly],
  );
  return (
    <section className="catalog-section" id="all-cards">
      <div className="section-heading">
        <div>
          <h2>Все игровые карты</h2>
          <p>Названия, свойства и способности карт. Нажмите на карту, чтобы прочитать описание.</p>
        </div>
        <span className="section-heading__count">
          {cardCatalog.filter((card) => !supportedOnly || card.supported).length}
        </span>
      </div>
      <div className="catalog-toolbar">
        <SearchField value={search} onChange={setSearch} placeholder="Найти карту по названию" />
        {!supportedOnly && (
          <label className="catalog-base-toggle">
            <input
              type="checkbox"
              checked={baseOnly}
              onChange={(event) => setBaseOnly(event.target.checked)}
            />
            Только текущий набор игры
          </label>
        )}
      </div>
      <div className="catalog-categories" role="group" aria-label="Типы карт">
        {categories.map((item) => (
          <button
            type="button"
            key={item.key}
            aria-pressed={category === item.key}
            onClick={() => setCategory(item.key)}
          >
            {item.label}
            <span>
              {
                cardCatalog.filter(
                  (card) =>
                    (!supportedOnly || card.supported) &&
                    (item.key === 'all' || card.kind === item.key),
                ).length
              }
            </span>
          </button>
        ))}
      </div>
      <p className="catalog-count" role="status">
        Найдено карт: {cards.length}
      </p>
      <div className="catalog-grid">
        {cards.map((card) => (
          <div className="catalog-item" key={card.code}>
            <button
              type="button"
              className="card-select"
              aria-label={`Подробнее: ${card.name}`}
              onClick={() => setSelected(card)}
            >
              <GameCardFace {...card} size="preview" />
            </button>
            {!card.supported && <span className="catalog-extra">Дополнительный набор</span>}
          </div>
        ))}
      </div>
      {cards.length === 0 && (
        <div className="empty-state">
          <b>Таких карт нет</b>
          <span>Попробуй другое название или сбрось фильтры.</span>
          <Button
            onClick={() => {
              setSearch('');
              setCategory('all');
              setBaseOnly(supportedOnly);
            }}
          >
            Сбросить фильтры
          </Button>
        </div>
      )}
      <Dialog
        open={selected !== null}
        title={selected?.name ?? 'Карта'}
        description={
          selected ? categories.find((item) => item.key === selected.kind)?.label : undefined
        }
        onClose={() => setSelected(null)}
        size="wide"
      >
        {selected && (
          <div className="card-details">
            <GameCardFace {...selected} size="preview" />
            <div>
              <h3>Как работает</h3>
              <p>{selected.detail}</p>
              {!selected.supported && (
                <p className="field__hint">
                  Есть в библиотеке иллюстраций. Серверные правила этого дополнительного набора пока
                  не подключены.
                </p>
              )}
            </div>
          </div>
        )}
        <DialogFooter>
          <Button variant="primary" onClick={() => setSelected(null)}>
            Понятно
          </Button>
        </DialogFooter>
      </Dialog>
    </section>
  );
}
