# Room Booking Service: Project Plan

A backend service for a university. Students book study rooms; admins manage the rooms.
Built in Ballerina to learn the language by using the parts it was designed for:
web services, databases, logins, calling other services, and background jobs.

> **Backend service** = a program with no screens. Other programs (a website, a phone app, or you with `curl`)
> send it requests over the web and get data back as JSON.

> **Checked on 2026-11-21 with Ballerina 2201.14.2.** Every stage's key code was compiled and run in throwaway
> packages in `../scratch/plan-check/`: the web service, MySQL, LDAP logins, JWT, the holidays API, email, the
> background job, workers, WebSockets, a test with a fake client, and the Docker image.
> Surprises found along the way are marked **Checked:** below.

---

## 1. Goals

1. Learn Ballerina by building something real, not toy examples.
2. Use the `auth` library from the user's side, with the same LDAP login you fixed in
   [PR #1629](https://github.com/ballerina-platform/module-ballerina-auth/pull/1629).
   This directly helps the [mission](../MISSION.md): "describe, step by step, what happens when a user logs in
   through the LDAP provider."
3. End with a project you can show and explain in an internship interview.

**Not goals:** a website or app screen, deploying to the cloud, or handling thousands of users.

---

## 2. What the finished service does

### Who uses it

| Role | Can do |
| --- | --- |
| Anyone (not logged in) | See rooms and when they are free |
| `student` | Book a room, see and cancel their own bookings, check in |
| `admin` | Everything a student can, plus add, edit and remove rooms, and see all bookings |

Roles come from LDAP groups, the same way your tests give `alice` the `staff` group.

### Booking rules

These rules are where most of the real code (and the real learning) lives.

1. A booking must start in the future, and end after it starts.
2. A booking is at most **3 hours** long, and only between **08:00 and 22:00**.
3. Two bookings for the same room can't overlap. Cancelled bookings don't count.
4. A student can have at most **2** upcoming bookings at once. Admins have no limit.
5. Only the person who made a booking, or an admin, can cancel it.
6. You must **check in** within 15 minutes of the start time, or the booking is marked "no show" and the room is freed (stage 5).
7. No bookings on public holidays (stage 4).

> **Overlap check** (rule 3): two time ranges overlap when `newStart < existingEnd` **and** `existingStart < newEnd`.
> Draw it on paper with a few examples before you code it; it's a classic place for off-by-one bugs.

### Data

```
Room                          Booking
-----                         -------
id         (number)           id         (number)
name       ("Library L2-04")  roomId     (which room)
building   ("Main Library")   username   (who booked; from the login)
capacity   (6)                startTime  (date and time)
hasScreen  (true/false)       endTime    (date and time)
                              status     (CONFIRMED, CHECKED_IN, CANCELLED, NO_SHOW)
                              createdAt  (date and time)
```

One room has many bookings. Each booking belongs to one room.

### Endpoints

An **endpoint** is one web address plus one action (GET = read, POST = create, PUT = replace, DELETE = remove).

| Action | Address | Who | Stage |
| --- | --- | --- | --- |
| GET | `/api/rooms` (optional `?minCapacity=4`) | anyone | 1 |
| GET | `/api/rooms/{id}` | anyone | 1 |
| GET | `/api/rooms/{id}/availability?date=2026-12-01` | anyone | 1 |
| POST | `/api/rooms` | admin | 1 (open), 3 (locked) |
| PUT | `/api/rooms/{id}` | admin | 1 (open), 3 (locked) |
| DELETE | `/api/rooms/{id}` | admin | 1 (open), 3 (locked) |
| POST | `/api/bookings` | student, admin | 1 |
| GET | `/api/bookings/me` | student, admin | 3 |
| GET | `/api/bookings` | admin | 3 |
| DELETE | `/api/bookings/{id}` (cancels it) | owner, admin | 1 |
| POST | `/api/bookings/{id}/check-in` | owner | 5 |
| POST | `/api/auth/token` | anyone with a password | 3b |
| WebSocket | `/availability` (live updates) | anyone | 6 |

Before stage 3, take the username from a request header such as `X-User: alice` so you can test without logins.
Stage 3 replaces that with the real login.

---

## 3. Folder layout

```
study-room-booking/
├── PLAN.md                  this file
├── compose.yml              starts LDAP, MySQL and Mailpit in Docker
├── .env                     database password for compose.yml (keep out of git; copy .env.example)
├── db/sample-rooms.sql      rooms added the first time MySQL starts
├── ldap/bootstrap.ldif      test users and groups
└── study-room-booking/      the Ballerina package (made by `bal new study_room_booking`)
    ├── Ballerina.toml       package name, version, dependencies
    ├── Config.toml          passwords and settings (keep out of git)
    ├── main.bal             the HTTP service and its endpoints
    ├── types.bal            record types: Room, Booking, request bodies
    ├── rules.bal            booking rules, as plain functions
    ├── auth.bal             LDAP settings and the login checks (stage 3)
    ├── store.bal            reads and writes rooms and bookings; rule checks and writes share one lock
    ├── errors.bal           turns errors into HTTP responses with one body shape
    ├── persist/model.bal    database model (stage 2)
    ├── generated/db/        database code Ballerina writes for you on every build (stage 2; don't edit by hand)
    ├── resources/           key pair that signs login tokens (stage 3b; keep out of git)
    └── tests/               tests (`bal test`); tests/resources/ has a test-only key pair
```

Keep the **booking rules** in plain functions (`rules.bal`), apart from the endpoints. Then you can test the rules
directly, without starting a web server.

---

## 4. Stages

Each stage ends with something that works. Commit to git at the end of every stage.

### Stage 0: Setup (half a day)

**Do:**
- Ballerina **2201.14.2 is already installed** in `~/.local/share/ballerina/`, with `bal` linked into `~/.local/bin`.
  Run `bal version` to see it. Later, `bal dist update` gets newer versions.
  (The auth repo builds through Gradle, which downloads its own copy, so you never needed `bal` before.)
- Install the **Ballerina** extension in VS Code. It gives you error checks, autocomplete and a "Try it" button for services.
- `git init` in `study-room-booking/`, then `bal new study_room_booking`.
- Run `bal run` inside `study-room-booking/` and see "Hello, World!".
- Read **"Language basics"** and the first few **Ballerina by Example** pages on ballerina.io:
  values and types, records, maps, arrays, error handling.

**Done when:** `bal run` works and your first commit is in git.

### Stage 1: Web service with data in memory (3 to 5 days)

**Do:**
- Write the `Room` and `Booking` record types in `types.bal`, plus `NewRoom` and `NewBooking` for request bodies.
- Keep data in **tables**: `table<Room> key(id) rooms = table [];`. A table is like a list that can also look things up by a key.
- Write a `service /api on new http:Listener(9090)` with one `resource function` per endpoint (all stage-1 rows above).
- Add rules 1 to 5 in `rules.bal`.
- Return proper status codes: `http:NotFound` (404), `http:Conflict` (409, for overlaps), `http:BadRequest` (400),
  `http:Created` (201). Use one error body shape everywhere, for example `{"message": "Room 3 is already booked at that time"}`.
- Use the `ballerina/constraint` module to check request bodies, for example `capacity` must be between 1 and 50.
- Add a few rooms at start-up so there's something to look at.

**Ballerina you'll learn:** services and resource functions; path and query parameters; records and how they turn
into JSON automatically; tables; query expressions (`from ... where ... select ...`, like SQL inside the language);
the `ballerina/time` module; error values and `check`; `isolated` and `lock`.

> **`isolated` and `lock`:** Ballerina runs requests at the same time. If two requests change the `bookings` table at
> once, data can get corrupted. The compiler makes you wrap shared data in `lock { ... }` blocks so only one request
> changes it at a time. Expect compiler errors about this at first; they are teaching you something real.
> Rule 3 (no overlaps) must check **and** add the booking inside the **same** `lock`, or two people can book the same slot.

**Checked:** these came up when testing this stage:
- **One shared variable per `lock`.** If `rooms`, `bookings` and a booking counter are three separate module
  variables, one `lock` block can't touch two of them. Keep data that changes together in one place. For example,
  get the next booking ID from the table itself with `bookings.nextKey()` (it starts at 0) instead of a separate counter.
- **Returning a query from inside a `lock`** fails to compile. Save the result in a variable first, then `return result.clone();`.
- **`time:Utc` looks bad in JSON:** it comes out as `[1796119200, 0]`. Keep times as text (like `"2026-12-01T10:00:00Z"`)
  in the records you send and receive, and convert with `time:utcFromString` / `time:utcToString` inside your code.
- **`check` on bad input gives a 500** (server error), but a badly written date is the caller's fault, so it should be 400.
  Check the result yourself: `if t is error { return <http:BadRequest>{body: {message: "..."}}; }`.
- A `post` resource that returns a record answers with **201 Created** automatically.

**Try it:**
```bash
curl localhost:9090/api/rooms
curl -X POST localhost:9090/api/bookings -H 'X-User: alice' -H 'Content-Type: application/json' \
  -d '{"roomId": 1, "startTime": "2026-12-01T10:00:00Z", "endTime": "2026-12-01T12:00:00Z"}'
```

**Done when:** every stage-1 endpoint works with `curl`, and each booking rule gives a clear error when broken.

### Stage 2: Save data in a database (3 to 4 days)

**Do:**
- Add MySQL to `compose.yml` and start it with `docker compose up -d`.
- Run `bal persist add --datastore mysql --module db --test-datastore h2`.
  (Named `db`, not `store`, because `store` is already the name of the object in `store.bal`.) This makes `persist/model.bal`.
  The `h2` part lets tests use a small database that runs inside the test itself, so tests don't need MySQL.
- Describe `Room` and `Booking` in `model.bal`, with the one-to-many link between them.
  Mark IDs with `@sql:Generated` (from `ballerinax/persist.sql`) so the database numbers them for you.
  Ballerina **generates** the database code (a "client") from this model when you build.
- **Checked: the tables are not created for you.** The build writes `generated/db/script.sql`, and you must run it.
  The easy way is to mount it into the MySQL container at `/docker-entrypoint-initdb.d/script.sql` in `compose.yml`,
  and MySQL runs it the first time it starts.
- The database settings go in `Config.toml` under `[study_room_booking.db]` (`host`, `port`, `user`, `password`, `database`).
- Expect dozens of "undocumented field" warnings from the generated code. They're harmless.
- **Checked: times come back shifted by this computer's time zone** (+05:30 here). MySQL stores them correctly, but
  reading them back treats them as local time. Fix: `serverTimezone = "UTC"` under
  `[study_room_booking.db.connectionOptions]` in `Config.toml`. For H2 in tests, add `;TIME ZONE=UTC` to its address.
- **Checked: raw SQL in `whereClause` breaks the H2 tests.** H2 turns an unquoted `username` into `USERNAME`, while the
  generated tables use exact-case names. Filtering with a Ballerina `where` after reading works on both databases.
- **Checked: stop the service before `bal test`.** The generated `persist_test_init.bal` opens the H2 file `./test`
  whenever the program starts, even in the real service. While a service started from the package folder runs,
  `bal test` fails with "Database may be already in use".
- Replace the in-memory tables with calls to the generated client.
- Move passwords and addresses into `configurable` variables, with values in `Config.toml`.
  Add `Config.toml` to `.gitignore`, and commit a `Config.example.toml` without real passwords.

**Ballerina you'll learn:** `bal persist`; streams (results that arrive one at a time); `configurable` variables;
how a package uses another module (`db`); `transaction` blocks; swapping in a test database with `test:mock`.

> **Watch out:** the overlap rule is now a race between two requests talking to the database, not just a `lock` in
> memory. The simple fix for this project is to keep a `lock` around "check, then insert". Make a note of why the
> real-world answer is a database transaction; that's a good interview talking point.

**Done when:** you can stop and restart the service and bookings are still there.

### Stage 3: Logins and permissions with LDAP (4 to 6 days)

This stage connects straight to your `auth` fix.

**Do:**
- Add OpenLDAP to `compose.yml`. Copy the setup from
  `module-ballerina-auth/ballerina/tests/resources/openldap/compose.yml`.
  **Checked:** it's on port **1389** here, so it doesn't clash with the auth repo's test LDAP on 389. The service
  logs in to LDAP as a read-only account (`LDAP_READONLY_USER` in the image), not as the LDAP admin.
- Write `ldap/bootstrap.ldif` with users (`alice`, `bob`, `admin1`) and groups `student` and `admin`.
  Use the auth repo's `bootstrap.ldif` as your example. (Also added: `carol`, who is in no group, and the
  `*` and `bob\` users below.)
- Lock endpoints with `@http:ServiceConfig { auth: [...] }` and `@http:ResourceConfig { auth: [...] }`,
  using `ldapUserStoreConfig` and `scopes`. Copy the settings from `getLdapUserStoreConfig()` in the auth tests,
  and see `module-ballerina-auth/examples/order-management-service/api_gateway/api_gateway.bal` for a full service.
- Keep the LDAP settings in one `final http:LdapUserStoreConfig ldapConfig = {...};` and reuse it in every annotation.
  The password can come from a `configurable` variable.
- **Checked: creating the handler connects to LDAP straight away.** So tests would need a running LDAP.
  Create it in a small function (`initLdapHandler()`) and replace that function in tests with
  `test:mock(http:ListenerLdapUserStoreBasicAuthHandler)`, the same way `initDbClient()` is replaced.
- **Checked: logins refused by an annotation reach the error interceptor with an empty message.** Their type is
  an internal one, so `err is http:ListenerAuthnError` is false. Check `err is http:ListenerAuthError` and the status code.
- **Checked:** a `->` call can't be part of a bigger expression (`if handler->authorize(...) is ...` won't compile).
  Put its result in a variable first.
- For `/bookings/me` and "only the owner can cancel", you need **who** is logged in.
  Use the **imperative approach**: create an `http:ListenerLdapUserStoreBasicAuthHandler` and call it yourself:
  `handler->authenticate(authorizationHeader)` gives you `auth:UserDetails` (username and scopes) or `http:Unauthorized`,
  and `handler->authorize(user, "admin")` gives `http:Forbidden` if the user lacks that role.
  Note the `->`: this handler talks to the network, so it's called like a remote client.
  See `examples/banking-accounts-service/api_gateway.bal` for the same idea with a file user store.
- Remove the temporary `X-User` header.

**Understand it (mission work):**
- Follow one login from the `Authorization` header down to `GetGroups.java`. Write down each step in your own words.
- Add users named `*` and `bob\` to your LDAP and log in as them. Compare the **released** auth version with
  **your fixed** version. You'll see your bug, and your fix, from the outside.
  - **Checked:** the fixed version is already built and saved on this machine (auth `2.14.2` in
    `~/.ballerina/repositories/local/`). To rebuild it after changes, run this in the auth repo on your fix branch,
    with JDK 21 and the `packageUser`/`packagePAT` variables set:
    `./gradlew clean build -x test -PpublishToLocalCentral=true --no-scan`
  - Switch your project to it by adding this to `Ballerina.toml`, and delete the block to go back to the released version:
    ```toml
    [[dependency]]
    org = "ballerina"
    name = "auth"
    version = "2.14.2"
    repository = "local"
    ```
  - **What you'll see** (checked): user `bob\` with the released library gets a **500** with
    `Index 9 out of bounds for length 9`, **and then the whole service stops** (the error isn't caught, so the
    program exits). One request from anyone is enough. With your fix, `bob\` logs in as a normal student.
  - With normal groups (`groupOfNames`), user `*` gets **no** groups from the released library, because OpenLDAP
    can't match a `*` pattern against full user names. The "gets other people's groups" bug only shows with the
    `posixGroup` setup (`membershipAttribute: "memberUid"`), like your `testLdapPosixGroupsOfUserWithAsteriskAsUsername`
    test. Try both, and work out why they differ. It's a great interview answer.
  - **Checked with this project:** `ldap/bootstrap.ldif` has both styles: `ou=Groups` (`groupOfNames`) and
    `ou=PosixGroups` (`posixGroup`). To switch, change 5 lines of `ldapConfig` in `auth.bal`: `groupSearchBase` to
    `ou=PosixGroups,...`, every `groupOfNames` to `posixGroup`, and `membershipAttribute` to `"memberUid"`.
    With `posixGroup` and the released library, student `*` gets **both** groups, so it can add rooms as an admin.
    With your fix, `*` and `bob\` are plain students in both styles.

**Stage 3b: tokens instead of passwords (2 to 3 days)**
- Make a key pair (a private key to sign tokens, a public certificate to check them):
  `openssl req -x509 -newkey rsa:2048 -nodes -keyout resources/private.key -out resources/public.crt -days 365 -subj "/CN=booking"`.
  Keep `private.key` out of git.
- `POST /api/auth/token`: check the password against LDAP, then return a **JWT** made with `jwt:issue`
  (`signatureConfig: {config: {keyFile: "resources/private.key"}}`).
  Put the user's roles in a claim called `scp`, as **one string with spaces**, for example `"admin student"`.
- Change the other endpoints to accept the JWT (`jwtValidatorConfig`, with `scopeKey: "scp"`).
  For "who is logged in", use `http:ListenerJwtAuthHandler` the same way as the LDAP handler. It isn't a remote
  client, so it's called with `.` instead of `->`. The username is the token's `sub` field.
- **Checked:** `jwt:Payload` is an open record (it can have extra fields), so after `if payload is http:Unauthorized
  {return ...;}` Ballerina still doesn't know it's a `jwt:Payload`. Write `if payload !is jwt:Payload` instead.
- **Checked: tests don't need LDAP for tokens.** `tests/Config.toml` points the service at a test-only key pair in
  `tests/resources/`, so tests sign their own tokens and call the endpoints with an `http:Client`.
- **Checked: the LDAP handler never reconnects.** It opens one connection when it's created
  (`InitLdapConnection.java:113` in the auth repo) and every login reuses it. Restart LDAP and every password
  login fails until the service restarts. Tokens keep working, because checking them doesn't need LDAP.
  The service logs the library's reason ("connection closed" or "Invalid Credentials"), since the caller only
  sees "Wrong username or password". A good candidate for your next auth library pull request.

> **JWT** (JSON Web Token) = a signed note saying "this is alice, she's a student, valid for 1 hour". The service can
> check the signature without asking LDAP again, so the password is sent only once.

**Done when:** wrong password → 401; a student calling an admin endpoint → 403; students only see their own bookings.

### Stage 4: Calling other services (2 to 3 days)

**Do:**
- **Public holidays:** call the free Nager.Date API (`https://date.nager.at/api/v3/PublicHolidays/2026/GB`) with
  `http:Client`. Block bookings on holidays (rule 7).
  Save the results in memory for a day so you don't call it on every booking.
  - **Checked: Nager.Date does not cover Sri Lanka (`LK`).** It answers with "no content", which Ballerina turns
    into an error. Use a country it covers, such as `GB`, and put the country code in a `configurable` variable.
    The lesson is calling another service, not the holidays themselves.
  - Create the client inside a function, e.g. `final http:Client holidayClient = check makeHolidayClient();`.
    That lets tests swap in a fake (stage 7).
  - Calling it is one line: `Holiday[] list = check holidayClient->/api/v3/PublicHolidays/[year]/[country];`.
    Ballerina turns the JSON into your `Holiday` record type for you.
- Set a **timeout** and **retries** on the client. Decide what happens if the API is down:
  refuse the booking, or allow it and log a warning? Write your choice down; there's no single right answer.
- **Confirmation email:** add Mailpit (`axllent/mailpit` image, ports 1025 and 8025) to `compose.yml`. It's a fake
  mail server with a web page at <http://localhost:8025> that shows every email it catches, so nothing is really sent.
  Send an email with `ballerina/email` when a booking is made:
  `email:SmtpClient` with `port = 1025, security = email:START_TLS_NEVER`.
- Send the email **in the background** with `start`, so the person booking doesn't wait for it.
  If nobody waits for that background work, its errors disappear silently. So log any error **inside** the email function.

**Ballerina you'll learn:** `http:Client` and calling other services; turning their JSON into your own record types;
`start` and futures (work that finishes later); deciding what happens when something outside your control fails.

**Done when:** holiday bookings are refused; emails show up in Mailpit; the service still answers if the holiday API is unreachable.

### Stage 5: Background jobs (2 days)

**Do:**
- `POST /bookings/{id}/check-in` (allowed from 15 minutes before to 15 minutes after the start).
- Every 5 minutes, run a job with `ballerina/task` that marks late, unchecked bookings as `NO_SHOW`.
- Admin endpoint `GET /api/reports/usage?from=...&to=...`: how many hours each room was booked, and the no-show rate.
  Get two numbers at the same time using **workers** (Ballerina's built-in way to run work in parallel).

**Ballerina you'll learn:** `task:Job` classes; workers and how they pass values to each other; queries that group and sum data.

**Done when:** a booking you never check in for becomes `NO_SHOW` on its own.

### Stage 6: Live updates (2 to 3 days, optional)

**Do:**
- A WebSocket service on `/availability` using `ballerina/websocket`. When a booking is made or cancelled,
  send a small message to everyone connected, for example `{"roomId": 3, "date": "2026-12-01"}`.
- Test it with `curl -N ws://localhost:9096/availability` (your `curl` supports WebSockets, so nothing extra to install).
- Keep the connected clients in an `isolated websocket:Caller[]` list, and send to each with `caller->writeTextMessage(...)`.

> **WebSocket** = a connection that stays open, so the server can send messages whenever something changes,
> instead of the client asking again and again.

**Done when:** two terminals are connected, you book a room in a third, and both get a message.

### Stage 7: Tests and packaging (3 to 4 days, but start early)

Don't save all testing for the end. Add tests for each rule as soon as you write it.

**Do:**
- **Rule tests:** call the functions in `rules.bal` directly. Cover the edges: bookings that touch but don't overlap
  (10:00–11:00 and 11:00–12:00), exactly 3 hours, 08:00 and 22:00, a student's 3rd booking.
- **Endpoint tests:** `bal test` starts your service automatically. Call it with an `http:Client` and check status codes.
- **Fake the holiday API** in tests, so tests don't need the internet. **Checked:** this is the way that works:
  ```ballerina
  @test:Mock {functionName: "makeHolidayClient"}
  function fakeHolidayClient() returns http:Client|error {
      http:Client fake = test:mock(http:Client);
      Holiday[] christmas = [{date: "2026-12-25", name: "Christmas"}];
      test:prepare(fake).whenResource("::path").onMethod("get").thenReturn(christmas);
      return fake;
  }
  ```
  Writing your own fake class with your own endpoint paths does **not** work. The test tool rejects it, because
  `http:Client` declares its endpoints in a more general way.
- Get a coverage report with `bal test --code-coverage` and look at which lines your tests never run
  (the report opens in a browser from `target/report/index.html`).
- Make a Docker image with `bal build --cloud=docker` (settings go in `Cloud.toml`), and add it to `compose.yml`.
  Then the whole system starts with one `docker compose up`.
  ```toml
  [container.image]
  repository = "local"
  name = "study-room-booking"
  tag = "v1"
  ```
- If a run fails with **"Address already in use"**, an earlier run is still holding the port.
  `ss -ltnp | grep 9090` shows who; old connections can also block it for up to a minute after closing.
- Write a `README.md`: what it does, how to start it, example `curl` commands, and a simple diagram.

**Done when:** `bal test` passes, `docker compose up` starts everything, and a stranger could follow your README.

---

## 5. Timeline

About **5 to 7 weeks** at a steady pace, alongside other work. No deadline. Understanding beats speed.

| Week | Stages |
| --- | --- |
| 1 | 0 and 1 |
| 2 | 1 (finish) and 2 |
| 3 | 3 |
| 4 | 3b and 4 |
| 5 | 5 and tests |
| 6 to 7 | 6 (optional), 7, and polish |

Stages 0 to 3 are already a solid project. If time is short, stop there and do stage 7.

---

## 6. Habits for the whole project

- **Small commits** with clear messages, one per working piece.
- **Read the error.** Ballerina's compiler errors are usually precise. Read them fully before searching online.
- **Keep a log** (`NOTES.md` in this folder): what confused you and how you solved it. This becomes your interview material.
- **Look for library bugs.** If something in a Ballerina library behaves strangely, make the smallest example that
  shows it. That's how good bug reports (and your next pull request) start.

---

## 7. Where to look things up

| Need | Where |
| --- | --- |
| Short examples of each feature | Ballerina by Example: <https://ballerina.io/learn/by-example/> |
| A module's functions and types | Ballerina Central API docs: <https://central.ballerina.io> (search `http`, `persist`, `jwt`, `task`, `email`, `websocket`) |
| HTTP auth, both approaches | HTTP spec, section 9: <https://ballerina.io/spec/http/> |
| A real secured service | `module-ballerina-auth/examples/` in this workspace |
| Language rules in full | Language spec: <https://ballerina.io/spec/lang/> (use as a reference, not for reading front to back) |

---

## 8. Interview questions this project prepares you for

- "Walk me through what happens when a request arrives." (stage 1 and 3)
- "How do you stop two people booking the same room at the same moment?" (`lock`, then transactions)
- "What happens if the holiday API is down?" (stage 4 decision)
- "Why JWT instead of sending the password every time?" (stage 3b)
- "How did you test it?" (stage 7)
- "Tell me about a bug you found." (your auth fix, seen from inside this project in stage 3)
