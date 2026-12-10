# Study room booking service

A university study room booking backend written in Ballerina 2201.14.2. Students book rooms, check in, and get confirmation emails. Admins manage rooms and view usage reports. Live room changes stream over WebSockets.

## Architecture

```mermaid
flowchart LR
    Client["HTTP / WebSocket client"] -->|"REST :9090"| API["Ballerina HTTP service"]
    Client -->|"WS :9096"| WS["WebSocket /availability"]
    API -->|"LDAP bind (login once)"| LDAP["OpenLDAP :1389"]
    API -->|"bal persist"| MySQL["MySQL 8.4 :3306"]
    API -->|"Public holidays (24h cache)"| Nager["Nager.Date API"]
    API -->|"Async SMTP"| Mailpit["Mailpit :1025 / UI :8025"]
    Job["NoShowJob (every 5m)"] --> MySQL
    Job --> WS
    API --> WS
```

## Features

- **Room and booking API**: REST endpoints with request validation via `ballerina/constraint` and one `{"message": "..."}` error shape through a response error interceptor.
- **Persistent storage**: MySQL 8.4 through `bal persist`, with an in-process H2 database for tests.
- **LDAP login and JWT auth**: `POST /api/auth/token` checks credentials and group roles against OpenLDAP, then issues a 1-hour RSA-signed JWT. Protected routes verify the JWT locally without calling LDAP again.
- **Booking rules**: future start time, 08:00 to 22:00 UTC opening hours, 3-hour max length, no overlapping active bookings, max 2 upcoming bookings per student (unlimited for admins), owner-or-admin cancellation, and no bookings on public holidays.
- **External integrations**: Nager.Date public holiday lookup with timeout, retries, 24-hour in-memory cache, and fail-open fallback when the API is unreachable. Booking confirmations and cancellations send asynchronously to Mailpit.
- **Check-in and background sweep**: owners check in from 15 minutes before to 15 minutes after start time. A `ballerina/task` job runs every 5 minutes to mark missed bookings as `NO_SHOW` and free the room.
- **Parallel usage reports**: `GET /api/reports/usage` uses Ballerina workers to compute per-room hours and overall no-show rates at the same time.
- **Live updates**: WebSocket clients on `/availability` receive `BOOKED`, `CANCELLED`, and `NO_SHOW` events.

## Tech stack

### WSO2 / Ballerina ecosystem

- **Ballerina Swan Lake (`2201.14.2`)**: services, resource functions, `isolated` concurrency with `lock`, `workers`, `start` futures, `configurable` variables, `transaction` blocks, and query expressions.
- **Code to Cloud (`bal build --cloud=docker`)**: generates the Dockerfile and builds `local/study-room-booking:v1` from `Cloud.toml`.
- **`ballerina/http` and `ballerina/constraint`**: REST API, response error interceptor, request validation, and HTTP client with timeouts and retries.
- **`ballerina/auth` and `ballerina/jwt`**: OpenLDAP authentication and group authorization, RSA-signed JWT issuance, and local JWT verification.
- **`bal persist`, `ballerinax/persist.sql`, `ballerinax/mysql`, `ballerinax/java.jdbc`, and `ballerinax/h2.driver`**: generated typed database client for MySQL 8.4 in production and in-process H2 in tests.
- **`ballerina/websocket`**: live `/availability` broadcasts.
- **`ballerina/email`**: async SMTP confirmation and cancellation emails.
- **`ballerina/task`**: scheduled 5-minute no-show cleanup job.
- **`ballerina/time`, `ballerina/log`, `ballerina/observe`, `ballerina/otel`**: UTC time math, structured logs, and OpenTelemetry observability support.
- **`ballerina/test` (Testerina)**: unit, store, auth, API, and WebSocket tests with mocking and code coverage reports (62 tests, 81.7% line coverage on `study_room_booking`).

### Infrastructure

- **MySQL 8.4**: primary database for rooms and bookings.
- **OpenLDAP (`osixia/openldap`)**: user directory and `student`/`admin` groups.
- **Mailpit**: local SMTP server and web UI for catching outgoing emails.
- **Nager.Date API**: public holiday lookup.
- **Docker Compose**: starts the full stack with one command.

## Quick start with Docker

Prerequisites: Docker with Compose, OpenSSL, and Ballerina 2201.14.2.

1. Copy the environment file and set passwords:

```bash
cp .env.example .env
```

2. Generate the RSA key pair used to sign JWTs:

```bash
mkdir -p study-room-booking/resources
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout study-room-booking/resources/private.key \
  -out study-room-booking/resources/public.crt \
  -days 365 -subj "/CN=booking"
chmod 644 study-room-booking/resources/private.key
```

3. Build the Ballerina Docker image and start the full stack:

```bash
(cd study-room-booking && bal build --cloud=docker)
docker compose up -d
```

Services started by Compose:

| Service | Address | Purpose |
| --- | --- | --- |
| Booking API | `http://127.0.0.1:9090/api` | REST endpoints |
| Live updates | `ws://127.0.0.1:9096/availability` | WebSocket availability stream |
| Mailpit UI | `http://127.0.0.1:8025` | Catches all outgoing emails |
| MySQL 8.4 | `127.0.0.1:3306` | Rooms and bookings database |
| OpenLDAP | `127.0.0.1:1389` | Directory for users and groups |

## Running locally without the app container

Start only the supporting containers, copy `Config.example.toml` to `Config.toml`, fill in the passwords from `.env`, and run the package:

```bash
docker compose up -d mysql ldap mailpit
cp study-room-booking/Config.example.toml study-room-booking/Config.toml
cd study-room-booking && bal run
```

## Running tests

Stop any local `bal run` process first (the H2 test database locks `./test.mv.db`), then run:

```bash
cd study-room-booking
bal test --code-coverage
```

Tests run against an in-process H2 database with mocked LDAP and mocked holiday clients, so they need no Docker containers or internet access. The HTML coverage report is written to `study-room-booking/target/report/index.html`.

## Endpoints

| Method | Path | Access | Description |
| --- | --- | --- | --- |
| GET | `/api/health` | Anyone | Service and database health check |
| POST | `/api/auth/token` | LDAP user | Exchange Basic Auth for a 1-hour JWT |
| GET | `/api/rooms` | Anyone | List rooms (optional `?minCapacity=4`) |
| GET | `/api/rooms/{id}` | Anyone | Get one room |
| GET | `/api/rooms/{id}/availability?date=YYYY-MM-DD` | Anyone | Booked and free slots for a day |
| POST | `/api/rooms` | `admin` | Create a room |
| PUT | `/api/rooms/{id}` | `admin` | Update a room |
| DELETE | `/api/rooms/{id}` | `admin` | Delete a room with no upcoming bookings |
| POST | `/api/bookings` | `student`, `admin` | Book a room |
| GET | `/api/bookings/me` | `student`, `admin` | List your own bookings |
| GET | `/api/bookings` | `admin` | List all bookings |
| DELETE | `/api/bookings/{id}` | Owner or `admin` | Cancel a confirmed booking |
| POST | `/api/bookings/{id}/check-in` | Owner | Check in within 15 minutes of start |
| GET | `/api/reports/usage?from=YYYY-MM-DD&to=YYYY-MM-DD` | `admin` | Room hours and no-show rate |
| WS | `/availability` (port 9096) | Anyone | Live booking and cancellation events |

## Example commands

Bootstrap LDAP users from `ldap/bootstrap.ldif`:

- Student: `alice` / `alice@123`, `bob` / `bob@123`
- Admin: `admin1` / `admin1@123`
- No group (receives 403): `carol` / `carol@123`

Check health and list rooms:

```bash
curl http://127.0.0.1:9090/api/health
curl http://127.0.0.1:9090/api/rooms
```

Log in and save a JWT:

```bash
TOKEN=$(curl -s -X POST http://127.0.0.1:9090/api/auth/token -u alice:alice@123 | jq -r .token)
```

Create a booking, view your bookings, and cancel it:

```bash
curl -X POST http://127.0.0.1:9090/api/bookings \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"roomId": 1, "startTime": "2026-12-22T10:00:00Z", "endTime": "2026-12-22T11:00:00Z"}'

curl http://127.0.0.1:9090/api/bookings/me -H "Authorization: Bearer $TOKEN"
curl -X DELETE http://127.0.0.1:9090/api/bookings/1 -H "Authorization: Bearer $TOKEN"
```

Watch live availability updates in another terminal:

```bash
curl -N ws://127.0.0.1:9096/availability
```

Fetch the admin usage report:

```bash
ADMIN_TOKEN=$(curl -s -X POST http://127.0.0.1:9090/api/auth/token -u admin1:admin1@123 | jq -r .token)
curl "http://127.0.0.1:9090/api/reports/usage?from=2026-12-01&to=2026-12-31" \
  -H "Authorization: Bearer $ADMIN_TOKEN"
```

## Project layout

```text
study-room-booking/
├── compose.yml              MySQL, OpenLDAP, Mailpit, and the Ballerina app
├── db/sample-rooms.sql      Initial rooms loaded on first MySQL start
├── ldap/bootstrap.ldif      Test users and groups (both groupOfNames and posixGroup)
├── PLAN.md                  Original stage-by-stage plan
├── NOTES.md                 Engineering decisions and Ballerina lessons learned
└── study-room-booking/
    ├── main.bal             HTTP service and endpoints
    ├── auth.bal             LDAP login and JWT issue/verify helpers
    ├── store.bal            Database access with lock-guarded rule checks
    ├── rules.bal            Pure booking, check-in, no-show, and report rules
    ├── holidays.bal         Nager.Date client with 24-hour cache and fallback
    ├── email.bal            Async SMTP confirmations via Mailpit
    ├── jobs.bal             Periodic no-show sweep with ballerina/task
    ├── reports.bal          Parallel usage report builder using workers
    ├── ws.bal               WebSocket /availability service and hub
    ├── errors.bal           Uniform JSON error responses
    ├── types.bal            API record types and constraints
    ├── Cloud.toml           Docker image metadata for bal build --cloud=docker
    ├── persist/model.bal    bal persist schema
    └── tests/               Unit, store, auth, holiday, report, and WebSocket tests
```
