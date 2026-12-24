"""Export the actual PostgreSQL routine definitions with Russian explanations.

Run from the repository root: python Storage/Documentation/export_current_procedures.py
The output is a reference snapshot, not an EF migration.
"""

import json
import os
import pathlib
import re
import subprocess


# Each entry explains both the purpose and the main steps of the current routine.
EXPLANATIONS = {
    "game_api.list_events": ("Получить журнал партии.", "Проверяет участие и возвращает страницу публичных событий без закрытых данных рук."),
    "game_internal.record_public_card_move": ("Записать перемещение карты.", "Назначает порядок сброса и фиксирует открытие свойства."),
    "game_internal.record_public_decision": ("Записать решение игрока.", "При завершении или истечении ответа добавляет публичное событие."),
    "game_internal.record_public_effect": ("Записать розыгрыш карты.", "Добавляет в журнал открытый код эффекта и идентификатор цели."),
    "game_internal.record_public_turn": ("Записать смену хода.", "Фиксирует начало и завершение хода в журнале."),
    "game_internal.record_resource_change": ("Записать изменение ресурсов.", "Сохраняет изменение чести или стойкости для отображения и анимаций."),
    "game_api.join_game_by_code": ("Войти по коду приглашения.", "Находит ожидающую комнату по коду и передаёт вход в процедуру проверки участия."),
    "game_internal.join_game": ("Добавить игрока в ожидающую комнату.", "Внутренняя процедура проверяет свободное место и запускает заполненную партию. Проверка кода выполняется в публичной обёртке."),
    "game_internal.get_state_snapshot": ("Собрать снимок партии.", "Проверяет участие и собирает доступное игроку состояние. Публичная обёртка добавляет версию снимка."),
    "game_internal.bump_game_version": ("Обновить версию партии.", "Триггер увеличивает версию при изменении связанных данных в той же транзакции."),
    "game_internal.bump_session_version": ("Обновить версию комнаты.", "Триггер увеличивает версию при изменении статуса, состава или видимости комнаты."),
    "auth_api.register_user": ("Зарегистрировать учётную запись.", "Проверяет входные данные, создаёт пользователя с готовым хешем пароля и возвращает его профиль."),
    "auth_api.get_login_data": ("Получить данные для входа.", "Ищет пользователя по логину и возвращает хеш пароля для проверки на веб-сервере."),
    "auth_api.get_profile": ("Получить профиль пользователя.", "Читает пользователя по идентификатору и формирует ответ без хеша пароля."),
    "game_api.list_games": ("Показать список доступных комнат.", "Фильтрует открытые партии по статусу, применяет limit/offset и возвращает сведения о комнатах."),
    "game_api.find_game_by_code": ("Найти комнату по коду приглашения.", "Ищет ожидающую партию с заданным кодом и возвращает её данные."),
    "game_api.create_game": ("Создать комнату и назначить хоста.", "Проверяет пользователя, вместимость и таймеры; создаёт комнату и первое место. Перегрузка с признаком приватности может создать закрытую комнату."),
    "game_api.join_game": ("Присоединить пользователя к комнате.", "Проверяет код для закрытой комнаты, затем добавляет игрока и при заполнении запускает партию."),
    "game_api.start_game": ("Запустить партию по команде хоста.", "Проверяет хоста и число игроков, затем вызывает инициализацию ролей, персонажей, колоды и первого хода."),
    "game_api.leave_lobby": ("Вывести игрока из ожидающей комнаты.", "Блокирует партию, удаляет участие и при необходимости передаёт права хоста следующему игроку."),
    "game_api.get_state": ("Получить состояние партии для участника.", "Проверяет участие, строит приватный снимок и добавляет версию и серверные отметки времени."),
    "game_api.get_result": ("Получить итог завершённой партии.", "Проверяет участие и возвращает сохранённый результат с итоговыми очками и ролями."),
    "game_api.list_my_games": ("Показать партии пользователя.", "Отбирает партии по участию и статусу, применяет пагинацию и возвращает JSON."),
    "game_api.play_weapon": ("Разыграть карту оружия по цели.", "Блокирует партию, проверяет ход, карту, лимит оружия и допустимую цель; создаёт эффект атаки и реакцию защитника."),
    "game_api.play_action_card": ("Разыграть карту действия.", "Проверяет карту и параметры конкретного эффекта, создаёт ожидающий эффект и направляет его в обработчик карты."),
    "game_api.play_property": ("Выложить постоянное свойство.", "Проверяет активный ход и карту в руке, отклоняет повтор свойства и переносит карту на стол."),
    "game_api.resolve_decision": ("Ответить на ожидающее решение.", "Проверяет владельца и срок активного решения, применяет выбор через внутренний обработчик и проверяет конец партии."),
    "game_api.end_turn": ("Запросить завершение текущего хода.", "Проверяет действующего игрока, отмечает конец хода; ждёт реакции или переводит в сброс/следующий ход."),
    "game_api.discard_cards": ("Сбросить лишние карты после хода.", "Проверяет фазу и точное число выбранных карт, сбрасывает их и передаёт ход следующему игроку."),
    "game_api.process_timeouts": ("Обработать просроченные действия фоновым процессом.", "Выбирает истёкшие решения и ходы с блокировкой SKIP LOCKED и запускает их автоматическое завершение."),
    "game_internal.require_player": ("Найти активного участника партии.", "Читает player_sessions по партии и пользователю; при отсутствии участия выдаёт ошибку доступа."),
    "game_internal.current_turn_id": ("Найти текущий ход партии.", "Возвращает последний ход, у которого ещё не заполнено ended_at."),
    "game_internal.validate_game_start": ("Проверить право запустить партию.", "Блокирует комнату, проверяет хоста, статус ожидания и допустимое число участников."),
    "game_internal.assign_roles": ("Случайно назначить роли игрокам.", "Составляет набор ролей по числу игроков, перемешивает места, выдаёт роли и стартовую честь; открывает Сёгуна."),
    "game_internal.assign_characters": ("Случайно назначить персонажей.", "Перемешивает игроков и персонажей, записывает персонажа и начальную стойкость каждому игроку."),
    "game_internal.build_deck": ("Собрать колоду партии.", "Создаёт экземпляры карт по copy_count и присваивает им случайные позиции в колоде."),
    "game_internal.shuffle_deck": ("Перемешать колоду.", "Случайным образом перенумеровывает позиции карт, находящихся в Deck."),
    "game_internal.draw_cards": ("Добрать карты в руку игрока.", "При нехватке колоды возвращает сброс и снимает честь, затем переносит верхние карты в руку и пишет событие."),
    "game_internal.deal_initial_hands": ("Раздать начальные руки.", "Идёт от места Сёгуна по кругу и вызывает добор с количеством карт 4/5/5/6/6/7/7."),
    "game_internal.begin_turn": ("Начать ход указанного игрока.", "Создаёт запись хода, восстанавливает стойкость при необходимости, запускает добор и устанавливает время действия."),
    "game_internal.initialize_game": ("Подготовить новую партию.", "Назначает роли и персонажей, собирает и раздаёт колоду, меняет статус на Active и начинает ход Сёгуна."),
    "game_internal.recover_player": ("Восстановить обескровленного игрока.", "Если стойкость равна нулю, возвращает её к базовому значению персонажа."),
    "game_internal.run_draw_phase": ("Выполнить фазу добора.", "Определяет число карт с учётом способности персонажа, добирает их и переводит ход в фазу Play."),
    "game_internal.recycle_discard": ("Вернуть сброс в колоду.", "Перемещает карты Discard в Deck и перемешивает полученную колоду."),
    "game_internal.apply_deck_exhaustion_penalty": ("Снять честь при исчерпании колоды.", "Уменьшает число жетонов чести у активных игроков на один, не опуская значение ниже нуля."),
    "game_internal.enter_play_phase": ("Открыть фазу розыгрыша карт.", "Меняет phase незавершённого хода на Play."),
    "game_internal.request_turn_end": ("Зафиксировать завершение хода.", "Отмечает end_requested и выбирает ожидание реакций либо фазу сброса."),
    "game_internal.enter_discard_phase": ("Открыть фазу сброса.", "Меняет phase незавершённого хода на Discard."),
    "game_internal.discard_selected_cards": ("Сбросить выбранные карты игрока.", "Проверяет принадлежность всех переданных экземпляров руке и переносит их в Discard."),
    "game_internal.finish_turn": ("Завершить ход и передать очередь.", "Помечает ход завершённым, ищет следующего активного игрока по местам и начинает его ход."),
    "game_internal.create_pending_effect": ("Создать контекст игрового эффекта.", "Записывает источник, карту, код эффекта и payload в pending_effects."),
    "game_internal.create_weapon_reaction": ("Запросить реакцию на оружие.", "Создаёт активное решение защитника с вариантами parry/accept и переводит ход в ожидание реакции."),
    "game_internal.play_weapon_effect": ("Запустить эффект оружия.", "Передаёт управление созданию решения защитника для указанной атаки."),
    "game_internal.apply_wounds": ("Нанести раны цели.", "Уменьшает стойкость, пишет событие; при нуле сбрасывает руку, передаёт честь и проверяет конец партии."),
    "game_internal.apply_weapon_hit": ("Применить непринятый защитой удар.", "Читает урон карты, учитывает свойства и способности персонажей, наносит раны и запускает эффекты после попадания."),
    "game_internal.resolve_weapon_reaction": ("Разрешить ответ защитника.", "При parry проверяет и сбрасывает карту защиты; при accept применяет попадание, затем закрывает решение."),
    "game_internal.make_harmless": ("Сделать игрока безвредным.", "Сбрасывает его руку и записывает событие с причиной и источником."),
    "game_internal.transfer_honor": ("Передать жетоны чести.", "Проверяет сумму, уменьшает честь источника, при наличии получателя увеличивает его честь и пишет событие."),
    "game_internal.apply_after_weapon_hit": ("Применить эффект после успешного удара.", "Если атакующий играет за Томоэ, добирает ему одну карту."),
    "game_internal.apply_property_effect": ("Применить постоянное свойство.", "Перемещает синюю карту из руки на стол игрока и фиксирует розыгрыш."),
    "game_internal.enqueue_decision": ("Поставить решение игрока в очередь.", "Сохраняет вид, допустимые ответы, ответ по умолчанию, место в очереди и параметры эффекта."),
    "game_internal.activate_next_decision": ("Активировать следующее решение.", "Находит первое ожидающее решение эффекта, открывает его и задаёт собственный таймер ответа."),
    "game_internal.apply_battle_cry": ("Применить Боевой клич.", "Создаёт последовательные решения других игроков: защититься картой либо принять рану."),
    "game_internal.apply_jujutsu": ("Применить Дзюдзюцу.", "Создаёт решения других игроков: сбросить оружие либо получить рану."),
    "game_internal.apply_rest": ("Применить Отдых.", "Восстанавливает стойкость владельца и даёт карту выбранному игроку."),
    "game_internal.apply_trick": ("Применить Хитрость.", "Случайным образом выбирает карту из руки цели и перемещает её владельцу эффекта."),
    "game_internal.apply_geisha": ("Применить Гейшу.", "Сбрасывает случайную карту руки цели либо указанное открытое свойство со стола."),
    "game_internal.apply_tea_ceremony": ("Применить Чайную церемонию.", "Даёт владельцу три карты и раздаёт остальным участникам по одной."),
    "game_internal.dispatch_action_effect": ("Выбрать обработчик карты действия.", "Читает effect_code и вызывает соответствующую процедуру эффекта карты."),
    "game_internal.close_pending_effect": ("Завершить обработку эффекта.", "Помечает эффект разрешённым, переносит его карту в сброс, возвращает фазу хода и обновляет таймер."),
    "game_internal.continue_effect_queue": ("Продолжить очередь решений эффекта.", "После ответа активирует следующее решение либо завершает эффект, когда очередь пуста."),
    "game_internal.resolve_decision_effect": ("Применить выбранный ответ.", "Проверяет тип решения, вызывает обработчик реакции или действия и переводит очередь к следующему шагу."),
    "game_internal.expire_decision": ("Завершить просроченное решение.", "Проверяет активность и дедлайн, применяет выбор по умолчанию через общий обработчик."),
    "game_internal.auto_discard_excess": ("Автоматически сбросить лишние карты.", "Случайно выбирает требуемое число карт руки и переносит их в сброс."),
    "game_internal.process_expired_turn": ("Обработать истёкшее время действия.", "Проверяет текущую фазу хода, завершает действие или сброс и при необходимости начинает следующий ход."),
    "game_internal.build_scores": ("Посчитать очки без штрафа.", "Строит JSON со счётом игроков и команд с учётом множителей."),
    "game_internal.build_final_scores": ("Рассчитать окончательный результат.", "Применяет штраф к переданной команде и определяет победителя с учётом правил ничьей."),
    "game_internal.calculate_team_scores": ("Сохранить итоговый счёт команд.", "Вызывает расчёт очков и записывает итоговые значения для завершения партии."),
    "game_internal.finish_game": ("Завершить партию.", "Фиксирует причину и время, раскрывает роли и сохраняет неизменяемый итоговый снимок."),
    "game_internal.check_game_finished": ("Проверить условие конца партии.", "Ищет потерю последнего жетона чести и при выполнении условия вызывает завершение партии."),
    "game_internal.reset_action_deadline": ("Начать новый таймер действия.", "Читает длительность из настроек партии и обновляет deadline_at текущего хода."),
}


QUERY = """
SELECT json_agg(json_build_object(
    'name', n.nspname || '.' || p.proname,
    'kind', p.prokind,
    'definition', pg_get_functiondef(p.oid)
) ORDER BY n.nspname, p.proname, p.oid)
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN ('auth_api', 'game_api', 'game_internal')
  AND p.prokind IN ('f', 'p');
"""


def masked_sql(source):
    """Mask quoted text so formatting only touches SQL syntax, never literals."""
    output = []
    quote = None
    index = 0
    while index < len(source):
        char = source[index]
        if quote:
            output.append("~")
            if char == quote:
                if index + 1 < len(source) and source[index + 1] == quote:
                    index += 1
                    output.append("~")
                else:
                    quote = None
        elif char in ("'", '"'):
            quote = char
            output.append("~")
        else:
            output.append(char)
        index += 1
    return "".join(output)


def compact_space(source):
    """Collapse whitespace outside quoted strings without changing their text."""
    mask = masked_sql(source)
    output = []
    index = 0
    while index < len(source):
        if mask[index].isspace() and source[index].isspace():
            output.append(" ")
            while index + 1 < len(source) and source[index + 1].isspace():
                index += 1
        else:
            output.append(source[index])
        index += 1
    return "".join(output).strip()


def split_statements(body):
    """Split PL/pgSQL at semicolons, ignoring semicolons inside strings."""
    mask = masked_sql(body)
    start = 0
    for index, char in enumerate(mask):
        if char == ";":
            statement = compact_space(body[start:index + 1])
            if statement:
                yield statement
            start = index + 1
    tail = compact_space(body[start:])
    if tail:
        yield tail


def top_level_keyword(statement, keyword):
    mask = masked_sql(statement)
    depth = 0
    for match in re.finditer(r"\b" + re.escape(keyword) + r"\b", mask, re.I):
        depth = 0
        for char in mask[:match.start()]:
            depth += (char == "(") - (char == ")")
        if depth == 0:
            yield match.start(), match.end()


def expand_controls(statement):
    """Put inline BEGIN, IF/THEN, ELSE and loop heads on separate lines."""
    while statement:
        statement = statement.strip()
        prefix = re.match(r"^(DECLARE|BEGIN|ELSE|LOOP)\b", statement, re.I)
        if prefix:
            control = prefix.group(1).upper()
            yield control
            statement = statement[prefix.end():]
            continue
        condition = re.match(r"^(IF|ELSIF)\b", statement, re.I)
        if condition:
            positions = list(top_level_keyword(statement, "THEN"))
            if positions:
                end = positions[-1][1]
                yield statement[:end].strip()
                statement = statement[end:]
                continue
        loop = re.match(r"^(FOR|WHILE)\b", statement, re.I)
        if loop:
            positions = list(top_level_keyword(statement, "LOOP"))
            if positions:
                end = positions[-1][1]
                yield statement[:end].strip()
                statement = statement[end:]
                continue
        yield statement
        break


def format_sql_statement(statement, padding):
    """Break top-level SQL clauses while keeping expressions untouched."""
    if not re.match(r"^(SELECT|INSERT|UPDATE|DELETE|WITH|PERFORM)\b", statement, re.I):
        return padding + statement
    mask = masked_sql(statement)
    clauses = re.compile(r"\b(?:FROM|WHERE|GROUP\s+BY|ORDER\s+BY|HAVING|LIMIT|RETURNING|VALUES|SET|JOIN|LEFT\s+JOIN|RIGHT\s+JOIN)\b", re.I)
    breaks = []
    depth = 0
    for match in clauses.finditer(mask):
        depth = sum((char == "(") - (char == ")") for char in mask[:match.start()])
        if depth == 0 and match.start() > 0:
            breaks.append(match.start())
    parts = []
    start = 0
    for point in breaks:
        parts.append(statement[start:point].strip())
        start = point
    parts.append(statement[start:].strip())
    return padding + ("\n" + padding + "  ").join(parts)


def wrap_long_line(line, width=125):
    """Wrap long expressions at commas and SQL connectives outside literals."""
    if len(line) <= width:
        return line
    mask = masked_sql(line)
    candidates = []
    for match in re.finditer(r",|\b(?:AND|OR|WHEN|ELSE|THEN|SELECT|FROM|WHERE|JOIN|ORDER\s+BY|GROUP\s+BY)\b", mask, re.I):
        position = match.end() if match.group() == "," else match.start()
        if position > len(line) - 5:
            continue
        candidates.append(position)
    padding = re.match(r"\s*", line).group()
    continuation = padding + "  "
    pieces = []
    remaining = line.strip()
    offset = len(line) - len(line.lstrip())
    while len((padding if not pieces else continuation) + remaining) > width:
        limit = offset + width - len(continuation)
        choices = [point for point in candidates if offset + 35 <= point <= limit]
        if not choices:
            choices = [point for point in candidates if point > offset + 35]
        if not choices:
            break
        point = choices[-1] if choices[-1] <= limit else choices[0]
        chunk = line[offset:point].strip()
        if not chunk:
            break
        pieces.append((padding if len(pieces) == 0 else continuation) + chunk)
        offset = point
        remaining = line[offset:].strip()
        offset += len(line[offset:]) - len(line[offset:].lstrip())
        candidates = [candidate for candidate in candidates if candidate > offset]
    if not pieces:
        return line
    pieces.append(continuation + remaining)
    return "\n".join(pieces)


def format_body(body):
    """Indent PL/pgSQL blocks and keep one executable statement per line."""
    lines = []
    stack = []
    declaring = False
    for statement in split_statements(body):
        for item in expand_controls(statement):
            upper = item.upper()
            if upper == "DECLARE":
                declaring = True
                level = len(stack)
            elif upper == "BEGIN":
                declaring = False
                level = len(stack)
                stack.append("BEGIN")
            elif upper.startswith(("END IF", "END LOOP", "END CASE")):
                if stack:
                    stack.pop()
                level = len(stack)
            elif upper in ("END", "END;"):
                if stack:
                    stack.pop()
                level = len(stack)
            elif upper == "ELSE" or upper.startswith("ELSIF "):
                level = max(0, len(stack) - 1)
            elif upper.startswith("EXCEPTION WHEN "):
                level = max(0, len(stack) - 1)
            else:
                level = len(stack) if stack else int(declaring)
                if (upper.startswith("IF ") and upper.endswith(" THEN")
                        or upper.startswith(("FOR ", "WHILE ")) and upper.endswith(" LOOP")
                        or upper == "LOOP"):
                    stack.append("CONTROL")
            padding = "  " * level
            formatted = format_sql_statement(item, padding)
            lines.extend(wrap_long_line(line) for line in formatted.splitlines())
    return "\n".join(lines)


def format_signature(header):
    first, *rest = header.splitlines()
    if len(first) <= 125 or "(" not in first or ")" not in first:
        return header
    opening = first.index("(")
    closing = first.rindex(")")
    arguments = first[opening + 1:closing]
    mask = masked_sql(arguments)
    starts = [0]
    depth = 0
    for index, char in enumerate(mask):
        depth += (char == "(") - (char == ")")
        if char == "," and depth == 0:
            starts.append(index + 1)
    parts = [arguments[start:end].strip() for start, end in zip(starts, starts[1:] + [len(arguments)])]
    signature = first[:opening + 1] + "\n" + "\n".join("  " + part for part in parts) + "\n" + first[closing:]
    return "\n".join([signature, *rest])


def format_definition(definition):
    """Keep PostgreSQL's exact definition and change whitespace in its body."""
    definition = definition.strip().rstrip(";") + ";"
    match = re.search(r"\bAS (\$[a-z_]*\$)(.*)\1;\Z", definition, re.I | re.S)
    if not match:
        raise ValueError("Could not find routine body")
    header = definition[:match.start()].rstrip()
    header = re.sub(r"\n ([A-Z])", r"\n\1", header)
    header = format_signature(header)
    formatted = f"{header}\nAS {match.group(1)}\n{format_body(match.group(2))}\n{match.group(1)};"
    original_tokens = significant_characters(definition.strip().rstrip(";") + ";")
    formatted_tokens = significant_characters(formatted)
    if original_tokens != formatted_tokens:
        # Preserve PostgreSQL's definition when the formatter cannot safely
        # handle a complex expression.
        return definition
    return formatted


def significant_characters(source):
    """Compare routines while ignoring only whitespace outside quoted text."""
    mask = masked_sql(source)
    return "".join(char for char, masked in zip(source, mask)
                   if not (char.isspace() and masked.isspace()))


def main():
    process = subprocess.run(
        ["docker", "exec", os.environ.get("SAMURAI_POSTGRES_CONTAINER", "samurai-sword-postgres"), "psql", "-X", "-qAt",
         "-v", "ON_ERROR_STOP=1", "-U", "samurai", "-d", "samurai_sword", "-c", QUERY],
        capture_output=True, text=True, check=True, encoding="utf-8",
    )
    routines = json.loads(process.stdout)
    actual = {routine["name"] for routine in routines}
    if actual != EXPLANATIONS.keys():
        raise RuntimeError(f"Missing explanations: {sorted(actual - EXPLANATIONS.keys())}; "
                           f"not present in DB: {sorted(EXPLANATIONS.keys() - actual)}")

    counts = {"p": sum(item["kind"] == "p" for item in routines),
              "f": sum(item["kind"] == "f" for item in routines)}
    lines = [
        "-- Текущие определения, выгруженные из PostgreSQL через pg_get_functiondef.",
        "-- Справочный снимок: не подключать как миграцию и не редактировать вручную.",
        "-- Обновить: python Storage/Documentation/export_current_procedures.py",
        f"-- Всего: {counts['p']} процедур, {counts['f']} функции.",
        "",
    ]
    current_schema = None
    for routine in routines:
        schema = routine["name"].split(".")[0]
        if schema != current_schema:
            lines.extend([f"-- ===== {schema} =====", ""])
            current_schema = schema
        purpose, mechanism = EXPLANATIONS[routine["name"]]
        lines.extend([
            f"-- Назначение: {purpose}",
            f"-- Как работает: {mechanism}",
            format_definition(routine["definition"]),
            "",
        ])
    destination = pathlib.Path(__file__).with_name("current_procedures.sql")
    destination.write_text("\n".join(lines), encoding="utf-8", newline="\n")
    print(f"Exported {len(routines)} routines to {destination}")


if __name__ == "__main__":
    main()
