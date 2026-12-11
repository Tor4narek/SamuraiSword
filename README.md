# Samurai Sword API

Веб-приложение: http://localhost:8088, запускается вместе с API через Docker Compose. Инструкция — Frontend/README.md. Сверка всех экранов и историй — Storage/Documentation/frontend-implementation-audit.md. Все рабочие страницы подключены к реальному API.

`Storage` содержит EF Core-модель, данные карт и персонажей и миграции PostgreSQL с игровыми процедурами. `Services` вызывает публичные процедуры. `SamuraiSwordAPI` предоставляет HTTP API с JWT, фоновым обработчиком таймеров и Swagger.

## Запуск

```powershell
docker compose up --build -d
```

API доступен на `http://localhost:8089`, Swagger UI — на `http://localhost:8089/swagger`, PostgreSQL — на `localhost:5547`. Контейнер `migrations` дожидается БД и применяет EF Core migrations до старта API. Повторный запуск применяет только новые миграции.

Для защищённых запросов нужен `Authorization: Bearer <accessToken>` после регистрации или входа. Все игровые идентификаторы создаёт сервер; клиенту не нужен `Idempotency-Key`. Уже сыгранную карту или закрытое решение нельзя применить второй раз: процедуры проверяют текущее состояние игры. Если ответ на запрос потерян, сначала запросите состояние партии; повтор `POST /api/games` создаст другую комнату. В Swagger используйте кнопку **Authorize** для токена. Создание, подключение, ход и карты описаны в [диаграмме](../sequence/samurai-sequence.drawio).

Таймеры задаются в `SamuraiSwordAPI/appsettings.json` через `GameTimers:ActionSeconds` и `GameTimers:ReactionSeconds` (по умолчанию 60 и 20 секунд). Для Docker Compose можно задать `SAMURAI_ACTION_SECONDS` и `SAMURAI_REACTION_SECONDS`. Значения сохраняются при создании партии, поэтому изменение конфигурации влияет на новые партии. После каждого успешного розыгрыша или ответа на последний эффект игрок получает новый полный срок для следующего действия. Пока ожидается чужой ответ, срок текущего игрока приостановлен; каждый участник массового эффекта получает свой срок с момента активации его решения. По истечении срока ответа применяется вариант `accept`, а по истечении срока действия ход автоматически завершается.

Клиенту достаточно опрашивать `GET /api/games/{gameId}/state` примерно раз в 1–2 секунды. `turn.actionSecondsRemaining` показывает оставшееся время для розыгрыша или сброса, а `decision.secondsRemaining` — для ответа. Если `requiresResponse` равно `true`, только этот игрок видит своё активное `decision` с источником эффекта, картой и `allowedChoices`. Сервер возвращает оставшиеся секунды, а не абсолютный срок; при отображении таймер можно отсчитывать локально между запросами. Типы перечислений для HTTP-тел находятся рядом с DTO в `SamuraiSwordAPI/ApiContracts.cs`.

Для проверки запущенного API:

```powershell
python tests/integration_api.py
python tests/gameplay_api.py
```

Второй тест создаёт отдельную партию и подготавливает карты напрямую через PostgreSQL, чтобы детерминированно проверить все виды действий, защиту и результат; используйте его только на локальной тестовой базе.

Ключ JWT для локального Docker задаётся `SAMURAI_JWT_KEY`; значение по умолчанию пригодно только для разработки. Перед публикацией задайте секретный ключ длиной не меньше 32 байт и включите HTTPS на внешнем прокси.

Владелец базы для миграций: база `samurai_sword`, пользователь `samurai`, пароль `samurai`.

API подключается отдельным пользователем `samurai_app` с паролем `samurai_app`. Он имеет право вызывать только публичные процедуры `auth_api` и `game_api` и не имеет прямого доступа к таблицам или `game_internal`. Пароли в Compose предназначены для локальной разработки; для общего окружения их нужно вынести в secrets.

Для чистого пересоздания базы вместе с volume:

```powershell
docker compose down --volumes
docker compose up --build
```

## Запуск миграции без Docker-контейнера migrator

```powershell
$env:SAMURAI_DB_CONNECTION = "Host=localhost;Port=5547;Database=samurai_sword;Username=samurai;Password=samurai"
dotnet tool restore
dotnet tool run dotnet-ef database update --project Storage --startup-project Storage
```

Приложение регистрирует контекст через `services.AddSamuraiSwordStorage(connectionString)`. Клиент обращается только к HTTP API. Веб-сервер вызывает процедуры схем `auth_api` и `game_api`; схема `game_internal` предназначена только для вложенных вызовов из PostgreSQL.

Каталог процедур с назначением и входными параметрами находится в `Storage/Documentation/procedures.md`.

В правилах описаны шесть персонажей при максимуме семь игроков. Поэтому в партии на семь человек один персонаж повторяется; для уникального распределения нужен седьмой персонаж в правилах и seed-данных.

## Документация Swagger

Откройте http://localhost:8089/swagger. В начале документации описан порядок регистрации, авторизации, создания и запуска партии. У каждой операции есть описание параметров, условия вызова, коды ошибок и JSON-примеры. Для cards/action выберите подходящую карту в списке Examples; для decisions — вариант ответа. Числа в примерах замените ID из актуального state. В Authorize вставляйте только accessToken, без слова Bearer.

Read-only проверка документации запущенного API: `python tests/swagger_docs_api.py`. Она проверяет 19 HTTP-операций, описания полей, параметры, варианты примеров и необязательные поля; игровые данные не создаёт. Исходник документации: SamuraiSwordAPI/SwaggerDocumentation.cs.
