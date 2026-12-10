# Engineering notes

Design decisions and lessons found while building this service in Ballerina 2201.14.2.

## 1. Concurrency: `lock` vs database transactions

Two students can request the same room and time slot at the exact same moment. In `Store`, `addBooking`, `cancelBooking`, `checkInBooking`, `markNoShows`, and `removeRoom` share one `isolated class` lock, so checking rules and inserting the row cannot interleave inside a single service instance.

In a multi-instance deployment, an in-memory lock only protects one JVM. The production upgrade is a database-level lock: wrap the overlap check and insert in a `REPEATABLE READ` or `SERIALIZABLE` transaction with `SELECT ... FOR UPDATE` on the room row, so all instances serialize bookings per room.

`removeRoom` already uses a Ballerina `transaction` block to delete past/cancelled bookings and then the room atomically.

## 2. Keeping `isolated` methods when spawning background work

Spawning a background task with `start sendBookingConfirmation(saved, roomName)` caused a compiler hint saying the resource method was no longer `isolated`, because `Booking` is a mutable record. Changing the email helper parameter to `Booking & readonly` and passing `saved.cloneReadOnly()` restored full concurrency on `POST /api/bookings` and `DELETE /api/bookings/{id}`.

## 3. Holiday API failure mode: fail-open

When Nager.Date is down or times out after 2 retries, `findHolidayName` logs a warning and allows the booking (fail-open). Study rooms are a low-risk internal resource, so a third-party outage should not block students from booking rooms. A 24-hour in-memory cache per `(year, country)` keeps external traffic to at most one call per day.

## 4. LDAP authentication and `module-ballerina-auth` PR #1629

`POST /api/auth/token` checks passwords once against OpenLDAP and returns a 1-hour RSA-signed JWT. Every other endpoint validates the JWT locally, which avoids repeated LDAP binds and keeps the API working if LDAP restarts.

Two findings from running `ballerina/auth` against OpenLDAP:

1. **Special characters in usernames (PR #1629)**: `ldap/bootstrap.ldif` includes test users `bob\` and `*` plus both `groupOfNames` (`ou=Groups`) and `posixGroup` (`ou=PosixGroups`). With the unpatched auth library, logging in as `bob\` threw an uncaught `IndexOutOfBoundsException` that crashed the service, and logging in as `*` under `posixGroup` matched other users' groups and granted admin access. With the fix from PR #1629, both users log in as normal students.
2. **LDAP connection reuse**: `ListenerLdapUserStoreBasicAuthHandler` opens one connection at startup and reuses it without reconnecting. If OpenLDAP restarts, password logins fail until the service restarts, while existing JWTs continue to work. The service logs the underlying auth error reason while returning a generic 401 message to callers.

## 5. MySQL vs H2 test database differences

- **Time zones**: MySQL stores `time:Utc` correctly, but reads it back shifted by the host time zone unless `serverTimezone = "UTC"` is set in `Config.toml`. H2 requires `;TIME ZONE=UTC` in the JDBC URL.
- **SQL casing**: H2 uppercases unquoted column names in raw `whereClause` queries, while `bal persist` generates exact-case table columns. Filtering streams in Ballerina keeps the exact same code working on both MySQL and H2.

## 6. WebSocket broadcasting without holding a lock over I/O

`AvailabilityHub` holds connected callers in a `map<websocket:Caller>`. To avoid blocking new connections while writing to a slow client, `broadcast` snapshots the connection IDs inside a `lock`, releases the lock, fetches each caller briefly, writes the JSON payload outside the lock, and removes any caller whose write fails.
