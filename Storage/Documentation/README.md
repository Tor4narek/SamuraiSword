# Действующие SQL-процедуры и функции

[current_procedures.sql](current_procedures.sql) — справочный снимок **текущей базы PostgreSQL**. Он содержит все 66 процедур и 3 функции из схем `auth_api`, `game_api` и `game_internal`. Перед каждым определением есть комментарии «Назначение» и «Как работает». Файл получен через `pg_get_functiondef`, поэтому показывает итоговую версию после всех миграций. Он не участвует в применении миграций.

После новых миграций обновить снимок из корня проекта:

```powershell
docker compose up -d postgres migrations
python Storage/Documentation/export_current_procedures.py
```

Посмотреть определения непосредственно в PostgreSQL:

```powershell
docker exec -it samurai-sword-postgres psql -U samurai -d samurai_sword
```

В открывшемся `psql`:

```sql
\df+ game_api.*
SELECT pg_get_functiondef(p.oid)
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'game_api' AND p.proname = 'resolve_decision';
```

В pgAdmin те же объекты находятся в **Schemas → auth_api / game_api / game_internal → Procedures / Functions**. Файлы `Storage/Migrations/Sql/0001_...` — история изменения определений, поэтому там видны и старые версии процедур.
