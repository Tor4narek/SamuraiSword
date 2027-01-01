using System.Text.Json.Nodes;
using Microsoft.OpenApi;
using Swashbuckle.AspNetCore.SwaggerGen;

namespace SamuraiSwordAPI;

/// <summary>Human-readable HTTP guide. Does not change handlers or game rules.</summary>
internal sealed class ApiContractDocumentFilter : IDocumentFilter
{
    private sealed record Endpoint(string Summary, string Description, Dictionary<string, string>? Examples = null);
    private static Dictionary<string, string> Examples(params (string Name, string Json)[] items) =>
        items.ToDictionary(item => item.Name, item => item.Json);

    private static readonly Dictionary<string, Endpoint> Endpoints = new()
    {
        ["POST /api/auth/register"] = new("Зарегистрироваться и сразу войти", "Токен не нужен. Введите уникальный login (3–30 символов), name (1–30) и password (8–128). Повтор пароля не отправляется. Ответ 201 содержит accessToken, expiresAt, user и games — список ожидающих игр. После успеха нажмите Authorize и вставьте accessToken. Если gamesLoadFailed=true, авторизация успешна, но список нужно повторно запросить через GET /api/games.", Examples(("Регистрация", """{"login":"samurai_player","name":"Игрок","password":"StrongPassword123!"}"""))),
        ["POST /api/auth/login"] = new("Войти и получить список игр", "Токен не нужен. Введите существующий login и password. Ответ содержит accessToken, expiresAt, user, games и gamesLoadFailed. Скопируйте accessToken в Authorize. Неверные данные возвращают 401 без JSON-тела. Вход не присоединяет к игре автоматически.", Examples(("Вход", """{"login":"samurai_player","password":"StrongPassword123!"}"""))),
        ["GET /api/me"] = new("Получить свой профиль", "Параметров и тела нет. Пользователь определяется по JWT. Возвращает id, login, name и createdAt. ID пользователя не равен playerId его участника партии."),
        ["GET /api/me/games"] = new("Получить свои партии", "Обязательно задайте status: waiting, active или finished. limit и offset необязательны. Например: ?status=active&limit=20&offset=0. Возвращает items, total, limit, offset. Для истории используйте finished; для продолжения — active; для своих лобби — waiting."),
        ["GET /api/games"] = new("Получить список игр", "status необязателен: по умолчанию waiting. Допустимы waiting, active, finished. limit по умолчанию 20, offset — 0. Возвращает items, total, limit, offset. Закрытые комнаты в общем списке отсутствуют. Для подключения выберите gameId ожидающей комнаты. Список доступен только с JWT."),
        ["GET /api/games/by-code/{joinCode}"] = new("Найти комнату по коду приглашения", "Введите шестисимвольный joinCode из ответа создания или состояния лобби. Пример ABC123 — образец, нужен реальный код. Сам поиск не присоединяет игрока. Для закрытой комнаты используйте POST /api/games/by-code/{joinCode}/join."),
        ["POST /api/games"] = new("Создать комнату", "Введите maxPlayers от 4 до 7. isPrivate=true скрывает комнату и требует код для входа. actionSeconds и reactionSeconds задают время в секундах от 1 до 3600. В режиме shared_table игроки входят по приглашению. Автозапуск общего стола ждёт заполнения комнаты и готовности всех участников.", Examples(("Открытая на 4 игроков", """{"maxPlayers":4,"isPrivate":false,"actionSeconds":60,"reactionSeconds":20}"""), ("Закрытая на 7 игроков", """{"maxPlayers":7,"isPrivate":true,"actionSeconds":90,"reactionSeconds":30}"""), ("Общий стол", """{"maxPlayers":4,"mode":"shared_table","actionSeconds":90,"reactionSeconds":30}"""))),
        ["POST /api/games/by-code/{joinCode}/join"] = new("Войти по коду приглашения", "Укажите шестисимвольный код ожидающей комнаты. Тело не отправляйте. Работает для открытых и закрытых комнат. Требуется JWT."),
        ["POST /api/games/{gameId}/join"] = new("Войти в ожидающую комнату", "Укажите реальный gameId из списка или поиска по коду. Тело не отправляйте. Нужна ожидающая комната со свободным местом. При заполнении автоматически начинается партия. После ответа читайте state и переходите в лобби или игру по status."),
        ["POST /api/games/{gameId}/start"] = new("Начать игру как хост", "Только хост ожидающей комнаты, минимум 4 участника. Укажите gameId, тело не нужно. Сервер случайно раздаёт роли, персонажей и карты; первым ходит Сёгун. Затем запросите state. Другому участнику запуск недоступен."),
        ["DELETE /api/games/{gameId}/players/me"] = new("Покинуть лобби", "Только пока партия ожидает игроков. Укажите gameId, тела нет. Пользователь определяется по JWT. Если выходит хост, права передаются другому участнику; пустая комната закрывается. Успех — 204 без тела. Выход из уже активной партии этим методом не поддерживается."),
        ["GET /api/games/{gameId}/state"] = new("Получить состояние партии и доступный ответ", "Нужно быть участником. Укажите gameId. Вызывайте примерно раз в 1–2 секунды и после каждой игровой команды. me.hand содержит ваши cardInstanceId, type, effectCode; players — playerId целей и открытые table. Чужие руки и скрытые роли не возвращаются. turn показывает playerId, phase, weaponsPlayed и actionSecondsRemaining. Если requiresResponse=true, читайте decision.decisionId, allowedChoices и secondsRemaining, затем отвечайте через /decisions. Статусы игры: waiting, active, finished, cancelled. Оставшееся время возвращается в секундах. recentDraws/recentResourceEvents — публичные подтверждения изменений для анимаций, их eventId не нужно генерировать. При finished запросите result."),
        ["GET /api/games/{gameId}/table-state"] = new("Открыть общий стол", "Доступен хосту в режиме shared_table. В лобби возвращает код, таймеры и готовность. Во время партии возвращает текущий ход, разыгранную карту, публичный ответ и таймер. Персонажей, ролей, ресурсов, рук и итоговых очков в ответе нет."),
        ["PUT /api/games/{gameId}/controller/ready"] = new("Подтвердить готовность с телефона", "Доступен участнику режима shared_table. Передайте ready=true для готовности и ready=false для отмены в лобби. Когда все места заполнены и готовы, сервер начинает игру. Повторный запрос сохраняет то же место.", Examples(("Готов", """{"ready":true}"""), ("Отменить готовность", """{"ready":false}"""))),
        ["GET /api/games/{gameId}/result"] = new("Получить результат завершённой партии", "Нужно быть участником, а партия должна завершиться. Укажите gameId. Возвращает winnerTeam, reason, finishedAt, игроков с открытыми ролями/честью/множителями/очками и teamScores с penalty. До завершения результат отсутствует. Итоги рассчитывает сервер."),
        ["GET /api/games/{gameId}/events"] = new("Получить публичный журнал партии", "Нужно быть участником. Укажите gameId; необязательно limit (1–100, по умолчанию 20) и offset (от 0). Возвращает items от новых к старым, total, limit, offset. payload зависит от type. Журнал не содержит чужих карт руки и скрытых ролей. Следующая страница: offset += limit."),
        ["POST /api/games/{gameId}/cards/weapon"] = new("Атаковать оружием", "Сначала запросите state. Нужны ваш ход и turn.phase=play, непросроченное действие, отсутствие активного ответа и доступный лимит оружия. cardInstanceId — ваша карта type=weapon из me.hand; targetPlayerId — playerId другого необескровленного участника из players, не userId. Сервер проверяет дистанцию, доспехи и способности. После успеха цель отвечает через /decisions; атакующий ждёт и опрашивает state.", Examples(("Атака", """{"cardInstanceId":123,"targetPlayerId":456}"""))),
        ["POST /api/games/{gameId}/cards/action"] = new("Разыграть карту действия — все варианты тела", """
Нужны ваш ход, turn.phase=play и карта type=action из me.hand. Сервер определяет вид действия по cardInstanceId: effectCode в теле не передаётся. Все ID в примерах условные — замените значениями текущего state. Ненужные поля опускайте, неизвестные поля запрещены.

| Карта / effectCode | Что отправить | Результат |
|---|---|---|
| Боевой клич / battle_cry | cardInstanceId | Другие необескровленные участники отвечают Защитой или принимают рану |
| Дзюдзюцу / jujutsu | cardInstanceId | Другие необескровленные участники сбрасывают оружие или принимают рану |
| Чайная церемония / tea_ceremony | cardInstanceId | Сыгравший добирает 3, остальные по 1; сама карта расходуется |
| Передышка / rest | cardInstanceId, targetPlayerId | Сыгравший восстанавливает стойкость, выбранный другой игрок добирает 1 |
| Уловка / trick | cardInstanceId, targetPlayerId | Случайная карта из руки другого игрока переходит вам |
| Гейша: рука / geisha | cardInstanceId, targetPlayerId, targetZone="hand" | Случайная карта из руки цели сбрасывается |
| Гейша: свойство / geisha | cardInstanceId, targetPlayerId, targetZone="table", targetCardInstanceId | Сбрасывается конкретная открытая карта цели |

**Откуда взять ID:** cardInstanceId — из me.hand; targetPlayerId — из players[].playerId; targetCardInstanceId — из players выбранной цели, table[].cardInstanceId. Для руки чужие ID недоступны и не передаются. Передышка не выдаёт карту сыгравшему. Уловка требует непустую руку цели. При Гейше выбирайте существующую карту нужной зоны.

**Защита / parry** через этот endpoint не разыгрывается: используйте POST /decisions/{decisionId} с choice="parry". Голубые свойства разыгрываются через /cards/property.

После команды запросите state. Для массовых эффектов ждите серверной очереди решений; не отвечайте за чужих участников. В Swagger раскройте список Examples и выберите нужную карту.
""", Examples(
            ("Боевой клич", """{"cardInstanceId":123}"""),
            ("Дзюдзюцу", """{"cardInstanceId":123}"""),
            ("Чайная церемония", """{"cardInstanceId":123}"""),
            ("Передышка — карту получает цель", """{"cardInstanceId":123,"targetPlayerId":456}"""),
            ("Уловка — забрать случайную карту", """{"cardInstanceId":123,"targetPlayerId":456}"""),
            ("Гейша — из руки", """{"cardInstanceId":123,"targetPlayerId":456,"targetZone":"hand"}"""),
            ("Гейша — открытое свойство", """{"cardInstanceId":123,"targetPlayerId":456,"targetZone":"table","targetCardInstanceId":789}"""))),
        ["POST /api/games/{gameId}/cards/property"] = new("Выложить голубое свойство возле персонажа", "Нужны ваш ход и phase=play. Передайте только cardInstanceId своей карты type=property из me.hand: armor, focus или fast_draw. Цель не нужна — карта выкладывается открыто возле вашего персонажа в players[].table и остаётся там. Бонусы копий складываются. Это не карта действия; endpoint /cards/action не подходит.", Examples(("Выложить свойство", """{"cardInstanceId":123}"""))),
        ["POST /api/games/{gameId}/decisions/{decisionId}"] = new("Ответить на направленный вам эффект", """
Сначала запросите state своим JWT. Только если requiresResponse=true, возьмите decisionId из decision.decisionId. Отвечать может только игрок, которому адресовано активное решение, до истечения decision.secondsRemaining. Выберите значение из decision.allowedChoices.

| choice | cardInstanceId | Когда |
|---|---|---|
| accept | Не передавать | Принять эффект оружия/Боевого клича/Дзюдзюцу |
| parry | ID Защиты из me.hand (effectCode=parry) | Оружие или Боевой клич, если parry разрешён |
| discard_weapon | ID любого оружия из me.hand (type=weapon) | Дзюдзюцу, если discard_weapon разрешён |

gameId/decisionId берутся с сервера. Для accept нельзя передавать cardInstanceId; для двух других вариантов он обязателен. После успеха снова читайте state: очередь массового эффекта может перейти другому игроку. На истечении времени сервер сам применит accept.
""", Examples(("Принять удар / рану", """{"choice":"accept"}"""), ("Ответить Защитой", """{"choice":"parry","cardInstanceId":123}"""), ("Дзюдзюцу — сбросить оружие", """{"choice":"discard_weapon","cardInstanceId":123}"""))),
        ["POST /api/games/{gameId}/turn/end"] = new("Завершить свой ход", "Нужны ваш ход, активная партия и отсутствие ожидаемого ответа. Укажите gameId, тела нет. Если в руке не более 7 карт — начинается следующий ход. Если больше — state.turn.phase станет discard; выберите лишние карты и вызовите /turn/discard. Получите новый state после команды."),
        ["POST /api/games/{gameId}/turn/discard"] = new("Сбросить лишние карты в конце хода", "Сначала вызовите /turn/end и получите state. Нужны ваш ход и turn.phase=discard. Передайте ровно me.hand.length − 7 различных cardInstanceId из своей руки. Ни одна чужая, уже сыгранная или повторяющаяся карта не подходит. Пример с двумя ID верен только при 9 картах в руке. После сброса начинается следующий ход.", Examples(("Сбросить 2 из 9 карт", """{"cardInstanceIds":[123,124]}"""))),
    };

    public void Apply(OpenApiDocument document, DocumentFilterContext context)
    {
        document.Info.Title = "Меч самурая — HTTP API";
        document.Info.Description = """
### Как выполнить первый запрос
1. Выполните **POST /api/auth/register** либо **POST /api/auth/login**.
2. Скопируйте `accessToken` из ответа. Нажмите **Authorize**, вставьте **только токен**, без `Bearer`, и подтвердите.
3. Создайте комнату через **POST /api/games** с maxPlayers=4..7. Сохраните gameId и joinCode.
4. Другие игроки входят под своими токенами, находят комнату по joinCode и вызывают **join**. При заполнении партия стартует сама; хост может вызвать **start** при 4+ участниках.
5. Вызовите **GET /api/games/{gameId}/state**. Разыгрывайте реальные карты из `me.hand` только в свой ход. Если `requiresResponse=true`, отвечайте через **decisions**.
6. После каждого действия снова читайте **state**. При finished откройте **result**. История — **GET /api/me/games?status=finished**.

### Важные параметры
- `gameId` — ID партии. `playerId` — ID участника именно этой партии. **Не заменяйте его userId.**
- `cardInstanceId` — экземпляр карты из текущей руки, **не cardId справочника**. ID генерирует сервер; числа в примерах вымышленные.
- Тело отправляйте как JSON. Неизвестные поля запрещены. Если тело не требуется, не отправляйте `{}`.
- Защищённые запросы требуют `Authorization: Bearer <accessToken>`. В Swagger заголовок добавляет кнопка Authorize.
- Время задаётся конфигурацией сервера; в state возвращаются оставшиеся секунды. Проверяйте phase/allowedChoices, а не только наличие карты.
- После потерянного ответа сначала прочитайте state, затем решайте, нужен ли новый POST. Мутации автоматически не повторять.
- Для доступа с другого устройства используйте IP компьютера и порт 8089; localhost указывает на само устройство.

### Ошибки
Обычно ответ — `{"code":"...","message":"..."}`. 401 от JWT или неверного входа может быть без тела. 400 — параметры/JSON; 401 — авторизация; 403 — доступ; 404 — объект/решение не найдено; 409 — состояние изменилось; 422 — недопустимое игровое действие. После конфликта обновите state.
""";
        foreach (var (path, item) in document.Paths)
        {
            if (item.Operations is null) continue;
            foreach (var (method, operation) in item.Operations)
            {
                if (operation is null) continue;
                var key = $"{method.ToString().ToUpperInvariant()} {path}";
                if (!Endpoints.TryGetValue(key, out var guide)) continue;
                operation.Summary = guide.Summary;
                operation.Description = guide.Description;
                operation.Responses ??= new OpenApiResponses();
                var isAuth = path.StartsWith("/api/auth/");
                if (isAuth) operation.Security = [];
                var success = key is "POST /api/auth/register" or "POST /api/games" ? "201" : method.ToString().Equals("DELETE", StringComparison.OrdinalIgnoreCase) ? "204" : "200";
                if (success != "200") operation.Responses.Remove("200");
                operation.Responses.TryAdd(success, new OpenApiResponse { Description = success == "201" ? "Создано. Сохраните ID и токен из ответа." : success == "204" ? "Успех, тело отсутствует." : "Успех. Ответ содержит актуальные данные сервера." });
                foreach (var (status, description) in Errors)
                    if (!isAuth || status is "400" or "401" or "409" or "422" or "500")
                        operation.Responses.TryAdd(status, new OpenApiResponse { Description = description });
                if (operation.Parameters is not null)
                    foreach (var parameter in operation.Parameters)
                        if (parameter is OpenApiParameter mutable && Parameters.TryGetValue(parameter.Name ?? "", out var description))
                        {
                            mutable.Description = description;
                            mutable.Example = JsonValue.Create(parameter.Name switch { "status" => path=="/api/me/games"?"active":"waiting", "limit"=>"20", "offset"=>"0", "joinCode"=>"ABC123", _=>"1" });
                            if (parameter.Name is "gameId" or "decisionId") mutable.Example = JsonValue.Create(1);
                            if (parameter.Name is "limit") mutable.Example = JsonValue.Create(20);
                            if (parameter.Name is "offset") mutable.Example = JsonValue.Create(0);
                        }
                if (guide.Examples is not null && operation.RequestBody?.Content is { } content)
                {
                    if (operation.RequestBody is OpenApiRequestBody body)
                        body.Description = "Выберите подходящий Example, затем замените условные ID значениями из state. Отправляйте только поля выбранного варианта.";
                    foreach (var media in content.Values)
                    {
                        media.Example = null;
                        media.Examples = guide.Examples.ToDictionary(example => example.Key,
                            example => (IOpenApiExample)new OpenApiExample { Summary = example.Key, Value = JsonNode.Parse(example.Value) });
                    }
                }
            }
        }
        foreach (var schema in document.Components?.Schemas?.Values ?? [])
            if (schema is OpenApiSchema mutable && mutable.Properties is not null)
            {
                foreach (var (name, property) in mutable.Properties.ToArray())
                {
                    if (property is not OpenApiSchema && Fields.TryGetValue(name, out var referenceDescription))
                        mutable.Properties[name] = new OpenApiSchema { Description = referenceDescription, AllOf = [property] };
                    if (property is OpenApiSchema field && Fields.TryGetValue(name, out var description))
                    {
                        field.Description = description;
                        if (name is "cardInstanceId" or "targetPlayerId" or "targetCardInstanceId")
                        {
                            field.Minimum = "1";
                            field.Maximum = "9007199254740991";
                        }
                        if (name is "maxPlayers") { field.Minimum = "4"; field.Maximum = "7"; }
                        if (name is "actionSeconds" or "reactionSeconds") { field.Minimum = "1"; field.Maximum = "3600"; }
                    }
                }
                // Nullable fields are conditional, not required for every action/decision.
                mutable.Required = new HashSet<string>(mutable.Properties.Keys.Where(name =>
                    name is "login" or "name" or "password" or "maxPlayers" or "cardInstanceIds" or "choice" or "ready" ||
                    name == "cardInstanceId" && !mutable.Properties.ContainsKey("choice") ||
                    name == "targetPlayerId" && !mutable.Properties.ContainsKey("targetZone")));
            }
    }

    private static readonly Dictionary<string, string> Parameters = new()
    {
        ["gameId"] = "ID реальной партии из ответа создания/списка/поиска. Положительное целое, не joinCode.",
        ["decisionId"] = "ID вашего активного решения из state.decision.decisionId при requiresResponse=true. Не effectId.",
        ["joinCode"] = "Шесть символов кода приглашения реальной комнаты; скопируйте из create/state, например ABC123.",
        ["status"] = "Статус: waiting — лобби, active — игра, finished — завершённая. Для /me/games обязателен; для /games по умолчанию waiting.",
        ["limit"] = "Размер страницы: целое 1–100, по умолчанию 20.",
        ["offset"] = "Сколько записей пропустить: целое от 0, по умолчанию 0. Вторая страница при limit=20: offset=20."
    };
    private static readonly Dictionary<string, string> Fields = new()
    {
        ["login"] = "Логин 3–30 символов. При регистрации уникальный; при входе существующий. Это не поле email.",
        ["name"] = "Отображаемое имя, 1–30 символов.",
        ["password"] = "Пароль. При регистрации 8–128 символов; при входе ваш существующий пароль.",
        ["maxPlayers"] = "Максимум участников: 4, 5, 6 или 7. При заполнении комнаты игра стартует автоматически.",
        ["isPrivate"] = "Закрытая комната скрыта из общего списка. Для входа нужен код приглашения.",
        ["mode"] = "classic — обычная игра, значение по умолчанию. shared_table — общий экран и контроллеры по приглашению.",
        ["ready"] = "Подтверждение готовности игрока с телефона.",
        ["actionSeconds"] = "Время на следующее действие игрока в секундах, 1–3600. По умолчанию берётся из настроек сервера.",
        ["reactionSeconds"] = "Время на ответ на эффект в секундах, 1–3600. По умолчанию берётся из настроек сервера.",
        ["cardInstanceId"] = "ID экземпляра своей карты из state.me.hand[].cardInstanceId. Не cardId. Карта должна соответствовать типу операции.",
        ["targetPlayerId"] = "ID другого участника из state.players[].playerId. Не userId. Для rest/trick/geisha и оружия обязателен; для массовых действий не передаётся.",
        ["targetZone"] = "Только Гейша: hand — случайная карта руки; table — конкретное открытое свойство. Для других действий поле опускайте.",
        ["targetCardInstanceId"] = "Только Гейша с targetZone=table: ID из state.players выбранной цели, table[].cardInstanceId. Для hand не нужен.",
        ["choice"] = "Одно из state.decision.allowedChoices: accept, parry, discard_weapon. При accept cardInstanceId не передавать; иначе обязателен.",
        ["cardInstanceIds"] = "Ровно hand.length−7 разных ID карт из своей руки при phase=discard. Не генерировать самостоятельно."
    };
    private static readonly Dictionary<string, string> Errors = new()
    {
        ["400"] = "Некорректный JSON/параметры. Проверьте поля и типы значений. code=INVALID_REQUEST или INVALID_JSON.",
        ["401"] = "Нет/истёк JWT или неверные данные входа. Выполните login и Authorize. Ответ может быть без тела.",
        ["403"] = "Нет доступа к партии/операции. Проверьте участие и права хоста. code=FORBIDDEN.",
        ["404"] = "Партия, результат, карта или активное решение не найдены. Обновите state. code=NOT_FOUND.",
        ["409"] = "Конфликт: логин занят, не ваша фаза/ход или состояние изменилось. code=CONFLICT.",
        ["422"] = "Действие не разрешено правилами: неверная цель, карта, зона, количество или лимит. code=INVALID_GAME_ACTION.",
        ["500"] = "Внутренняя ошибка сервера. code=INTERNAL_ERROR."
    };
}
