# Отчет по лабораторной работе №8

## DAST анализ безопасности веб-приложения с OWASP ZAP

| Параметр          | Значение                                                                      |
|-------------------|-------------------------------------------------------------------------------|
| Автор             | Valentin Igrevsky                                                             |
| Электронная почта | valentin.igrevsky@gmail.com                                                   |
| ОС                | Kali Linux                                                                    |
| Репозиторий       | [Valentin-Igrevsky/bashlab08](https://github.com/Valentin-Igrevsky/bashlab08) |
| Приложение        | Python / Flask, SQLite, Docker                                                |
| Дата проверок     | 18 декабря 2026 г. (UTC)                                                      |

### Задание 1: Развертывание и подготовка окружения для уязвимого приложения

**Подготовка виртуального окружения:**

```bash
$ cd ~/Desktop/AppSec/lab08
$ python3 -m venv venv
$ source venv/bin/activate
$ pip install -r requirements.txt
```

**Использованные компоненты:**

- Python 3.11.18 внутри Docker-контейнера;
- Flask 2.2.5, Werkzeug 2.2.3;
- itsdangerous 2.1.2, click 8.1.7;
- SQLite для хранения пользователей;
- odfpy 1.4.1 и openpyxl 3.1.2 для конвертации отчетов;
- Chromium и Playwright для браузерных проверок.

**Особенности окружения:** системный Python 3.14 несовместим с исходной версией Werkzeug. Приложение и регрессионные
тесты запускались в Docker с Python 3.11; виртуальное окружение хоста использовалось для конвертации отчетов и
Playwright. Исходные учебные версии Flask/Werkzeug сохранены, анализ CVE зависимостей в эту работу не входил.

---

### Задание 2: Запуск уязвимого приложения

**Запуск через Docker Compose:**

```bash
$ docker compose up -d --build
```

**Конфигурация стенда:**

- образ приложения собирается из `vulnerable-app/Dockerfile` на основе `python:3.11-slim`;
- контейнер - `lab08-vulnerable-app`;
- сеть - `lab08-net`;
- проброс порта - `127.0.0.1:8080:8080`;
- адрес приложения - `http://127.0.0.1:8080`.

---

### Задание 3: Проверка доступности приложения

**Команда:**

```bash
$ curl -i http://127.0.0.1:8080/
```

**Заголовки исходного приложения, сокращенно:**

```http
HTTP/1.1 200 OK
Server: Werkzeug/2.2.3 Python/3.11.18
Content-Type: text/html; charset=utf-8
Set-Cookie: session=guest-session-id; Path=/
```

**Результат:** главная страница возвращает HTTP 200 и содержит ссылки на `/echo`, `/search`, `/login`, `/profile`,
`/admin`, `/files/`. В `Server` раскрываются версии ПО; у cookie отсутствуют явно заданные `HttpOnly` и `SameSite`.

**Ответ главной страницы:**

```http
HTTP/1.1 200 OK
Set-Cookie: session=guest-session-id; Path=/

<h1>Vulnerable DAST Demo App</h1>
<p>Пример уязвимого приложения для лабораторной по DAST.</p>
<ul>
<li><a href="/echo?msg=Hello">Reflected XSS / echo</a></li>
<li><a href="/search?username=admin">SQL Injection / search</a></li>
<li><a href="/login">Небезопасный логин</a></li>
<li><a href="/profile">Профиль (зависит от cookie)</a></li>
<li><a href="/admin">«Админка» без нормальной авторизации</a></li>
<li><a href="/files/">Directory listing</a></li>
</ul>
```

---

### Задание 4: Ручное исследование уязвимостей

#### 4.1. Reflected XSS на `/echo`

**Payload:**

```html

<script>alert('XSS')</script>
```

**Результат до исправления:** HTTP 200, скрипт попадает в HTML без экранирования. Chromium выполнил его и показал диалог
`XSS`; событие записано в браузерный журнал.

**Причина и риск:** отраженный XSS (CWE-79) - пользовательский ввод интерпретируется как код страницы. Это позволяет
выполнять JavaScript в контексте приложения, читать доступные скриптам данные и совершать действия от имени
пользователя.

**Ответ с XSS:**

```http
HTTP/1.1 200 OK

<h2>Echo</h2>
<p>Сообщение: <script>alert('XSS')</script></p>
```

**Браузерный журнал, поле диалогов:**

```json
{
  "dialogs": [
    "XSS"
  ]
}
```

#### 4.2. SQL Injection на `/search`

**Проверенные значения `username`:**

```text
admin
admin' OR '1'='1
admin' AND '1'='2
```

**Результат до исправления:** обычный поиск возвращает одну запись admin; истинное условие - записи admin и user; ложное
условие - пустой результат. Все запросы возвращают HTTP 200.

**Причина и риск:** SQL Injection (CWE-89) возникает из-за конкатенации пользовательского ввода с SQL. Ввод изменяет
условие `WHERE` и позволяет получить записи, не соответствующие исходному поиску. Различие ответов на истинное и ложное
условия подтверждает boolean-based SQLi.

**Обычный поиск:**

```http
HTTP/1.1 200 OK

<li>3 – admin (admin)</li>
```

**Истинное условие:**

```http
HTTP/1.1 200 OK

<li>3 – admin (admin)</li>
<li>4 – user (user)</li>
```

**Ложное условие:**

```http
HTTP/1.1 200 OK

<p>Ничего не найдено</p>
```

#### 4.3. Небезопасный вход на `/login`

**Учебные учетные записи:** `admin/admin123` и `user/user123`.

**Результат до исправления:** корректный вход возвращает HTTP 200 и устанавливает cookies `user` и `role`. Пароли
хранятся в SQLite открытым текстом. SQL-запрос входа также собирается конкатенацией строк.

**Причина и риск:** открытое хранение паролей (CWE-256/CWE-522) раскрывает их при компрометации БД; SQLi позволяет
обойти проверку пароля. Простые учебные пароли подходят только для локального стенда.

**Вход admin:**

```http
HTTP/1.1 200 OK
Set-Cookie: user=admin; Path=/
Set-Cookie: role=admin; Path=/

<h2>Добро пожаловать, admin (admin)!</h2><a href='/'>На главную</a>
```

**Вход user:**

```http
HTTP/1.1 200 OK
Set-Cookie: user=user; Path=/
Set-Cookie: role=user; Path=/

<h2>Добро пожаловать, user (user)!</h2><a href='/'>На главную</a>
```

**Фрагмент исходного кода, полученного через файловый маршрут:**

```python
"INSERT INTO users (username, password, role) VALUES ('admin', 'admin123', 'admin')"
"INSERT INTO users (username, password, role) VALUES ('user', 'user123', 'user')"
```

#### 4.4. Подделка роли на `/profile`

**Проверка:** переданы cookies `user=user; role=admin`.

**Результат до исправления:** HTTP 200, профиль показывает имя user и роль admin.

**Причина и риск:** сервер доверяет неподписанным значениям cookies (CWE-565). Клиент самостоятельно задает отображаемую
личность и роль.

**Профиль с поддельной ролью:**

```http
HTTP/1.1 200 OK

<p>Имя: user</p>
<p>Роль: admin</p>
```

#### 4.5. Обход авторизации на `/admin`

**Результат до исправления:** без cookie сервер возвращает HTTP 403; с `role=admin` - HTTP 200 и административные
настройки.

**Причина и риск:** недостаточная проверка прав (CWE-862/CWE-863). Доступ зависит от значения, которое контролирует
клиент, поэтому аутентификация администратора не требуется.

**Без cookie:**

```http
HTTP/1.1 403 FORBIDDEN

<h2>Доступ запрещён: вы не admin</h2><p>Попробуйте изменить cookie 'role'.</p><a href='/'>Назад</a>
```

**С поддельной ролью:**

```http
HTTP/1.1 200 OK

<h2>Admin panel</h2>
<p>Секретные настройки приложения (демо).</p>
<ul>
<li>DEBUG: true</li>
<li>FEATURE_FLAG: experimental_mode</li>
</ul>
<a href="/">Назад</a>
```

#### 4.6. Directory listing и раскрытие файлов на `/files/`

**Результат до исправления:** `/files/` возвращает HTTP 200 со списком файлов; `/files/secret.txt` - HTTP 200 с
содержимым файла.

**Причина и риск:** открытый листинг каталога (CWE-548) и выдача конфиденциального файла без авторизации (CWE-200)
раскрывают внутренние материалы приложения.

**Листинг каталога:**

```http
HTTP/1.1 200 OK

<h2>Files under /files/</h2>
<ul><li><a href='/files/secret.txt'>secret.txt</a></li></ul>
<p>Пример directory listing без ограничений.</p>
<a href="/">Назад</a>
```

**Содержимое файла:**

```http
HTTP/1.1 200 OK

<pre>SECRET_TOKEN=123456
</pre>
```

**Особенность браузерных проверок:** Chromium управлялся Playwright. Cookies изменялись через API браузерного хранилища;
ручное редактирование в интерфейсе DevTools не выполнялось. Появление диалога XSS зафиксировано в JSON.

---

### Задание 5: Собственные примеры эксплуатации

| Пример                 | Payload / запрос                         | Результат до исправления                    | Причина и риск                                                                                 |
|------------------------|------------------------------------------|---------------------------------------------|------------------------------------------------------------------------------------------------|
| Другой XSS             | `<img src=x onerror=alert(8)>` в `msg`   | 200; тег с обработчиком присутствует в HTML | HTML-инъекция; выполнение именно этого payload в браузере отдельно не проверялось              |
| SSTI                   | `msg={{7*7}}`                            | 200; в сообщении отображается `49`          | CWE-1336: ввод становится исходным текстом Jinja-шаблона; подтверждена интерпретация выражения |
| Обход входа через SQLi | `username=admin' -- `, `password=wrong`  | 200; вход под admin, cookie `role=admin`    | SQL-комментарий исключает проверку пароля                                                      |
| Path traversal         | `/files/../app.py` с `curl --path-as-is` | 200; возвращается исходный код приложения   | CWE-22: выход из каталога files через `..`                                                     |

**Другой XSS:**

```http
HTTP/1.1 200 OK

<p>Сообщение: <img src=x onerror=alert(8)></p>
```

**SSTI:**

```http
HTTP/1.1 200 OK

<p>Сообщение: 49</p>
```

**SQLi входа:**

```http
HTTP/1.1 200 OK
Set-Cookie: user=admin; Path=/
Set-Cookie: role=admin; Path=/

<h2>Добро пожаловать, admin (admin)!</h2><a href='/'>На главную</a>
```

**Начало исходного кода, выданного через path traversal:**

```http
HTTP/1.1 200 OK

<pre>from flask import (
Flask,
request,
make_response,
render_template_string,
redirect,
url_for,
)
import sqlite3
import os
app = Flask(__name__)
DB_PATH = os.environ.get("APP_DB_PATH", "app.db")
```

**Примечание:** SSTI подтверждена вычислением выражения. Выполнение команд ОС через SSTI не проверялось.

---

### Задание 6: Воспроизведение эксплуатации через curl

**Команды для исходного уязвимого стенда:**

```bash
$ curl -i -G --data-urlencode "msg=<script>alert('XSS')</script>" \
  http://127.0.0.1:8080/echo
$ curl -i -G --data-urlencode "username=admin' OR '1'='1" \
  http://127.0.0.1:8080/search
$ curl -i -b 'role=admin' http://127.0.0.1:8080/admin
$ curl -i http://127.0.0.1:8080/files/secret.txt
$ curl -i --path-as-is http://127.0.0.1:8080/files/../app.py
```

**Результаты:** все перечисленные запросы до исправления возвращают HTTP 200. SQLi раскрывает дополнительную запись
пользователя, поддельный cookie открывает административные настройки, файловые запросы раскрывают секрет и исходный код.
Для XSS HTTP-ответ подтверждает неэкранированное отражение payload; исполнение JavaScript подтверждено отдельной
браузерной проверкой.

**Автоматизация ручных запросов:**

```bash
$ ./scripts/manual.sh before
```

**Сохраненный журнал HTTP-проверок до исправлений:**

```text
2026-12-18T04:41:28+00:00
curl http://127.0.0.1:8080/
HTTP/1.1 200 OK
curl -I http://127.0.0.1:8080/
HTTP/1.1 200 OK
curl -G --data-urlencode msg=Hello http://127.0.0.1:8080/echo
HTTP/1.1 200 OK
curl -G --data-urlencode msg=\<script\>alert\(\'XSS\'\)\</script\> http://127.0.0.1:8080/echo
HTTP/1.1 200 OK
curl -G --data-urlencode msg=\<img\ src=x\ onerror=alert\(8\)\> http://127.0.0.1:8080/echo
HTTP/1.1 200 OK
curl -G --data-urlencode msg=\{\{7\*7\}\} http://127.0.0.1:8080/echo
HTTP/1.1 200 OK
curl -G --data-urlencode username=admin http://127.0.0.1:8080/search
HTTP/1.1 200 OK
curl -G --data-urlencode username=admin\'\ OR\ \'1\'=\'1 http://127.0.0.1:8080/search
HTTP/1.1 200 OK
curl -G --data-urlencode username=admin\'\ AND\ \'1\'=\'2 http://127.0.0.1:8080/search
HTTP/1.1 200 OK
curl http://127.0.0.1:8080/login
HTTP/1.1 200 OK
curl --data username=admin\&password=admin123 http://127.0.0.1:8080/login
HTTP/1.1 200 OK
curl --data username=user\&password=user123 http://127.0.0.1:8080/login
HTTP/1.1 200 OK
curl --data-urlencode username=admin\'\ --\  --data-urlencode password=wrong http://127.0.0.1:8080/login
HTTP/1.1 200 OK
curl http://127.0.0.1:8080/profile
HTTP/1.1 200 OK
curl -b user=user\;\ role=admin http://127.0.0.1:8080/profile
HTTP/1.1 200 OK
curl http://127.0.0.1:8080/admin
HTTP/1.1 403 FORBIDDEN
curl -b role=admin http://127.0.0.1:8080/admin
HTTP/1.1 200 OK
curl http://127.0.0.1:8080/files/
HTTP/1.1 200 OK
curl http://127.0.0.1:8080/files/secret.txt
HTTP/1.1 200 OK
curl --path-as-is http://127.0.0.1:8080/files/../app.py
HTTP/1.1 200 OK
```

---

### Задание 7: Подготовка OWASP ZAP

**Использованный инструмент:** OWASP ZAP **2.17.1** в Docker.

**Образ, закрепленный по digest:**

```text
zaproxy/zap-stable@sha256:d0fa70b1d435b883ed66ab97f8b50a5406dc75e9fbaeef80a8884293c8f9437c
```

**Команды для получения того же образа при повторении:**

```bash
$ source dast/image.env
$ docker pull "$ZAP_IMAGE"
```

**Особенности:** использован уже загруженный образ из Docker Hub вместо GHCR. Оба итоговых прогона выполнены одним
образом. Первый запуск с обновлением дополнений затянулся и был остановлен; итоговые прогоны используют встроенные
правила с `-z "-silent"`, без обновления дополнений. GUI-клиент для работы не требовался.

**Метаданные исходного отчета ZAP:**

```json
{
  "@programName": "ZAP",
  "@version": "2.17.1",
  "@generated": "Fri, 18 Dec 2026 05:06:54"
}
```

---

### Задание 8: Настройка переменных окружения

**Настройки сканирования:**

```bash
$ source dast/image.env
$ export TARGET_URL=http://127.0.0.1:8080
```

**Выбор фазы:** `PHASE=before` до исправлений и `PHASE=after` после исправлений. Отчеты сохраняются раздельно в
`dast/reports/before/` и `dast/reports/after/`.

**Особенности скрипта:** образ загружается из `dast/image.env`; контейнер ZAP использует сеть хоста (`--network host`)
для доступа к локальному приложению. Запись отчетов выполняется от UID/GID текущего пользователя. Конфигурация
`zap-baseline.conf` скриптом не подключается, подавления предупреждений не применяются.

---

### Задание 9: Автоматическое сканирование DAST OWASP ZAP

**Запуск до исправлений:**

```bash
$ PHASE=before ./dast/zap_scan.sh
```

**Режим работы:** `zap-baseline.py` - обход spider и пассивный анализ ответов. Активные атакующие проверки и вход в
учетную запись для сканера не настраивались.

**Результаты до исправлений:**

- обнаружено **9 уникальных типов alert**, **27 экземпляров**;
- High - **0**, Medium - **2**, Low - **4**, Informational - **3**;
- итог лога: `FAIL-NEW: 0`, `WARN-NEW: 9`, `PASS: 53`;
- код возврата ZAP - **0**.

**Сформированные отчеты:** HTML, JSON, XML, ODT и XLSX. Ссылки приведены в сводной таблице в конце отчета.

ODT и XLSX сформированы `dast/convert_reports.py` из JSON ZAP; сохраняются риск, CWE, URL и параметр экземпляров.

**Примечание:** опция `-I` разрешает успешный код выхода при WARN, сохраняя предупреждения в отчетах. Счетчик `WARN-NEW`
в логе не равен уровню риска: он включает и информационные alert.

**Вывод ZAP до исправлений:**

```text
WARN-NEW: Cookie No HttpOnly Flag [10010] x 2
	http://127.0.0.1:8080 (200 OK)
	http://127.0.0.1:8080/ (200 OK)
WARN-NEW: Missing Anti-clickjacking Header [10020] x 5
	http://127.0.0.1:8080 (200 OK)
	http://127.0.0.1:8080/ (200 OK)
	http://127.0.0.1:8080/echo?msg=Hello (200 OK)
	http://127.0.0.1:8080/login (200 OK)
	http://127.0.0.1:8080/profile (200 OK)
WARN-NEW: X-Content-Type-Options Header Missing [10021] x 5
	http://127.0.0.1:8080 (200 OK)
	http://127.0.0.1:8080/ (200 OK)
	http://127.0.0.1:8080/echo?msg=Hello (200 OK)
	http://127.0.0.1:8080/login (200 OK)
	http://127.0.0.1:8080/profile (200 OK)
WARN-NEW: Information Disclosure - Sensitive Information in URL [10024] x 1
	http://127.0.0.1:8080/search?username=admin (200 OK)
WARN-NEW: Server Leaks Version Information via "Server" HTTP Response Header Field [10036] x 5
	http://127.0.0.1:8080 (200 OK)
	http://127.0.0.1:8080/echo?msg=Hello (200 OK)
	http://127.0.0.1:8080/login (200 OK)
	http://127.0.0.1:8080/robots.txt (404 Not Found)
	http://127.0.0.1:8080/sitemap.xml (404 Not Found)
WARN-NEW: Content Security Policy (CSP) Header Not Set [10038] x 4
	http://127.0.0.1:8080 (200 OK)
	http://127.0.0.1:8080/echo?msg=Hello (200 OK)
	http://127.0.0.1:8080/login (200 OK)
	http://127.0.0.1:8080/sitemap.xml (404 Not Found)
WARN-NEW: Cookie without SameSite Attribute [10054] x 2
	http://127.0.0.1:8080 (200 OK)
	http://127.0.0.1:8080/ (200 OK)
WARN-NEW: Authentication Request Identified [10111] x 1
	http://127.0.0.1:8080/login (200 OK)
WARN-NEW: Session Management Response Identified [10112] x 2
	http://127.0.0.1:8080 (200 OK)
	http://127.0.0.1:8080/ (200 OK)
FAIL-NEW: 0	FAIL-INPROG: 0	WARN-NEW: 9	WARN-INPROG: 0	INFO: 0	IGNORE: 0	PASS: 53
```

**Код возврата:**

```text
0
```

---

### Задание 10: Анализ отчетов ZAP и рисков ИБ

| Alert name / ID                                                                  | Risk          | CWE-ID           | URL                                                             | Параметр / заголовок                | Экземпляров |
|----------------------------------------------------------------------------------|---------------|------------------|-----------------------------------------------------------------|-------------------------------------|------------:|
| Content Security Policy (CSP) Header Not Set / 10038                             | Medium        | 693              | `/`, `/echo?msg=Hello`, `/login`, `/sitemap.xml`                | -                                   |           4 |
| Missing Anti-clickjacking Header / 10020                                         | Medium        | 1021             | `/`, `/echo?msg=Hello`, `/login`, `/profile`                    | `x-frame-options`                   |           5 |
| Cookie No HttpOnly Flag / 10010                                                  | Low           | 1004             | `/`                                                             | `session`                           |           2 |
| Cookie without SameSite Attribute / 10054                                        | Low           | 1275             | `/`                                                             | `session`                           |           2 |
| Server Leaks Version Information via "Server" HTTP Response Header Field / 10036 | Low           | 497              | `/`, `/echo?msg=Hello`, `/login`, `/robots.txt`, `/sitemap.xml` | `Server` (поле param в JSON пустое) |           5 |
| X-Content-Type-Options Header Missing / 10021                                    | Low           | 693              | `/`, `/echo?msg=Hello`, `/login`, `/profile`                    | `x-content-type-options`            |           5 |
| Authentication Request Identified / 10111                                        | Informational | Не указан (`-1`) | `/login`                                                        | `username`                          |           1 |
| Information Disclosure - Sensitive Information in URL / 10024                    | Informational | 598              | `/search?username=admin`                                        | `username`                          |           1 |
| Session Management Response Identified / 10112                                   | Informational | Не указан (`-1`) | `/`                                                             | `session`                           |           2 |

**Описание рисков и меры исправления:**

1. **Отсутствие CSP:** браузер не получает ограничения источников ресурсов и выполнения скриптов, что облегчает
   эксплуатацию XSS. Мера - строгая `Content-Security-Policy` без `unsafe-inline` и `unsafe-eval`, совместно с
   экранированием вывода.
2. **Отсутствие защиты от clickjacking:** страницу можно встроить во фрейм и побудить пользователя взаимодействовать с
   ней под чужим интерфейсом. Мера - `X-Frame-Options: DENY` и CSP `frame-ancestors 'none'`.
3. **Cookie без HttpOnly:** JavaScript может прочитать cookie, что при XSS облегчает кражу сессии. Мера - `HttpOnly` для
   сессионного cookie и устранение XSS.
4. **Cookie без SameSite:** сервер явно не ограничивает отправку cookie при межсайтовых запросах; поведение зависит от
   браузера. Мера - `SameSite=Lax` и отдельная CSRF-проверка изменяющих состояние запросов.
5. **Раскрытие версий в Server:** сведения о Werkzeug/Python облегчают разведку и подбор атак. Мера - убрать версии из
   заголовка; это не заменяет обновление компонентов.
6. **Отсутствие nosniff:** браузер может интерпретировать содержимое иначе, чем указанный MIME-тип. Мера -
   `X-Content-Type-Options: nosniff` и корректный `Content-Type`.
7. **Обнаружение формы входа:** достоверное информационное наблюдение, само по себе не уязвимость. Требуются безопасные
   SQL-запросы, хранение паролей, CSRF-проверка и управление сессией.
8. **Предполагаемые чувствительные данные в URL:** URL может попадать в журналы и историю. В данном поиске
   `username=admin` - публичное имя, секретные данные не выявлены; находка оценена как контекстное ложное срабатывание.
   Пароли и токены передавать в URL нельзя.
9. **Обнаружение сессии:** достоверное информационное наблюдение. Наличие session cookie не доказывает уязвимость;
   следует проверять подпись, срок действия и флаги cookie.

---

### Задание 11: Сравнение ручных и автоматических находок

**ZAP обнаружил автоматически:** отсутствие CSP, anti-clickjacking, HttpOnly, SameSite, nosniff и раскрытие версий
сервера. Эти предупреждения подтверждаются HTTP-ответами исходного приложения.

**Найдены вручную, но не обнаружены baseline:** XSS, SQLi поиска и входа, SSTI, подделка роли, обход авторизации,
открытая выдача файлов и path traversal. Baseline не выполняет соответствующие активные атаки и не проверяет
бизнес-логику прав. Правило Directory Browsing также не сработало, хотя ручной запрос подтвердил листинг. Статус PASS
конкретной эвристики не доказывает отсутствие ошибки.

**Ложное срабатывание:** `Information Disclosure - Sensitive Information in URL` для публичного имени в поиске. Эта
оценка относится к контексту данного приложения. `Authentication Request Identified` и
`Session Management Response Identified` - корректные информационные наблюдения, а не ложные срабатывания.

**Вывод по сравнению:** High = 0 в исходном baseline не противоречит подтвержденным вручную SQLi/XSS и обходу
авторизации. Результаты автоматического сканирования оцениваются вместе с воспроизведением атак.

---

### Задание 12: Проверка HTTP-заголовков безопасности

**Команда:**

```bash
$ curl -sI http://127.0.0.1:8080/
```

**До исправлений:** отсутствуют `Content-Security-Policy`, `X-Frame-Options`, `X-Content-Type-Options`. Нет ограничений
источников контента, встраивания во фрейм и MIME sniffing. Cookie `session=guest-session-id` не имеет HttpOnly/SameSite
и не обеспечивает проверенную аутентификацию.

**После исправлений, сокращенно:**

```http
HTTP/1.1 200 OK
Server: LabServer
Content-Security-Policy: default-src 'none'; script-src 'none'; style-src 'none'; img-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'
X-Frame-Options: DENY
X-Content-Type-Options: nosniff
Referrer-Policy: no-referrer
Permissions-Policy: camera=(), microphone=(), geolocation=()
Cross-Origin-Opener-Policy: same-origin
Cross-Origin-Resource-Policy: same-origin
Cache-Control: no-store
```

**Дополнительно:** заголовки добавляются и к ошибкам. Сессионный cookie создается при обращении к `/login`, имеет
`HttpOnly` и `SameSite=Lax`; главная страница после исправлений не устанавливает фиктивную гостевую сессию.

**Ограничение HTTP-стенда:** `Secure` отключен, HSTS не выставляется, поскольку приложение доступно по HTTP на loopback.
Для HTTPS предусмотрен `APP_HTTPS=1`, включающий Secure/HSTS; TLS в данной работе не разворачивался. SameSite и HttpOnly
не заменяют CSRF-проверку и защиту от XSS.

**Заголовки до исправлений:**

```http
HTTP/1.1 200 OK
Server: Werkzeug/2.2.3 Python/3.11.18
Date: Fri, 18 Dec 2026 04:41:28 GMT
Content-Type: text/html; charset=utf-8
Content-Length: 625
Set-Cookie: session=guest-session-id; Path=/
Connection: close
```

**Cookie, выданный формой входа после исправлений:**

```http
HTTP/1.1 200 OK
Set-Cookie: session=eyJjc3JmX3Rva2VuIjoibXJuMzZ5QkRvaXNSeVhudHd1U1ZzeFZxSEVFVDNVWFdfOFlOZ2ljQ3VOdyJ9.ayS_mA.RglZKY9uPum3ZAslEuXQlwFcS1I; HttpOnly; Path=/; SameSite=Lax
```

---

### Задание 13: Исправление уязвимостей в app.py

**Изменения в `vulnerable-app/app.py`:**

1. **XSS и SSTI:** пользовательский ввод передается как переменная фиксированного Jinja-шаблона с autoescape и не
   становится исходным текстом шаблона.
2. **SQLi:** запросы поиска и входа параметризованы через плейсхолдеры `?`; SQL-запросы и ошибки БД не выводятся
   пользователю.
3. **Хранение паролей:** применены `generate_password_hash()` и `check_password_hash()` из Werkzeug.
4. **Аутентификация и авторизация:** неподписанные cookies `user`/`role` игнорируются. Подписанная Flask-сессия содержит
   `uid`, роль читается из БД при запросе. Доступ к `/admin` требует реальной роли admin.
5. **Управление сессией:** старая сессия очищается при успешном входе; срок действия - 30 минут. Ключ подписи берется из
   `APP_SECRET_KEY` или генерируется случайно при запуске.
6. **CSRF:** POST `/login` требует токен, полученный через GET формы; сравнение выполняется с `hmac.compare_digest()`.
7. **Файловые маршруты:** публичный доступ к `/files/` и `/files/<path>` закрыт с HTTP 403, что устраняет листинг,
   выдачу секрета и traversal через эти маршруты.
8. **Заголовки и debug:** добавлены защитные заголовки, скрыты версии сервера, debug отключен.

**Примеры исправленного кода:**

```python
return render_template_string(
    "<h2>Echo</h2><p>Сообщение: {{ msg }}</p><a href='/'>Назад</a>",
    msg=request.args.get("msg", ""),
)

rows = conn.execute(
    "SELECT id, username, role FROM users WHERE username = ?",
    (request.args.get("username", ""),),
).fetchall()
```

**Ограничения:** Flask-сессия подписана, но не зашифрована; пароли и секреты в нее не помещаются. Случайный ключ
инвалидирует сессии при перезапуске; для нескольких процессов требуется общий секретный `APP_SECRET_KEY`. Учебная БД
пересоздается при старте. Сохраняются известные учебные пароли, отсутствует ограничение попыток входа, используется
встроенный HTTP-сервер.

---

### Задание 14: Повторное сканирование и проверка исправлений

**Повторные проверки:**

```bash
$ PHASE=after ./dast/zap_scan.sh
$ ./scripts/manual.sh after
$ venv/bin/python scripts/browser.py after
$ docker run --rm --network none -v "$PWD:/work:ro" -w /work \
  lab08-vulnerable-app python scripts/test_security.py
```

**Сравнение ZAP по уникальным типам alert:**

| Уровень риска         | До исправлений | После исправлений |
|-----------------------|---------------:|------------------:|
| High                  |              0 |                 0 |
| Medium                |              2 |                 0 |
| Low                   |              4 |                 0 |
| Informational         |              3 |                 3 |
| **Всего типов**       |          **9** |             **3** |
| **Всего экземпляров** |         **27** |             **3** |

**Итог повторного baseline:** `FAIL-NEW: 0`, `WARN-NEW: 3`, `PASS: 59`; код возврата - **0**. High/Medium после
исправлений - **0/0**. Остались только информационные alert:

- Authentication Request Identified: `/login`, параметр `username`, CWE не указан;
- Information Disclosure - Sensitive Information in URL: `/search?username=admin`, параметр `username`, CWE-598;
- Session Management Response Identified: `/login`, cookie `session`, CWE не указан.

**Повторение ручных сценариев:**

| Проверка                       | До                         | После                                       |
|--------------------------------|----------------------------|---------------------------------------------|
| XSS                            | 200; диалог XSS в Chromium | 200; вывод экранирован, диалогов нет        |
| SSTI `{{7*7}}`                 | 200; результат `49`        | 200; буквальная строка `{{7*7}}`            |
| SQLi поиска                    | 200; записи admin и user   | 200; ничего не найдено                      |
| SQLi входа                     | 200; вход под admin        | 401 при валидном CSRF; затем `/admin` - 403 |
| Подделка роли в профиле        | 200; user/admin            | 200; guest/guest                            |
| `/admin` с `role=admin`        | 200                        | 403                                         |
| Листинг, secret.txt, traversal | 200; выдача данных         | 403 для всех трех запросов                  |
| Корректный вход admin          | 200                        | 302 на `/profile`; `/admin` - 200           |
| Корректный вход user           | 200                        | 302 на `/profile`; `/admin` - 403           |

После исправления POST входа без CSRF возвращает 400. SQLi входа дополнительно проверена с **валидным CSRF-токеном**,
чтобы отказ CSRF не скрывал результат проверки SQL. HTTP 200 для безопасно обработанных `/echo` и `/search` является
корректным поведением.

**Регрессионные тесты:** пройдены все **9** проверок: аутентификация/роли, CSRF/флаги cookie, безопасный echo, запрет
раскрытия файлов, поддельные cookies, заголовки ошибок, SQLi входа с валидным CSRF, хеширование паролей, SQLi поиска.

```text
test_authentication_and_roles (__main__.SecurityTests.test_authentication_and_roles) ... ok
test_csrf_and_cookie_flags (__main__.SecurityTests.test_csrf_and_cookie_flags) ... ok
test_echo_is_data (__main__.SecurityTests.test_echo_is_data) ... ok
test_file_disclosure (__main__.SecurityTests.test_file_disclosure) ... ok
test_forged_cookies (__main__.SecurityTests.test_forged_cookies) ... ok
test_headers_on_errors (__main__.SecurityTests.test_headers_on_errors) ... ok
test_login_sqli_with_valid_csrf (__main__.SecurityTests.test_login_sqli_with_valid_csrf) ... ok
test_password_hashes (__main__.SecurityTests.test_password_hashes) ... ok
test_sqli_search (__main__.SecurityTests.test_sqli_search) ... ok

----------------------------------------------------------------------
Ran 9 tests in 0.892s

OK
```

**Вывод ZAP после исправлений:**

```text
WARN-NEW: Information Disclosure - Sensitive Information in URL [10024] x 1
	http://127.0.0.1:8080/search?username=admin (200 OK)
WARN-NEW: Authentication Request Identified [10111] x 1
	http://127.0.0.1:8080/login (401 Unauthorized)
WARN-NEW: Session Management Response Identified [10112] x 1
	http://127.0.0.1:8080/login (200 OK)
FAIL-NEW: 0	FAIL-INPROG: 0	WARN-NEW: 3	WARN-INPROG: 0	INFO: 0	IGNORE: 0	PASS: 59
```

**Сохраненный журнал HTTP-проверок после исправлений:**

```text
2026-12-18T05:07:36+00:00
curl http://127.0.0.1:8080/
HTTP/1.1 200 OK
curl -I http://127.0.0.1:8080/
HTTP/1.1 200 OK
curl -G --data-urlencode msg=Hello http://127.0.0.1:8080/echo
HTTP/1.1 200 OK
curl -G --data-urlencode msg=\<script\>alert\(\'XSS\'\)\</script\> http://127.0.0.1:8080/echo
HTTP/1.1 200 OK
curl -G --data-urlencode msg=\<img\ src=x\ onerror=alert\(8\)\> http://127.0.0.1:8080/echo
HTTP/1.1 200 OK
curl -G --data-urlencode msg=\{\{7\*7\}\} http://127.0.0.1:8080/echo
HTTP/1.1 200 OK
curl -G --data-urlencode username=admin http://127.0.0.1:8080/search
HTTP/1.1 200 OK
curl -G --data-urlencode username=admin\'\ OR\ \'1\'=\'1 http://127.0.0.1:8080/search
HTTP/1.1 200 OK
curl -G --data-urlencode username=admin\'\ AND\ \'1\'=\'2 http://127.0.0.1:8080/search
HTTP/1.1 200 OK
curl http://127.0.0.1:8080/login
HTTP/1.1 200 OK
curl --data username=admin\&password=admin123 http://127.0.0.1:8080/login
HTTP/1.1 400 BAD REQUEST
curl --data username=user\&password=user123 http://127.0.0.1:8080/login
HTTP/1.1 400 BAD REQUEST
curl --data-urlencode username=admin\'\ --\  --data-urlencode password=wrong http://127.0.0.1:8080/login
HTTP/1.1 400 BAD REQUEST
curl http://127.0.0.1:8080/profile
HTTP/1.1 200 OK
curl -b user=user\;\ role=admin http://127.0.0.1:8080/profile
HTTP/1.1 200 OK
curl http://127.0.0.1:8080/admin
HTTP/1.1 403 FORBIDDEN
curl -b role=admin http://127.0.0.1:8080/admin
HTTP/1.1 403 FORBIDDEN
curl http://127.0.0.1:8080/files/
HTTP/1.1 403 FORBIDDEN
curl http://127.0.0.1:8080/files/secret.txt
HTTP/1.1 403 FORBIDDEN
curl --path-as-is http://127.0.0.1:8080/files/../app.py
HTTP/1.1 403 FORBIDDEN
curl -b /tmp/tmp.QiO8GOBmDB -c /tmp/tmp.QiO8GOBmDB --data-urlencode csrf_token=noBDmBTY5aYZclqtfdTSKNiGmN39IbmwY5mD-30PIuc --data-urlencode username=admin --data-urlencode password=admin123 http://127.0.0.1:8080/login
HTTP/1.1 302 FOUND
curl -b /tmp/tmp.QiO8GOBmDB http://127.0.0.1:8080/admin
HTTP/1.1 200 OK
curl -b /tmp/tmp.QiO8GOBmDB -c /tmp/tmp.QiO8GOBmDB --data-urlencode csrf_token=K4IndTurCvY8oilCT-6mvY39Jdm2WAAPsy2aVVqhdiQ --data-urlencode username=user --data-urlencode password=user123 http://127.0.0.1:8080/login
HTTP/1.1 302 FOUND
curl -b /tmp/tmp.QiO8GOBmDB http://127.0.0.1:8080/admin
HTTP/1.1 403 FORBIDDEN
curl -b /tmp/tmp.QiO8GOBmDB -c /tmp/tmp.QiO8GOBmDB --data-urlencode csrf_token=JBwDC1mfyZzvd4hesmHhL8E6SPYq-R11_om4A26G2Ww --data-urlencode username=admin\'\ --\  --data-urlencode password=wrong http://127.0.0.1:8080/login
HTTP/1.1 401 UNAUTHORIZED
curl -b /tmp/tmp.QiO8GOBmDB http://127.0.0.1:8080/admin
HTTP/1.1 403 FORBIDDEN
```

**Браузерный журнал после исправлений, основные поля:**

```json
{
  "dialogs": [],
  "admin_before_cookie": "Forbidden\n\nYou don't have the permission to access the requested resource. It is either read-protected or not readable by the server.",
  "admin_after_cookie": "Forbidden\n\nYou don't have the permission to access the requested resource. It is either read-protected or not readable by the server.",
  "profile_after_cookie": "Профиль пользователя\n\nИмя: guest\n\nРоль: guest"
}
```

**HTTP-ответы после исправлений:**

```http
HTTP/1.1 200 OK

<h2>Echo</h2><p>Сообщение: &lt;script&gt;alert(&#39;XSS&#39;)&lt;/script&gt;</p><a href='/'>Назад</a>
```

```http
HTTP/1.1 401 UNAUTHORIZED

<h2>Неверные учетные данные</h2>
```

**Сводка счетчиков из JSON:**

```json
{
  "before": {
    "types": 9,
    "instances": 27,
    "by_risk": {
      "High": 0,
      "Medium": 2,
      "Low": 4,
      "Informational": 3
    }
  },
  "after": {
    "types": 3,
    "instances": 3,
    "by_risk": {
      "High": 0,
      "Medium": 0,
      "Low": 0,
      "Informational": 3
    }
  }
}
```

**Отчеты после исправлений:** HTML, JSON, XML, ODT и XLSX; ссылки приведены в сводной таблице.

---

### Задание 17: Очистка окружения

**Выполненная остановка стенда:**

```bash
$ docker compose down
```

**По сохраненному журналу очистки:**

- контейнер `lab08-vulnerable-app` остановлен и удален;
- сеть `lab08-net` удалена;
- удалены виртуальное окружение `lab08/venv` и каталоги Python `__pycache__` лабораторной;
- отчеты, доказательства, исходный код и Docker-образы сохранены для проверки и повторения;
- глобальный `docker system prune` не выполнялся, чтобы не затронуть ресурсы других лабораторных.

**Журнал очистки:**

```text
2026-12-18 UTC
Executed from lab08: docker compose down
Container lab08-vulnerable-app stopped and removed.
Network lab08-net removed.
Removed only lab08/venv and Python __pycache__ directories of lab08.
Kept reports, evidence, source code and Docker images.
Global docker system prune was not run: resources from other labs are outside this cleanup scope.
```

---

## Сводная таблица файлов

| До исправлений / общий файл                                                | После исправлений                                                                        | Содержимое                      |
|----------------------------------------------------------------------------|------------------------------------------------------------------------------------------|---------------------------------|
| [dast/reports/before/exit-code.txt](dast/reports/before/exit-code.txt)     | [dast/reports/after/exit-code.txt](dast/reports/after/exit-code.txt)                     | Код возврата ZAP                |
| [dast/reports/before/scan.log](dast/reports/before/scan.log)               | [dast/reports/after/scan.log](dast/reports/after/scan.log)                               | Журнал ZAP                      |
| [dast/reports/before/zap-report.html](dast/reports/before/zap-report.html) | [dast/reports/after/zap-report.html](dast/reports/after/zap-report.html)                 | Отчет ZAP: HTML                 |
| [dast/reports/before/zap-report.json](dast/reports/before/zap-report.json) | [dast/reports/after/zap-report.json](dast/reports/after/zap-report.json)                 | Отчет ZAP: JSON                 |
| [dast/reports/before/zap-report.odt](dast/reports/before/zap-report.odt)   | [dast/reports/after/zap-report.odt](dast/reports/after/zap-report.odt)                   | Отчет ZAP: ODT                  |
| [dast/reports/before/zap-report.xlsx](dast/reports/before/zap-report.xlsx) | [dast/reports/after/zap-report.xlsx](dast/reports/after/zap-report.xlsx)                 | Отчет ZAP: XLSX                 |
| [dast/reports/before/zap-report.xml](dast/reports/before/zap-report.xml)   | [dast/reports/after/zap-report.xml](dast/reports/after/zap-report.xml)                   | Отчет ZAP: XML                  |
| [dast/reports/before/zap.yaml](dast/reports/before/zap.yaml)               | [dast/reports/after/zap.yaml](dast/reports/after/zap.yaml)                               | План ZAP                        |
| -                                                                          | [evidence/after/admin-as-admin.http](evidence/after/admin-as-admin.http)                 | Админка: admin                  |
| -                                                                          | [evidence/after/admin-as-sqli.http](evidence/after/admin-as-sqli.http)                   | Админка после SQLi              |
| -                                                                          | [evidence/after/admin-as-user.http](evidence/after/admin-as-user.http)                   | Админка: user                   |
| [evidence/before/admin-denied.http](evidence/before/admin-denied.http)     | [evidence/after/admin-denied.http](evidence/after/admin-denied.http)                     | Админка без cookie              |
| [evidence/before/admin-forged.http](evidence/before/admin-forged.http)     | [evidence/after/admin-forged.http](evidence/after/admin-forged.http)                     | Админка с поддельной ролью      |
| [evidence/before/browser.json](evidence/before/browser.json)               | [evidence/after/browser.json](evidence/after/browser.json)                               | Браузерные проверки             |
| [evidence/before/echo-normal.http](evidence/before/echo-normal.http)       | [evidence/after/echo-normal.http](evidence/after/echo-normal.http)                       | Обычный echo                    |
| [evidence/before/files.http](evidence/before/files.http)                   | [evidence/after/files.http](evidence/after/files.http)                                   | Листинг каталога                |
| [evidence/before/headers.http](evidence/before/headers.http)               | [evidence/after/headers.http](evidence/after/headers.http)                               | HTTP-заголовки                  |
| [evidence/before/index.http](evidence/before/index.http)                   | [evidence/after/index.http](evidence/after/index.http)                                   | Главная страница                |
| -                                                                          | [evidence/after/login-admin-valid-csrf.http](evidence/after/login-admin-valid-csrf.http) | Вход admin с CSRF               |
| [evidence/before/login-admin.http](evidence/before/login-admin.http)       | [evidence/after/login-admin.http](evidence/after/login-admin.http)                       | Вход admin; после - без CSRF    |
| [evidence/before/login-form.http](evidence/before/login-form.http)         | [evidence/after/login-form.http](evidence/after/login-form.http)                         | Форма входа                     |
| -                                                                          | [evidence/after/login-sqli-valid-csrf.http](evidence/after/login-sqli-valid-csrf.http)   | SQLi входа с CSRF               |
| [evidence/before/login-sqli.http](evidence/before/login-sqli.http)         | [evidence/after/login-sqli.http](evidence/after/login-sqli.http)                         | SQLi входа; после - без CSRF    |
| -                                                                          | [evidence/after/login-user-valid-csrf.http](evidence/after/login-user-valid-csrf.http)   | Вход user с CSRF                |
| [evidence/before/login-user.http](evidence/before/login-user.http)         | [evidence/after/login-user.http](evidence/after/login-user.http)                         | Вход user; после - без CSRF     |
| [evidence/before/manual.log](evidence/before/manual.log)                   | [evidence/after/manual.log](evidence/after/manual.log)                                   | Журнал curl                     |
| [evidence/before/profile-forged.http](evidence/before/profile-forged.http) | [evidence/after/profile-forged.http](evidence/after/profile-forged.http)                 | Подделка роли в профиле         |
| [evidence/before/profile.http](evidence/before/profile.http)               | [evidence/after/profile.http](evidence/after/profile.http)                               | Гостевой профиль                |
| [evidence/before/search-normal.http](evidence/before/search-normal.http)   | [evidence/after/search-normal.http](evidence/after/search-normal.http)                   | Обычный поиск                   |
| [evidence/before/secret.http](evidence/before/secret.http)                 | [evidence/after/secret.http](evidence/after/secret.http)                                 | Запрос secret.txt               |
| [evidence/before/sqli-false.http](evidence/before/sqli-false.http)         | [evidence/after/sqli-false.http](evidence/after/sqli-false.http)                         | SQLi: ложь                      |
| [evidence/before/sqli.http](evidence/before/sqli.http)                     | [evidence/after/sqli.http](evidence/after/sqli.http)                                     | SQLi: истина                    |
| [evidence/before/ssti.http](evidence/before/ssti.http)                     | [evidence/after/ssti.http](evidence/after/ssti.http)                                     | SSTI                            |
| [evidence/before/traversal.http](evidence/before/traversal.http)           | [evidence/after/traversal.http](evidence/after/traversal.http)                           | Path traversal                  |
| [evidence/before/xss-own.http](evidence/before/xss-own.http)               | [evidence/after/xss-own.http](evidence/after/xss-own.http)                               | Другой XSS                      |
| [evidence/before/xss.http](evidence/before/xss.http)                       | [evidence/after/xss.http](evidence/after/xss.http)                                       | XSS                             |
| [evidence/cleanup.txt](evidence/cleanup.txt)                               | -                                                                                        | Журнал очистки                  |
| [evidence/repository.json](evidence/repository.json)                       | -                                                                                        | Исходные сведения о репозитории |
| [evidence/security-tests.txt](evidence/security-tests.txt)                 | -                                                                                        | Вывод 9 тестов                  |
| [evidence/summary.json](evidence/summary.json)                             | -                                                                                        | Счетчики до/после               |
| [ASSIGNMENT.md](ASSIGNMENT.md)                                             | -                                                                                        | Задание                         |
| [dast/convert_reports.py](dast/convert_reports.py)                         | -                                                                                        | Конвертер ODT/XLSX              |
| [vulnerable-app/app.py](vulnerable-app/app.py)                             | -                                                                                        | Исправленный код                |
| [dast/image.env](dast/image.env)                                           | -                                                                                        | Образ ZAP                       |
| [scripts/manual.sh](scripts/manual.sh)                                     | -                                                                                        | HTTP-проверки                   |
| [scripts/browser.py](scripts/browser.py)                                   | -                                                                                        | Проверки Chromium               |
| [scripts/test_security.py](scripts/test_security.py)                       | -                                                                                        | Регрессионные тесты             |
| [scripts/report.py](scripts/report.py)                                     | -                                                                                        | Обновление счетчиков            |
