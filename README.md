# OpenHAB Automated Deployment (Docker Compose Stack)

Автоматизоване розгортання екосистеми розумного будинку на базі **OpenHAB 4**, **InfluxDB 2**, **Grafana**, **Eclipse Mosquitto (MQTT)** та **Nginx** з використанням Docker Compose, persistent volumes, health checks, DNS service discovery та скриптів резервного копіювання/відновлення.

---

## 1. Архітектура рішення

```text
                        ┌─────────────────────────────┐
                        │      Client / Browser       │
                        └──────────────┬──────────────┘
                                       │ HTTP (80 / 8080 / 3000)
                                       ▼
                        ┌─────────────────────────────┐
                        │     Nginx Reverse Proxy     │
                        │        (nginx_proxy)        │
                        └──────┬───────────────┬──────┘
                               │               │
         ┌─────────────────────┘               └─────────────────────┐
         ▼ (openhab:8080)                                            ▼ (grafana:3000)
┌─────────────────────┐      DNS: openhab_net (bridge)      ┌─────────────────────┐
│      OpenHAB 4      │◄───────────────────────────────────►│       Grafana       │
│     (openhab)       │                                     │      (grafana)      │
└──────┬───────┬──────┘                                     └──────────┬──────────┘
       │       │                                                       │
       │       └───────────────────────┐                               │
       ▼ (mosquitto:1883)              ▼ (influxdb:8086)               ▼ (influxdb:8086)
┌─────────────────────┐         ┌─────────────────────────────────────────────────┐
│  Eclipse Mosquitto  │         │                   InfluxDB 2.7                  │
│     (mosquitto)     │         │                   (influxdb)                    │
└─────────────────────┘         └─────────────────────────────────────────────────┘
       │                                 │                             │
       ▼                                 ▼                             ▼
[mosquitto_data/log]             [influxdb_data/config]         [grafana_data]
                                 [openhab_conf/userdata/addons]
```

### Основні компоненти та мережева взаємодія
* **OpenHAB (`openhab`)** — ядро автоматизації та керування пристроями (`8080` HTTP / `8443` HTTPS)
* **Eclipse Mosquitto (`mosquitto`)** — MQTT-брокер для передачі повідомлень і телеметрії (`1883` MQTT / `9001` WebSockets)
* **InfluxDB (`influxdb`)** — база часових рядів для зберігання метрик та історії даних (`8086`)
* **Grafana (`grafana`)** — візуалізація даних та підключення джерел метрик (`3000`)
* **Nginx (`nginx_proxy`)** — reverse proxy для проксування запитів до OpenHAB і Grafana (`80`)
* **Мережа `openhab_net`** — користувацька bridge-мережа Docker із вбудованим DNS, завдяки чому сервіси звертаються один до одного за іменами (`influxdb`, `mosquitto`, `openhab`, `grafana`)

---

## 2. Структура проєкту

```text
openhab-deployment-automation/
├── docker-compose.yml          # Опис сервісів, volumes, мережі openhab_net та healthchecks
├── .env.example                # Шаблон змінних оточення
├── mosquitto/
│   └── config/
│       └── mosquitto.conf      # Конфігурація MQTT-брокера
├── nginx/
│   └── default.conf            # Конфігурація reverse proxy
├── scripts/
│   ├── backup.sh               # Скрипт резервного копіювання volumes/БД та ротації архівів
│   └── restore.sh              # Скрипт відновлення даних з архіву
├── backups/                    # Каталог для архівів резервних копій (.tar.gz)
├── docs/                       # Скриншоти перевірки роботи стеку
└── README.md                   # Документація проєкту
```

---

## 3. Швидкий старт (Quick Start)

### Попередні вимоги
* Docker Engine та Docker Compose (`docker compose`)
* Git і Bash / Git Bash (для запуску `.sh` скриптів)

### Крок 1. Підготовка оточення
```bash
git clone <URL_вашого_репозиторію>
cd openhab-deployment-automation
cp .env.example .env
```

### Крок 2. Перевірка конфігурації та запуск стеку
```bash
docker compose config
docker compose up -d
docker compose ps
```

![Статус контейонерів у Docker Compose](docs/docker-compose-ps.png)

### Крок 3. Перевірка веб-інтерфейсів та підключення Grafana до InfluxDB
* **OpenHAB:** `http://localhost:8080` (або `http://localhost/` через Nginx)
* **InfluxDB:** `http://localhost:8086` (бакет `openhab_data`, організація `smart_home`)
* **Grafana:** `http://localhost:3000` (підключення до джерела даних `http://influxdb:8086`)

![Бакет openhab_data в InfluxDB](docs/influxdb-buckets.png)

![Налаштування OpenHAB](docs/openhab-settings.png)

![Головна сторінка Grafana](docs/grafana-home.png)

![Підключене джерело даних InfluxDB у Grafana](docs/grafana-datasources.png)

---

## 4. Резервне копіювання та відновлення (Backup / Restore)

### Ручний запуск бекапу
Скрипт `scripts/backup.sh` зберігає дані томів і бази в архів у каталозі `backups/` та видаляє застарілі архіви згідно з `BACKUP_RETENTION_DAYS` (за замовчуванням 7 днів):
```bash
chmod +x scripts/backup.sh scripts/restore.sh
./scripts/backup.sh
```

### Автоматичний запуск за розкладом (Cron)
Приклад задачі щоденного запуску о `03:00`:
```cron
0 3 * * * /full/path/to/openhab-deployment-automation/scripts/backup.sh >> /var/log/openhab_backup.log 2>&1
```

### Відновлення з резервної копії
```bash
./scripts/restore.sh backups/openhab_stack_YYYYMMDD_HHMMSS.tar.gz
```
Скрипт зупиняє цільові сервіси, відновлює дані у volumes та запускає стек назад.

---

## 5. Усунення несправностей (Troubleshooting)

1. **Контейнер `openhab` довго залишається у статусі `starting`:**
   * Під час першого запуску OpenHAB ініціалізує оточення й може запускатися до хвилини. Перевірте логи:
     ```bash
     docker compose logs -f openhab
     ```
2. **Помилка `Unauthorized` під час підключення Grafana до InfluxDB:**
   * Переконайтеся, що використовується URL `http://influxdb:8086` у межах мережі `openhab_net`, обрано режим `Flux` і вказано коректні `Organization`, `Token` та `Default Bucket`.
3. **Проблеми з переведенням рядків (`CRLF`) під час запуску `.sh` у Windows:**
   * Приведіть закінчення рядків до формату `LF`:
     ```bash
     sed -i 's/\r$//' scripts/backup.sh scripts/restore.sh
     ```
4. **Конфлікт портів на хості:**
   * Змініть значення портів у файлі `.env` та виконайте `docker compose up -d`.

---

## 6. Декларація використання ШІ

* **Назва інструменту ШІ:** Gemini.
* **Мета використання:** ІІ використовувався для перевірки та часткового виправлення коду, конфігураційних файлів і структури документації під час виконання практичної роботи.
* **Текстовий запит (промпт):** `"Проверь фрагмент docker-compose.yml для сервиса grafana и исправь URL подключения к influxdb, чтобы контейнеры обращались друг к другу по имени сервиса в сети Docker."`
* **Фрагменти, що увійшли до роботи:** Виправлений фрагмент конфігурації підключення до `influxdb` та окремі уточнення в конфігурації/скриптах:
  ```yaml
  environment:
    GF_SECURITY_ADMIN_USER: ${GRAFANA_ADMIN_USER:-admin}
    GF_SECURITY_ADMIN_PASSWORD: ${GRAFANA_ADMIN_PASSWORD:-GrafanaSecretPass123!}
    INFLUXDB_URL: "http://influxdb:8086"
  ```
* **Власне доопрацювання:** Самостійно запущено та перевірено стек через командний рядок (`docker compose ps`), перевірено роботу OpenHAB, InfluxDB та Grafana, зроблено скріншоти в каталозі `docs/` і підготовлено репозиторій до здачі.
