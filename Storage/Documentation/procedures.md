# Полный список SQL-процедур «Меч самурая»

Это каталог PostgreSQL-процедур. Действующие определения с комментариями находятся в [current_procedures.sql](current_procedures.sql). Файлы `Storage/Migrations/Sql/` хранят историю изменений: публичные процедуры вызывает веб-сервер, внутренние — только PostgreSQL.

## 1. Публичные процедуры, вызываемые веб-сервером

Клиент напрямую не подключается к PostgreSQL. Он вызывает HTTP API, после чего веб-сервер вызывает одну из процедур этого раздела.

| № | Процедура | Назначение | Входные параметры |
|---:|---|---|---|
| 1 | `auth_api.register_user` | Регистрация пользователя | `login text`, `name text`, `password_hash text` |
| 2 | `auth_api.get_login_data` | Получение пользователя и хеша для проверки пароля веб-сервером | `login text` |
| 3 | `auth_api.get_profile` | Получение профиля | `actor_user_id bigint` |
| 4 | `game_api.list_games` | Список комнат | `status text`, `limit integer`, `offset integer` |
| 5 | `game_api.find_game_by_code` | Поиск комнаты по коду | `join_code varchar(6)` |
| 6 | `game_api.create_game` | Создание комнаты и добавление хоста; сохранение длительности действия и ответа из конфигурации сервера | `actor_user_id bigint`, `max_players smallint`, `action_seconds integer`, `reaction_seconds integer` |
| 7 | `game_api.join_game` | Присоединение к комнате и возможный автозапуск | `game_id bigint`, `actor_user_id bigint` |
| 8 | `game_api.start_game` | Ручной запуск партии хостом | `game_id bigint`, `actor_user_id bigint` |
| 9 | `game_api.leave_lobby` | Выход из не начавшейся комнаты | `game_id bigint`, `actor_user_id bigint` |
| 10 | `game_api.get_state` | Безопасный снимок партии для конкретного участника | `game_id bigint`, `actor_user_id bigint` |
| 11 | `game_api.get_result` | Итог завершённой партии | `game_id bigint`, `actor_user_id bigint` |
| 12 | `game_api.list_my_games` | Активные или завершённые партии пользователя | `actor_user_id bigint`, `status text`, `limit integer`, `offset integer` |
| 13 | `game_api.play_weapon` | Розыгрыш оружия по выбранной цели | `game_id bigint`, `actor_user_id bigint`, `card_instance_id bigint`, `target_player_id bigint` |
| 14 | `game_api.play_action_card` | Розыгрыш карты действия | `game_id bigint`, `actor_user_id bigint`, `card_instance_id bigint`, `target_player_id bigint NULL`, `target_zone text NULL`, `target_card_instance_id bigint NULL` |
| 15 | `game_api.play_property` | Розыгрыш постоянного свойства | `game_id bigint`, `actor_user_id bigint`, `card_instance_id bigint` |
| 16 | `game_api.resolve_decision` | Ответ на атаку или обязательный выбор | `game_id bigint`, `actor_user_id bigint`, `decision_id bigint`, `choice text`, `card_instance_id bigint NULL` |
| 17 | `game_api.end_turn` | Завершение хода | `game_id bigint`, `actor_user_id bigint` |
| 18 | `game_api.discard_cards` | Ручной сброс лишних карт | `game_id bigint`, `actor_user_id bigint`, `card_instance_ids bigint[]` |
| 19 | `game_api.process_timeouts` | Фоновая обработка просроченных решений и ходов | `batch_limit integer` |

## 2. Подготовка и запуск партии

| № | Процедура | Назначение | Входные параметры |
|---:|---|---|---|
| 20 | `game_internal.validate_game_start` | Проверить статус комнаты, права хоста и число участников | `game_id bigint`, `actor_user_id bigint` |
| 21 | `game_internal.initialize_game` | Координировать полную инициализацию партии | `game_id bigint` |
| 22 | `game_internal.assign_roles` | Перемешать и назначить роли по числу игроков | `game_id bigint` |
| 23 | `game_internal.assign_characters` | Случайно назначить уникальных персонажей | `game_id bigint` |
| 24 | `game_internal.build_deck` | Создать экземпляры карт партии по составу колоды | `game_id bigint`, `ruleset_code text` |
| 25 | `game_internal.shuffle_deck` | Случайно определить позиции карт колоды | `game_id bigint` |
| 26 | `game_internal.deal_initial_hands` | Раздать начальные руки 4/5/5/6/6/7/7 от места Сёгуна | `game_id bigint` |

## 3. Ход, восстановление и колода

| № | Процедура | Назначение | Входные параметры |
|---:|---|---|---|
| 27 | `game_internal.begin_turn` | Создать ход, назначить дедлайн и запустить его начальные фазы | `game_id bigint`, `player_id bigint` |
| 28 | `game_internal.recover_player` | Полностью восстановить стойкость обескровленного игрока в начале его хода | `game_id bigint`, `player_id bigint` |
| 29 | `game_internal.run_draw_phase` | Рассчитать число карт с учётом персонажа и выполнить добор | `game_id bigint`, `turn_id bigint`, `player_id bigint` |
| 30 | `game_internal.draw_cards` | Взять заданное число карт из колоды | `game_id bigint`, `player_id bigint`, `card_count integer`, `source_code text` |
| 31 | `game_internal.recycle_discard` | Переместить сброс в колоду и перемешать его | `game_id bigint` |
| 32 | `game_internal.apply_deck_exhaustion_penalty` | Снять по одному жетону чести при формировании новой колоды | `game_id bigint` |
| 33 | `game_internal.enter_play_phase` | Перевести ход в фазу розыгрыша карт | `game_id bigint`, `turn_id bigint` |
| 34 | `game_internal.request_turn_end` | Зафиксировать запрос завершения хода, включая отложенное завершение при реакциях | `game_id bigint`, `turn_id bigint` |
| 35 | `game_internal.enter_discard_phase` | Рассчитать превышение лимита руки и открыть фазу сброса | `game_id bigint`, `turn_id bigint` |
| 36 | `game_internal.discard_selected_cards` | Проверить и переместить выбранные карты руки в сброс | `game_id bigint`, `player_id bigint`, `card_instance_ids bigint[]` |
| 37 | `game_internal.finish_turn` | Закрыть текущий ход и начать ход следующего доступного игрока | `game_id bigint`, `turn_id bigint` |

## 4. Оружие, урон, честь и обескровливание

| № | Процедура | Назначение | Входные параметры |
|---:|---|---|---|
| 38 | `game_internal.create_pending_effect` | Сохранить контекст карты до завершения всех решений | `game_id bigint`, `source_player_id bigint`, `card_instance_id bigint`, `effect_code text`, `payload jsonb` |
| 39 | `game_internal.play_weapon_effect` | Проверить оружие, дистанцию, сложность и создать эффект атаки | `game_id bigint`, `effect_id bigint`, `attacker_player_id bigint`, `target_player_id bigint`, `card_instance_id bigint` |
| 40 | `game_internal.create_weapon_reaction` | Создать решение защитника для «Защиты» или принятия удара | `game_id bigint`, `effect_id bigint`, `target_player_id bigint` |
| 41 | `game_internal.resolve_weapon_reaction` | Применить выбранную реакцию на оружие | `game_id bigint`, `decision_id bigint`, `choice text`, `defense_card_instance_id bigint NULL` |
| 42 | `game_internal.apply_weapon_hit` | Рассчитать итоговый урон с учётом персонажей и свойств | `game_id bigint`, `effect_id bigint` |
| 43 | `game_internal.apply_wounds` | Уменьшить стойкость игрока и проверить обескровливание | `game_id bigint`, `source_player_id bigint NULL`, `target_player_id bigint`, `wound_count integer`, `source_code text` |
| 44 | `game_internal.make_harmless` | Перевести игрока в состояние обескровливания при нулевой стойкости или пустой руке | `game_id bigint`, `player_id bigint`, `source_player_id bigint NULL`, `reason_code text` |
| 45 | `game_internal.transfer_honor` | Передать или снять жетоны чести и проверить конец партии | `game_id bigint`, `from_player_id bigint`, `to_player_id bigint NULL`, `amount integer`, `reason_code text` |
| 46 | `game_internal.apply_after_weapon_hit` | Применить эффекты после успешной атаки, включая добор Томоэ | `game_id bigint`, `attacker_player_id bigint`, `target_player_id bigint`, `effect_id bigint` |
| 47 | `game_internal.apply_property_effect` | Разместить синюю карту перед игроком и обновить постоянные эффекты | `game_id bigint`, `player_id bigint`, `card_instance_id bigint`, `effect_code text` |

## 5. Карты действий

| № | Процедура | Назначение | Входные параметры |
|---:|---|---|---|
| 48 | `game_internal.dispatch_action_effect` | Выбрать обработчик по `effect_code` карты | `game_id bigint`, `effect_id bigint`, `source_player_id bigint`, `card_instance_id bigint`, `target_player_id bigint NULL`, `target_zone text NULL`, `target_card_instance_id bigint NULL` |
| 49 | `game_internal.apply_battle_cry` | Создать последовательные решения остальных необескровленных игроков | `game_id bigint`, `effect_id bigint`, `source_player_id bigint` |
| 50 | `game_internal.apply_jujutsu` | Создать решения: сбросить оружие или получить рану | `game_id bigint`, `effect_id bigint`, `source_player_id bigint` |
| 51 | `game_internal.apply_rest` | Полностью восстановить владельца и дать карту выбранному игроку | `game_id bigint`, `effect_id bigint`, `source_player_id bigint`, `target_player_id bigint` |
| 52 | `game_internal.apply_trick` | Случайно забрать карту из руки выбранного игрока | `game_id bigint`, `effect_id bigint`, `source_player_id bigint`, `target_player_id bigint` |
| 53 | `game_internal.apply_geisha` | Сбросить случайную карту руки либо выбранное открытое свойство | `game_id bigint`, `effect_id bigint`, `source_player_id bigint`, `target_player_id bigint`, `target_zone text`, `target_card_instance_id bigint NULL` |
| 54 | `game_internal.apply_tea_ceremony` | Выдать владельцу три карты, остальным игрокам по одной | `game_id bigint`, `effect_id bigint`, `source_player_id bigint` |

Карта «Защита» не имеет отдельной процедуры розыгрыша: она применяется через `resolve_weapon_reaction` либо через решение Боевого клича.

## 6. Очередь обязательных решений

| № | Процедура | Назначение | Входные параметры |
|---:|---|---|---|
| 55 | `game_internal.enqueue_decision` | Добавить решение игрока в очередь эффекта | `game_id bigint`, `effect_id bigint`, `player_id bigint`, `kind text`, `allowed_choices jsonb`, `default_choice text`, `deadline_at timestamptz`, `queue_position integer`, `payload jsonb` |
| 56 | `game_internal.activate_next_decision` | Активировать следующее решение очереди и начать его собственный таймер | `game_id bigint`, `effect_id bigint` |
| 57 | `game_internal.resolve_decision_effect` | Направить ответ в обработчик соответствующего вида решения | `game_id bigint`, `decision_id bigint`, `choice text`, `card_instance_id bigint NULL` |
| 58 | `game_internal.continue_effect_queue` | После ответа применить последствия и перейти к следующему решению | `game_id bigint`, `effect_id bigint` |
| 59 | `game_internal.close_pending_effect` | Завершить эффект, переместить карту и продолжить или завершить ход | `game_id bigint`, `effect_id bigint` |
| 60 | `game_internal.expire_decision` | Применить выбор по умолчанию для просроченного решения | `game_id bigint`, `decision_id bigint`, `processed_at timestamptz` |

## 7. Таймеры, окончание партии и повтор запросов

| № | Процедура | Назначение | Входные параметры |
|---:|---|---|---|
| 61 | `game_internal.process_expired_turn` | Завершить ход, когда истекло время текущего действия | `game_id bigint`, `turn_id bigint`, `processed_at timestamptz` |
| 62 | `game_internal.auto_discard_excess` | Случайно сбросить лишние карты после тайм-аута | `game_id bigint`, `player_id bigint`, `required_count integer` |
| 63 | `game_internal.check_game_finished` | Проверить потерю последнего жетона чести после изменения игрового состояния | `game_id bigint`, `trigger_player_id bigint NULL`, `reason_code text` |
| 64 | `game_internal.calculate_team_scores` | Посчитать очки команд, множители ролей, штраф союзного удара и правила ничьей | `game_id bigint` |
| 65 | `game_internal.finish_game` | Закрыть партию, раскрыть роли и сохранить итоговый снимок | `game_id bigint`, `reason_code text`, `finished_at timestamptz` |
| 66 | `game_internal.reset_action_deadline` | Начать новый отсчёт времени для следующего действия или сброса карт | `game_id bigint` |

## Итого

- Публичные процедуры, вызываемые веб-сервером: **19**.
- Внутренние игровые процедуры PostgreSQL: **47**.
- Всего SQL-процедур: **66**.

Актуальные определения всех процедур и функций, включая перегрузки, приведены в [current_procedures.sql](current_procedures.sql). В частности, `game_internal.build_scores` считает базовые очки, а `game_internal.build_final_scores` применяет штраф команды, переданный при завершении партии.
