# Лабораторная работа №4 — CI/CD (GitHub Actions)

Реализация базового уровня воркшопа [inview-club/workshops/2026/04-ci-cd/basic](https://github.com/inview-club/workshops/tree/main/2026/04-ci-cd/basic) с использованием **GitHub Actions**.

## Описание проекта

В директории `lab4/` расположено консольное Go-приложение `go-stats-cli` (`go.mod`, `main.go`, `stats.go`, `stats_test.go`), вычисляющее количество, сумму, минимум, максимум и среднее арифметическое переданных целых чисел.

В исходном коде (`main.go` и `stats.go`) намеренно сохранены ошибки форматирования из задания воркшопа, чтобы продемонстрировать работу неблокирующей проверки `gofmt` (`continue-on-error: true`).

---

## Реализованный CI/CD Pipeline

Конфигурация описана в [`.github/workflows/lab4-ci.yml`](../.github/workflows/lab4-ci.yml).

### Глобальные переменные (`env`)
- `APP_DIR: lab4` — рабочая директория Go-приложения.
- `BUILD_PATH: ./stats` — глобальная переменная пути к собираемому бинарнику, используемая как на этапе сборки (`build`), так и при запуске артефакта (`deploy`).

### Этапы и джобы (Jobs)

1. **`test` (`Test (go test)`)** — *Задание 2*
   - Устанавливает Go `1.25` (`actions/setup-go@v5`) и запускает модульные тесты `go test -v ./...`.
   - При падении любого теста последующая сборка не запускается.

2. **`format` (`Format check (gofmt)`)** — *Задание 3*
   - Выполняется параллельно с `test` и проверяет форматирование командой `test -z "$(gofmt -l .)"`, выводя список неотформатированных файлов и аннотацию `::warning::`.
   - Настроена опция `continue-on-error: true` (аналог `allow_failure: true` в GitLab CI), поэтому найденные ошибки форматирования (`main.go`, `stats.go`) фиксируются как предупреждение, но не проваливают Pipeline и не блокируют сборку.

3. **`build` (`Build binary`)** — *Задания 2, 3 и 4*
   - Зависит от успешного выполнения тестов (`needs: [test]`).
   - Собирает бинарник командой `go build -o "$BUILD_PATH" .`.
   - Сохраняет собранный бинарник как артефакт `stats-binary` через `actions/upload-artifact@v4` (срок хранения 7 дней).

4. **`deploy` (`Deploy (run stats from artifact)`)** — *Задание 4*
   - Зависит от `build` (`needs: [build]`), **не устанавливает Go** и **не пересобирает** приложение.
   - Загружает артефакт `stats-binary` (`actions/download-artifact@v4`), выставляет права `chmod +x "$BUILD_PATH"` и запускает бинарник: `"$BUILD_PATH" 10 20 30 40`.
   - **Правила запуска по веткам:**
     ```yaml
     if: github.ref != 'refs/heads/main' || github.event_name == 'workflow_dispatch'
     ```
     - в feature-ветках (`lab4` и др.) и Pull Request джоба `deploy` запускается **автоматически**;
     - в основной ветке `main` автоматический запуск при `push` пропускается — запуск возможен только **вручную** через триггер `workflow_dispatch` (кнопка **Run workflow** в GitHub Actions, с опциональным параметром `numbers`).

---

## Проверка работы

После пуша ветки `lab4` и открытия Pull Request `lab4` → `main` во вкладке **Actions** запускается workflow **Lab 4 — Go CLI CI/CD**:
- `test` — успешно проходят все юнит-тесты (`TestCalculateStats`, `TestParseNumbers`, `TestRun`);
- `format` — обнаруживает неотформатированные `main.go` и `stats.go`, выдаёт предупреждение и не прерывает Pipeline (`continue-on-error: true`);
- `build` — собирает `./stats` с использованием `BUILD_PATH` и загружает артефакт `stats-binary`;
- `deploy` — автоматически запускается в ветке `lab4` / PR, скачивает артефакт и выводит статистику для `10 20 30 40`:
  ```text
  Count:   4
  Sum:     100
  Min:     10
  Max:     40
  Average: 25.00
  ```
