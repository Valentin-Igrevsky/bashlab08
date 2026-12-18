# Лабораторная № 8 — OWASP ZAP

[Итоговый отчёт](report-lab08.md) · [Задание](ASSIGNMENT.md)

Результат baseline (уникальные типы alert):

| Risk | До | После |
|---|---:|---:|
| High | 0 | 0 |
| Medium | 2 | 0 |
| Low | 4 | 0 |
| Informational | 3 | 3 |

Ручные HTTP-проверки и Chromium подтвердили XSS и подделку роли до исправлений и их отсутствие после. Дополнительно подтверждены и исправлены SQLi, SSTI и path traversal. Все 9 регрессионных тестов прошли. Baseline не выполняет активные атаки, его нулевой счётчик High не означает отсутствие SQLi/XSS.

## Повторение

Требования: Linux, Docker Compose, Python 3 для конвертации. Приложение и тесты работают в Python 3.11 внутри Docker, поскольку исходные Flask/Werkzeug несовместимы с Python 3.14 хоста.

```bash
python3 -m venv venv
venv/bin/pip install -r requirements.txt
source dast/image.env
docker pull "$ZAP_IMAGE"
docker compose up -d --build
curl -i http://127.0.0.1:8080/
PHASE=after ./dast/zap_scan.sh
./scripts/manual.sh after
docker run --rm --network none -v "$PWD:/work:ro" -w /work lab08-vulnerable-app python scripts/test_security.py
python3 scripts/report.py
```

Сканирование перезаписывает артефакты соответствующей фазы. До изменения сохранённых доказательств создайте копию репозитория. Чтобы воспроизвести уязвимое состояние, используйте отдельный checkout коммита `869da0f`, запустите `docker compose up -d --build`, затем `./scripts/manual.sh before` и `PHASE=before ./dast/zap_scan.sh`. Остановите текущий стенд перед запуском другого checkout: оба используют порт 8080 и одно имя контейнера.

Браузерные проверки опциональны: нужны Chromium по `/usr/bin/chromium` и `venv/bin/pip install playwright`. Команда: `venv/bin/python scripts/browser.py after` (или `before` на исходном стенде). Обработчик диалога записывает факт alert в JSON. Редактирование cookies через Playwright использует браузерное хранилище, а не ручной интерфейс DevTools.

`scripts/report.py` обновляет сводку `evidence/summary.json`; текст итогового отчёта редактируется отдельно.

В отчётах `dast/reports/before` и `after` сохранены HTML, JSON, XML, ODT, XLSX, логи и код возврата ZAP. В `evidence` — HTTP-ответы, браузерные подтверждения, тесты и очистка. Конфигурация `zap-baseline.conf` сохранена из задания, скрипт её не подключает и не подавляет предупреждения. Образ ZAP закреплён digest; обновление дополнений отключено `-silent`.

Приложение доступно только по HTTP на `127.0.0.1:8080`. Учебные аккаунты: `admin/admin123`, `user/user123`; GET `/login` выдаёт CSRF-токен, вход без него возвращает 400. Валидный вход — 302 на `/profile`. Эти пароли предназначены только для локального стенда. Для TLS поддерживается `APP_HTTPS=1` (Secure/HSTS); сам TLS не настроен. `APP_SECRET_KEY` можно задать для постоянного ключа подписи; по умолчанию он случайный и меняется при перезапуске.

## Очистка

После проверок выполнены остановка и удаление контейнера/сети лабораторной, удаление её venv и Python-кэша; журнал — [evidence/cleanup.txt](evidence/cleanup.txt). Глобальный `docker system prune` не выполнялся, чтобы не удалять ресурсы других лабораторных. Docker-образы сохранены для повторения.
