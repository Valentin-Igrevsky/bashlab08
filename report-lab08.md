# Лабораторная работа 8 — DAST: OWASP ZAP

Автор: Валентин Игревский. Дата выполнения: 18 декабря 2026 г. (UTC).

Репозиторий: https://github.com/Valentin-Igrevsky/bashlab08

## Стенд и порядок работы

Цель — локальное Flask-приложение в Docker, доступное только через `127.0.0.1:8080`. Внешние сайты не сканировались. Исходное задание сохранено в [ASSIGNMENT.md](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/ASSIGNMENT.md).

Приложение: Python 3.11.18, Flask 2.2.5, Werkzeug 2.2.3, SQLite. Эти исходные учебные зависимости не обновлялись; лабораторная проверяет ошибки кода, а не полноту устранения CVE зависимостей. Системный Python 3.14 несовместим с исходным Werkzeug, поэтому регрессионные проверки выполнялись внутри контейнера Python 3.11. Виртуальное окружение хоста использовалось для конвертации отчётов и Playwright.

OWASP ZAP 2.17.1: `zaproxy/zap-stable@sha256:d0fa70b1d435b883ed66ab97f8b50a5406dc75e9fbaeef80a8884293c8f9437c`. Использован уже загруженный образ из Docker Hub вместо GHCR. Оба прогона используют один digest и `-z "-silent"`: обновление дополнений при первом запуске затянулось, этот запуск остановлен; итоговые прогоны используют встроенные правила без обновления. Конфигурация исключений не подключалась, предупреждения не подавлялись. Опция -I разрешает успешный код выхода при WARN, не удаляя предупреждения из отчётов.

Коммиты: `18c0af0` — исходный стенд; `869da0f` — ручные доказательства и baseline до исправлений; `227b7c9` — исправления и регрессионные проверки.

## Ручное исследование (пункты 1–6)

Полные команды и ответы: [evidence/before/manual.log](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/before/manual.log), [evidence/after/manual.log](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/after/manual.log). Браузер Chromium управлялся Playwright; cookies менялись через API браузерного хранилища, эквивалентного редактированию через DevTools. [Результаты до](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/before/browser.json) и [после](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/after/browser.json).

| Проверка | До исправлений | После исправлений | Причина и риск |
|---|---|---|---|
| `/echo?msg=<script>alert('XSS')</script>` | 200; браузер показал диалог XSS | 200; текст экранирован, диалогов нет | Reflected XSS (CWE-79): HTML и скрипт попадают в ответ без экранирования; выполнение кода в браузере пользователя. |
| Собственный XSS: `<img src=x onerror=alert(8)>` | 200; тег с обработчиком присутствует в HTML | 200; тег экранирован | Другой контекст HTML-инъекции; HTTP-подтверждение, отдельно выполнение этого payload в браузере не проверялось. |
| Собственный SSTI: `msg={{7*7}}` | 200; сообщение равно 49 | 200; возвращается буквальная строка `{{7*7}}` | CWE-1336: ввод становится исходным текстом Jinja-шаблона. Подтверждено вычисление выражения; выполнение команд ОС не проверялось. |
| `/search?username=admin` | 200; одна строка admin | 200; одна строка admin | Контрольный запрос поиска. |
| `/search`, `username=admin' OR '1'='1` | 200; строки admin и user | 200; ничего не найдено | SQLi (CWE-89): конкатенация ввода меняет WHERE и раскрывает другие строки. |
| `/search`, `username=admin' AND '1'='2` | 200; нет строк | 200; нет строк | Контроль boolean-based SQLi: противоположное условие меняет ответ исходного приложения. |
| `/login` admin/admin123 и user/user123 | 200; выставлены user/role cookie; пароли в БД открытым текстом | С корректным CSRF: 302 на профиль; пароли в БД хешированы | CWE-256/CWE-522: открытое хранение паролей; учебные простые пароли сохранены только для демонстрации. |
| Собственная SQLi входа: `username=admin' -- `, пароль wrong | 200; вход под admin, cookie role=admin | С корректным CSRF: 401; `/admin` затем 403 | SQL-комментарий исключает проверку пароля. |
| `/profile` с `user=user; role=admin` | 200; роль admin | 200; guest/guest | CWE-565: доверие неподписанным cookie. |
| `/admin` без cookie / с `role=admin` | 403 / 200 | 403 / 403 | CWE-862/CWE-863: авторизация зависит от значения, контролируемого клиентом. |
| `/files/`, `/files/secret.txt` | 200; листинг и содержимое секрета | 403 / 403 | CWE-548/CWE-200: раскрытие файлов без авторизации. |
| Собственный traversal: `/files/../app.py` с `curl --path-as-is` | 200; полный исходный app.py | 403 | CWE-22: os.path.join не удерживает путь внутри каталога files. |

До исправлений SQLi возвращала данные другого пользователя, поддельный cookie открывал административные настройки, `/files/secret.txt` раскрывал секрет, traversal — исходный код; все эти запросы возвращали HTTP 200. XSS и SSTI тоже возвращали 200, но их признак — интерпретация ввода, а не код статуса. HTTP 200 после исправления `/echo` и `/search` допустим: опасный ввод обрабатывается как данные.

Скриншоты: [XSS до](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/before/browser-xss.png), [после](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/after/browser-xss.png), [подделка роли до](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/before/browser-admin-forged.png), [после](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/after/browser-admin-forged.png). Событие alert зафиксировано в browser.json; скриншот сделан после закрытия диалога.

## Находки ZAP (пункты 7–11)

Это baseline: spider и пассивные проверки ответов, без активных атак и без настроенного входа. Числа ниже считают уникальные типы alert, а не URL. `riskdesc` содержит Risk и Confidence в скобках; High в скобках не означает высокий риск.

| Risk | До | После |
|---|---:|---:|
| High | 0 | 0 |
| Medium | 2 | 0 |
| Low | 4 | 0 |
| Informational | 3 | 3 |

### Детали всех типов alert

URL приведены относительно `http://127.0.0.1:8080`; полный перечень экземпляров сохранён также в JSON, ODT и XLSX.

#### Content Security Policy (CSP) Header Not Set (10038)

Risk: **Medium (High)**. CWE: **693**. Экземпляров: 4.

| URL | Параметр/заголовок |
|---|---|
| `/` | `—` |
| `/echo?msg=Hello` | `—` |
| `/login` | `—` |
| `/sitemap.xml` | `—` |

Нет CSP: браузер не ограничивает источники скриптов и встраивание страницы.

Мера / решение: Строгая CSP без unsafe-inline/unsafe-eval; frame-ancestors 'none'.

#### Missing Anti-clickjacking Header (10020)

Risk: **Medium (Medium)**. CWE: **1021**. Экземпляров: 5.

| URL | Параметр/заголовок |
|---|---|
| `/` | `x-frame-options` |
| `/` | `x-frame-options` |
| `/echo?msg=Hello` | `x-frame-options` |
| `/login` | `x-frame-options` |
| `/profile` | `x-frame-options` |

Нет ограничения встраивания в iframe: возможен clickjacking.

Мера / решение: X-Frame-Options: DENY и CSP frame-ancestors 'none'.

#### Cookie No HttpOnly Flag (10010)

Risk: **Low (Medium)**. CWE: **1004**. Экземпляров: 2.

| URL | Параметр/заголовок |
|---|---|
| `/` | `session` |
| `/` | `session` |

JavaScript может прочитать cookie; XSS облегчает кражу сессии.

Мера / решение: Сессионный cookie с HttpOnly; устранить XSS.

#### Cookie without SameSite Attribute (10054)

Risk: **Low (Medium)**. CWE: **1275**. Экземпляров: 2.

| URL | Параметр/заголовок |
|---|---|
| `/` | `session` |
| `/` | `session` |

Атрибут SameSite явно не задан; межсайтовые запросы могут переносить cookie в зависимости от браузера.

Мера / решение: SameSite=Lax и отдельная CSRF-проверка POST.

#### Server Leaks Version Information via "Server" HTTP Response Header Field (10036)

Risk: **Low (High)**. CWE: **497**. Экземпляров: 5.

| URL | Параметр/заголовок |
|---|---|
| `/` | `—` |
| `/echo?msg=Hello` | `—` |
| `/login` | `—` |
| `/robots.txt` | `—` |
| `/sitemap.xml` | `—` |

Версии Werkzeug/Python раскрываются в Server и облегчают сбор сведений.

Мера / решение: Обработчик HTTP возвращает Server: LabServer; это не заменяет обновление зависимостей.

#### X-Content-Type-Options Header Missing (10021)

Risk: **Low (Medium)**. CWE: **693**. Экземпляров: 5.

| URL | Параметр/заголовок |
|---|---|
| `/` | `x-content-type-options` |
| `/` | `x-content-type-options` |
| `/echo?msg=Hello` | `x-content-type-options` |
| `/login` | `x-content-type-options` |
| `/profile` | `x-content-type-options` |

Без nosniff браузер может интерпретировать содержимое иначе, чем указанный MIME-тип.

Мера / решение: X-Content-Type-Options: nosniff.

#### Authentication Request Identified (10111)

Risk: **Informational (High)**. CWE: **не указан ZAP**. Экземпляров: 1.

| URL | Параметр/заголовок |
|---|---|
| `/login` | `username` |

Обнаружена форма входа. Это информационная классификация, сама по себе не уязвимость.

Мера / решение: Оставить форму; защищать пароль, SQL, CSRF и сессию.

#### Information Disclosure - Sensitive Information in URL (10024)

Risk: **Informational (Medium)**. CWE: **598**. Экземпляров: 1.

| URL | Параметр/заголовок |
|---|---|
| `/search?username=admin` | `username` |

Эвристика сработала на username в URL поиска. В этом учебном справочнике admin — публичное имя, не секрет; утечка конфиденциальных данных не подтверждена.

Мера / решение: Контекстный false positive для данного поиска. Пароли и токены никогда не передавать в URL.

#### Session Management Response Identified (10112)

Risk: **Informational (Medium)**. CWE: **не указан ZAP**. Экземпляров: 2.

| URL | Параметр/заголовок |
|---|---|
| `/` | `session` |
| `/` | `session` |

Обнаружен session cookie. Наличие механизма сессий не доказывает уязвимость.

Мера / решение: Сохранить сессии с подписью, сроком действия и флагами cookie.

### Сравнение с ручными находками

ZAP подтвердил отсутствие CSP, защиты от clickjacking, HttpOnly, SameSite, nosniff и утечку версий. Он не обнаружил XSS, SQLi, SSTI, подделку роли и traversal: baseline не выполняет соответствующие активные атаки и не моделирует бизнес-правила авторизации. Directory Browsing также не сработал, хотя ручной запрос подтвердил листинг: PASS конкретного правила означает отсутствие срабатывания его эвристики, а не отсутствие ошибки.

Контекстный false positive: Sensitive Information in URL для публичного username в поиске; секретов в этом параметре не обнаружено. Authentication Request Identified и Session Management Response Identified — достоверные информационные наблюдения, их не следует считать ни эксплуатируемыми уязвимостями, ни ложными срабатываниями. Остальные перечисленные предупреждения подтверждаются HTTP-ответами.

## Заголовки и исправления (пункты 12–14)

До исправлений отсутствовали CSP, X-Frame-Options и X-Content-Type-Options: не было ограничения загрузки/выполнения контента, встраивания во фрейм и MIME sniffing. Cookie session=guest-session-id не имел HttpOnly/SameSite и не обеспечивал аутентификацию. Браузер может применять Lax по умолчанию, но это не означает, что исходный сервер выставлял SameSite.

После исправлений CSP запрещает скрипты, inline-код и встраивание; установлены DENY, nosniff, no-referrer, Permissions-Policy, COOP/CORP и Cache-Control: no-store. Заголовки применяются и к ошибкам. [Заголовки до](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/before/headers.http) / [после](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/after/headers.http).

Ключевые изменения в [vulnerable-app/app.py](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/vulnerable-app/app.py): фиксированный Jinja-шаблон с autoescape закрывает XSS/SSTI; параметризованные SQLite-запросы закрывают SQLi; SQL и ошибки БД больше не выводятся. Пароли хешируются Werkzeug. Неподписанные user/role cookies игнорируются: подписанная Flask-сессия хранит uid, роль каждый раз читается из БД. Ключ подписи генерируется случайно при старте или берётся из APP_SECRET_KEY, сессия живёт 30 минут. Успешный вход очищает старую сессию. POST /login требует CSRF-токен. Публичные файловые маршруты закрыты (403), debug отключён, Server больше не содержит версий.

Flask-сессия подписана, но не зашифрована; пароли/секреты в неё не помещаются. APP_SECRET_KEY нужен постоянный и секретный для нескольких процессов; случайный ключ этого однопроцессного стенда инвалидирует cookie при перезапуске. База учебного стенда пересоздаётся при старте. Это демонстрационное приложение: остаются известные учебные пароли, нет ограничения попыток входа, используется встроенный HTTP-сервер.

Стенд работает по HTTP на loopback: Secure отключён, HSTS не выставляется. Для HTTPS предусмотрен APP_HTTPS=1, включающий Secure и HSTS; TLS в этой лабораторной не разворачивался. SameSite и HttpOnly не заменяют CSRF-проверку и защиту от XSS.

После исправлений повторены curl и браузерные проверки. SQLi входа проверена с **валидным CSRF-токеном** (401), чтобы отказ 400 из-за CSRF не скрывал ошибку SQL. Легитимный admin получает 200 на /admin; user и поддельная роль — 403. [9 регрессионных тестов: OK](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/security-tests.txt).

После повторного baseline остаются следующие типы alert:

- Authentication Request Identified — Informational (High), CWE -1; URL: `http://127.0.0.1:8080/login`.
- Information Disclosure - Sensitive Information in URL — Informational (Medium), CWE 598; URL: `http://127.0.0.1:8080/search?username=admin`.
- Session Management Response Identified — Informational (Medium), CWE -1; URL: `http://127.0.0.1:8080/login`.

Отсутствие High/Medium в baseline оценивается вместе с ручными проверками и регрессионными тестами; оно не доказывает отсутствие всех уязвимостей.

## Артефакты и воспроизведение

Все пять форматов сформированы отдельно до и после. ODT/XLSX конвертируются из реального JSON, сохраняют риск, CWE, URL и параметр для каждого экземпляра. Подавления alert в конфигурации не применяются.

- before: [HTML](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/before/zap-report.html), [JSON](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/before/zap-report.json), [XML](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/before/zap-report.xml), [ODT](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/before/zap-report.odt), [XLSX](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/before/zap-report.xlsx); [лог](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/before/scan.log).
- after: [HTML](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/after/zap-report.html), [JSON](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/after/zap-report.json), [XML](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/after/zap-report.xml), [ODT](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/after/zap-report.odt), [XLSX](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/after/zap-report.xlsx); [лог](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/dast/reports/after/scan.log).

Инструкции повторения и состояние сдачи: [README.md](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/README.md). В репозитории есть отдельные коммиты исходного состояния, доказательств до исправлений и исправлений. Отчёт подготовлен для Gist. Очистка стенда фиксируется в [evidence/cleanup.txt](https://github.com/Valentin-Igrevsky/bashlab08/blob/master/evidence/cleanup.txt).

## Краткие ответы по теме

- DAST проверяет запущенный сервис по HTTP, SAST анализирует исходный код, SCA — зависимости. Эти методы дополняют друг друга.
- Пассивный baseline анализирует наблюдаемый трафик; active scan отправляет атакующие payload и может менять данные. В этой работе автоматический прогон был пассивным, эксплуатации выполнены вручную.
- Авторизация должна опираться на проверенную сервером личность и права; клиентские role cookies доказательством прав не являются.
- Исправление подтверждается повторением исходного payload и контрольным успешным сценарием. Один только нулевой счётчик сканера недостаточен.
