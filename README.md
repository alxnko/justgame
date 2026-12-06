# justgame

Настольная викторина для 2–5 команд в стиле «Своя игра», переписанная на **Godot 4.7.2** (GL Compatibility, окно `1280×720`, stretch `canvas_items` / `expand`).

## Что есть в текущей версии

- **Динамическое поле**: от 1×1 до 10×10 (1–10 тем, в каждой 1–10 вопросов; темы могут иметь разное число вопросов). Новые наборы создаются размером 5×5.
- **Два типа вопросов**: «Текст» (ответ раскрывает ведущий и вручную отмечает результат) и «Выбор» (4 варианта, проверка автоматически). Стоимость вопроса — `(ряд + 1) × 100`.
- **Игра для 2–5 команд**: имена команд, подсчёт очков, порядок хода, экран итогов с победителем/ничьей и быстрым повтором партии.
- **Редактор наборов**: создание, переименование, дублирование логики на уровне хранилища, удаление, черновики (незавершённые наборы сохраняются и видны в редакторе, но не в меню игры).
- **Формат данных набора (schema 2)**: компактный JSON; текстовые поля (`text`, `answer`, `options`) поддерживают встроенные токены изображений `[[img:<файл>]]` / `[[img:<файл>|s|m|l]]` (размеры S/M/L). Разбор токенов — `src/core/rich_text.gd`, рендер в UI — `src/ui/components/rich_content_view.gd`.
- **Портативное хранение**: по умолчанию данные лежат в каталоге `data/` рядом с проектом (в редакторе) или рядом с `.exe` (в сборке). Если каталог недоступен для записи, используется запасной путь `user://justgame_data`.
- **Медиа и пакет набора**: изображения импортируются в `data/media/<id>/` (WebP, дедупликация по содержимому); набор можно упаковать/распаковать как единый файл `.justquiz` (ZIP с `manifest.json`, `quiz.json`, `media/`) через `SaveStore`/`QuizBundle`.
- **Настройки**: тема, акцент, фон, масштаб интерфейса, полноэкранный режим (`F11` / `Alt+Enter`) и другие параметры сохраняются в `settings.json`.

Подробности: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/MEDIA.md](docs/MEDIA.md), [docs/USAGE.md](docs/USAGE.md), [docs/DESIGN.md](docs/DESIGN.md).

## Запуск из исходников

Требуется **Godot 4.7.2**.

```powershell
$Godot = "C:\Godot\Godot_v4.7.2-stable_win64_console.exe"

# Открыть проект в редакторе
& $Godot --path . --editor

# Запустить игру
& $Godot --path .
```

## Сборка / экспорт

В репозитории есть пресет экспорта Windows Desktop (`export_presets.cfg`, путь сборки `build/justgame.exe`). Для экспорта нужны установленные export templates Godot 4.7.2.

```powershell
# Пример (после установки export templates)
& $Godot --headless --path . --export-release "Windows Desktop" "build/justgame.exe"
```

## Где лежат данные

| Что | Путь (портативный режим) | Запасной путь |
|---|---|---|
| Наборы вопросов | `data/quizzes/<id>.json` | `user://justgame_data/quizzes/<id>.json` |
| Изображения набора | `data/media/<id>/*.webp` | `user://justgame_data/media/<id>/*.webp` |
| Фоны | `data/backgrounds/*.webp` | `user://justgame_data/backgrounds/*.webp` |
| Настройки | `data/settings.json` | `user://justgame_data/settings.json` |

Портативный каталог `data/` выбирается автоматически: `<папка проекта>/data` в редакторе, `<папка с exe>/data` в собранной игре. При недоступности записи SaveStore переключается на `user://justgame_data`.

## Проверка (PowerShell)

```powershell
$Godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else { "C:\Godot\Godot_v4.7.2-stable_win64_console.exe" }

# 1) Импорт ресурсов
& $Godot --headless --path . --import

# 2) Статическая проверка чистых скриптов
Get-ChildItem -Path src/core, src/ui/theme, tools -Recurse -Filter *.gd | ForEach-Object {
    $rel = $_.FullName.Substring((Get-Location).Path.Length + 1).Replace('\', '/')
    & $Godot --headless --path . --check-only --script "res://$rel"
    if ($LASTEXITCODE -ne 0) { throw "Parse failed: $rel" }
}

# 3) Headless smoke-запуск (30 кадров)
& $Godot --headless --path . --quit-after 30

# 4) Автоматические проверки
& $Godot --headless --path . --script res://tools/verify_persistence.gd
& $Godot --headless --path . --script res://tools/verify_dynamic.gd
& $Godot --headless --path . --script res://tools/verify_rich_text.gd
& $Godot --headless --path . --script res://tools/verify_media.gd
& $Godot --headless --path . --script res://tools/verify_theme.gd
& $Godot --headless --path . res://tools/ui_smoke.tscn

# 5) Перегенерация темы (после изменений в theme/build_theme)
& $Godot --headless --path . --script res://tools/build_theme.gd
```
