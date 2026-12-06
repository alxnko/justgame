# Архитектура justgame

Проект написан на **Godot 4.7.2** (GDScript, строгая типизация, UTF-8 без BOM, язык интерфейса — русский).

## 1. Слои и структура каталогов

```text
src/
├── core/                 # Чистые RefCounted-модели и правила игры (без Node, FileAccess, SceneTree)
│   ├── app_settings.gd   # AppSettings — сериализация/десериализация настроек
│   ├── game_session.gd   # GameSession — команды, ходы, очки, ответы, ранжирование
│   ├── operation_result.gd # OperationResult — возврат ok/message без исключений
│   ├── question_data.gd  # QuestionData — TEXT/CHOICE, валидация, legacy-парсер
│   ├── quiz_set.gd       # QuizSet — 1–10 тем × 1–10 вопросов (неровные столбцы), черновик vs играбельный набор, демо-набор (5×5)
│   ├── quiz_theme.gd     # QuizTheme — тема и список вопросов
│   └── team_data.gd      # TeamData — рантайм-состояние команды
├── services/             # Автозагрузки уровня приложения (Node)
│   ├── save_store.gd     # Autoload Saves — вся работа с диском (JSON, настройки, миграция)
│   └── app.gd            # Autoload App — навигация, переходы, фон, тосты, окно, диалог настроек
├── state/                # Автозагрузка игровой сессии (Node)
│   └── game_state.gd     # Autoload GameState — фасад между экранами (pending_quiz / session)
└── ui/
    ├── theme/            # ui_theme.tres (генерируется из tools/build_theme.gd)
    ├── components/       # Переиспользуемые компоненты (team_name_row, team_score_row, result_row, toast)
    ├── dialogs/          # Глобальные диалоги (settings_dialog)
    └── screens/          # Экраны приложения
        ├── menu/         # Главное меню (main_scene)
        ├── team_setup/   # Настройка названий команд
        ├── board/        # Динамическое поле (1–10 тем × 1–10 вопросов) и табло
        ├── question/     # Экран вопроса (TEXT / CHOICE)
        ├── results/      # Экран итогов
        └── editor/       # Редактор наборов (editor, theme_editor, question_editor)
tools/
└── build_theme.gd        # Генератор res://src/ui/theme/ui_theme.tres
```

## 2. Правила зависимостей

Направление зависимостей строго однонаправленное:

```text
UI (screens / components / dialogs)
  ├── читает/вызывает -> App, GameState, Saves
  └── использует      -> core/*
App, GameState, Saves
  └── используют      -> core/*
core/*
  └── не зависит ни от чего (ни Node, ни FileAccess, ни SceneTree, ни автозагрузок)
```

Жёсткие запреты:
- **Никакого `FileAccess` / `DirAccess` в `src/core/` и `src/ui/`** — вся работа с файлами только в `SaveStore` (`Saves`).
- **Никакой игровой логики в `src/ui/`** — подсчёт очков, смена хода, защита от дубликатов имён и проверка окончания партии живут исключительно в `GameSession`.
- **Никаких захардкоженных `5` и `25` в UI** — используйте `session.total_questions()`, `session.answered_count()`, `QuizSet.MIN_THEMES` / `MAX_THEMES` / `DEFAULT_THEMES`, `QuizTheme.MIN_QUESTIONS` / `MAX_QUESTIONS` / `DEFAULT_QUESTIONS`, `GameSession.POINTS_PER_QUESTION_STEP`. Стоимость вопроса в строке `i` равна `(i + 1) * POINTS_PER_QUESTION_STEP` (`100..1000` для 1–10 строк). На неровных досках (темы с разным числом вопросов) сетка строится по максимуму вопросов в теме, а отсутствующие ячейки отображаются неактивными и не засчитываются в `total_questions()`.
- **Никакого `:=` с выражениями, возвращающими `Variant`** (`Dictionary.get`, `get_meta`, `get_item_metadata`, `PackedScene.instantiate`, `JSON.data`) — Godot 4.7 трактует `INFERRED_VARIANT` как ошибку; всегда указывайте явный тип.
- **Не редактируйте `src/ui/theme/ui_theme.tres` вручную** — меняйте `tools/build_theme.gd` и пересобирайте тему.

## 3. Контракты автозагрузок

Порядок автозагрузок в `project.godot`:

1. **`Saves`** (`res://src/services/save_store.gd`, `class_name SaveStore`)
   - Хранит `settings: AppSettings`, сигнал `quizzes_changed`.
   - `list_quizzes() -> Array[QuizSet]` — все структурно валидные наборы (включая черновики), отсортированные по названию.
   - `list_playable_quizzes() -> Array[QuizSet]` — только полные наборы (`quiz.is_playable()`).
   - `load_quiz(id) -> QuizSet`, `save_quiz(quiz, previous_id = "") -> OperationResult`, `delete_quiz(id) -> OperationResult`.
   - `save_settings() -> OperationResult`.
   - Корректно обрабатывает переименование с изменением регистра на регистронезависимых ФС (Windows/macOS) и согласует `make_id()` с `_safe_id()`.

2. **`GameState`** (`res://src/state/game_state.gd`)
   - Хранит `pending_quiz: QuizSet`, `pending_team_count: int`, `session: GameSession`.
   - `prepare_game(quiz, team_count) -> bool` — клонирует играбельный набор, сбрасывает старую сессию.
   - `begin_game(team_names) -> bool` — создаёт и настраивает `GameSession`.
   - `open_question(t, q) -> bool`, `resolve_answer(correct) -> int`, `is_finished() -> bool`, `restart_session() -> bool`, `clear()`.
   - Экраны остаются без собственного долговременного состояния; переход `Board -> Menu` сохраняет активную сессию, выход с экрана `Results -> Menu` вызывает `GameState.clear()`.

3. **`App`** (`res://src/services/app.gd`)
   - Роутинг: `goto_menu()`, `goto_setup()`, `goto_board()`, `goto_question()`, `goto_results()`, `goto_editor()`.
   - Плавный fade-переход (`_transition_rect`). Если экран в `_ready()` вызывает редирект (например, `Board -> Results` при завершённой сессии или `TeamSetup -> Menu` без `pending_quiz`), `App.goto()` ставит целевой экран в очередь и переключается на него до снятия затемнения.
   - Глобальные слои: фон (`BackdropLayer`, `layer = -100`), диалог настроек (`UILayer`, `800`), тосты (`ToastLayer`, `850`), затемнение перехода (`TransitionLayer`, `1000`).
   - Глобальные хоткеи: `F11` и `Alt+Enter` переключают полноэкранный режим.
   - `open_settings()`, `toast(message, kind = AppToast.Kind.INFO)`, `set_fullscreen()`, `set_ui_scale()`, `set_background_color()`, `reset_settings()`.

## 4. Форматы сохранений

Файлы хранятся в `user://`:
- `user://settings.json` — настройки приложения (`background`, `fullscreen`, `ui_scale`, `team_count`, `last_quiz_id`).
- `user://quizzes/<id>.json` — наборы вопросов (`schema: 2`).

Схема набора версии 2:

```json
{
  "schema": 2,
  "title": "Название набора",
  "version": "1.0.0",
  "themes": [
    {
      "name": "Тема 1",
      "questions": [
        { "type": "text", "text": "Вопрос?", "answer": "Ответ" },
        { "type": "choice", "text": "Вопрос?", "options": ["A", "B", "C", "D"], "correct": 0 }
      ]
    }
  ]
}
```

Миграция legacy-данных выполняется однократно при старте `Saves`:
- Ищутся каталоги `./data` рядом с исполняемым файлом и в корне проекта.
- Поддерживаются старый формат настроек (`{"color": {"r", "g", "b"}}`) и старый массивный формат наборов (`[version, [theme_name, q1..q5], ...]`), включая `type: 0/1` и варианты выбора в поле `"answer"`.
- Существующие файлы в `user://` никогда не перезаписываются.

## 5. Правила редактора наборов

- **Черновики разрешены**: сохранение требует прохождения `QuizSet.validate_structure()` (непустое название, от `1` до `10` тем, в каждой от `1` до `10` вопросов; темы могут иметь разное число вопросов). Неполные наборы и наборы с повторяющимися названиями тем сохраняются как черновики, отображаются в списке редактора с пометкой `(черновик)` и скрыты в главном меню до прохождения полной валидации (`QuizSet.is_playable()`: уникальные непустые названия тем без учёта регистра и все валидные вопросы). Новые наборы по умолчанию создаются размером `5×5`.
- **Всегда 4 варианта ответа**: `QuestionEditor` хранит 4 поля вариантов и всегда записывает массив длины 4 в `QuestionData.options`.
- **Отслеживание изменений**: `_dirty` выставляется при любом пользовательском вводе (во время загрузки данных `_syncing = true` подавляет сигналы). Переключение набора, создание нового и выход в меню при `_dirty == true` требуют подтверждения через `ConfirmationDialog`.
- **Удаление**: доступно только для уже сохранённого набора (`_previous_id != ""`) и всегда подтверждается через `ConfirmationDialog`.

## 6. Как добавить новый экран

1. Создайте каталог `src/ui/screens/<name>/` с парой `<name>.tscn` и `<name>.gd` (корень `Control`, `anchors_preset = 15`, `unique_name_in_owner = true` для всех узлов, к которым обращается скрипт).
2. Добавьте значение в `App.Screen`, `preload(...)` в `App.SCENES` и хелпер `goto_<name>()` в `src/services/app.gd`.
3. В `_ready()` подключите сигналы, проверьте предусловия (`GameState.has_active_session()` / `has_pending_game()`) и при их отсутствии сделайте `App.goto_menu.call_deferred()`.
4. Обеспечьте навигацию с клавиатуры (`grab_focus()` на первичном элементе) и адаптивность в диапазоне от `960×540` до `1920×1080` (контейнеры, `ScrollContainer` для переменного контента, без ручных пиксельных костылей).
5. Используйте готовые вариации из `ui_theme.tres`; если действительно нужна новая вариация, добавьте её в `tools/build_theme.gd` и пересоберите тему.

## 7. Верификация

Перед сдачей изменений обязательно проверяйте:
1. `--headless --path . --import` — 0 ошибок.
2. `--headless --path . --quit-after 3` — чистый `stderr` без `SCRIPT ERROR` и `ERROR`.
3. `--headless --path . --check-only --script <file>` для всех скриптов, не ссылающихся на автозагрузки (в Godot 4 `--check-only --script` не регистрирует автозагрузки; скрипты с автозагрузками компилируются при загрузке проекта и через сцену/тест-раннер).
4. Инстанцирование всех экранов без runtime-ошибок и сквозной прогон сессии (`prepare_game -> begin_game -> open_question -> resolve_answer -> results`, плюс цикл сохранения/загрузки/удаления черновика через `Saves`).
5. Визуальная проверка экранов на `960×540`, `1280×720` и `1920×1080` (отсутствие обрезания и наложений).

## 8. Зоны владения модулями (для субагентов)

| Модуль | Путь | Ответственность |
|---|---|---|
| Игровое ядро | `src/core/**` | Модели, правила, валидация, сериализация, без Godot-зависимостей сцены |
| Сохранения | `src/services/save_store.gd` | Файловая система, JSON, настройки, миграция |
| Оболочка | `src/services/app.gd`, `src/ui/dialogs/**`, `src/ui/components/toast.*` | Навигация, окно, тосты, настройки |
| Состояние партии | `src/state/game_state.gd` | Фасад активной/подготавливаемой сессии |
| Игровые экраны | `src/ui/screens/{menu,team_setup,board,question,results}/**`, `src/ui/components/*_row.*` | Основной игровой цикл |
| Редактор наборов | `src/ui/screens/editor/**` | Управление наборами, формами тем и вопросов |
| Тема | `tools/build_theme.gd`, `src/ui/theme/ui_theme.tres` | Единый источник визуального стиля |
| Документация | `README.md`, `docs/ARCHITECTURE.md` | Инструкции и архитектурные контракты |
