import ballerina/auth;
import ballerina/http;
import ballerina/time;
import study_room_booking.db;

configurable int port = 9090;

final Store store = new (check initDbClient());

// A separate function so tests can swap in a test database.
isolated function initDbClient() returns db:Client|error {
    return new;
}

service http:InterceptableService /api on new http:Listener(port) {
    public function createInterceptors() returns ErrorBodyInterceptor {
        return new;
    }

    resource function get health() returns HealthStatus|http:ServiceUnavailable {
        Room[]|error rooms = store.listRooms(());
        if rooms is error {
            HealthStatus body = {status: "degraded", database: "down"};
            return <http:ServiceUnavailable>{body};
        }
        return {status: "ok", database: "up"};
    }

    # Swaps a username and password (checked against LDAP) for a token that works for one hour.
    resource function post auth/token(@http:Header string? authorization)
            returns http:Ok|http:Unauthorized|http:Forbidden|error {
        auth:UserDetails|http:Unauthorized|http:Forbidden user = checkPassword(authorization);
        if user !is auth:UserDetails {
            return user;
        }
        Token token = {token: check issueToken(user), expiresIn: TOKEN_SECONDS};
        return <http:Ok>{body: token};
    }

    resource function get rooms(int? minCapacity) returns Room[]|error {
        return store.listRooms(minCapacity);
    }

    resource function get rooms/[int id]() returns Room|http:NotFound|error {
        Room|error room = store.getRoom(id);
        return room is NotFoundError ? notFound(room) : room;
    }

    resource function get rooms/[int id]/availability(string date)
            returns Availability|http:BadRequest|http:NotFound|error {
        time:Utc|error day = time:utcFromString(string `${date}T00:00:00Z`);
        if day is error {
            return badRequest("Date must look like 2026-12-01");
        }
        DaySlots|error slots = store.availability(id, day);
        if slots is NotFoundError {
            return notFound(slots);
        }
        return {roomId: id, date, ...check slots};
    }

    @http:ResourceConfig {auth: [{jwtValidatorConfig: jwtConfig, scopes: [ADMIN]}]}
    resource function post rooms(NewRoom newRoom) returns Room|error {
        return store.addRoom(newRoom);
    }

    @http:ResourceConfig {auth: [{jwtValidatorConfig: jwtConfig, scopes: [ADMIN]}]}
    resource function put rooms/[int id](NewRoom changes) returns Room|http:NotFound|error {
        Room|error room = store.updateRoom(id, changes);
        return room is NotFoundError ? notFound(room) : room;
    }

    @http:ResourceConfig {auth: [{jwtValidatorConfig: jwtConfig, scopes: [ADMIN]}]}
    resource function delete rooms/[int id]() returns http:NoContent|http:NotFound|http:Conflict|error {
        error? result = store.removeRoom(id, time:utcNow());
        if result is NotFoundError {
            return notFound(result);
        }
        if result is ConflictError {
            return conflictError(result);
        }
        check result;
        return http:NO_CONTENT;
    }

    resource function post bookings(@http:Header string? authorization, NewBooking newBooking)
            returns Booking|http:BadRequest|http:Unauthorized|http:Forbidden|http:NotFound|http:Conflict|error {
        User|http:Unauthorized|http:Forbidden user = checkToken(authorization);
        if user !is User {
            return user;
        }
        time:Utc|error startTime = time:utcFromString(newBooking.startTime);
        time:Utc|error endTime = time:utcFromString(newBooking.endTime);
        if startTime is error || endTime is error {
            return badRequest("Times must look like 2026-12-01T10:00:00Z");
        }
        time:Utc now = time:utcNow();
        error? brokenRule = checkBookingTimes(startTime, endTime, now);
        if brokenRule is error {
            return badRequest(brokenRule.message());
        }
        string? holidayName = findHolidayName(startTime, now);
        if holidayName is string {
            return badRequest(string `Rooms can't be booked on a public holiday (${holidayName})`);
        }
        Booking|error booking = store.addBooking(user, newBooking.roomId, startTime, endTime, now);
        if booking is NotFoundError {
            return notFound(booking);
        }
        if booking is ConflictError {
            return conflictError(booking);
        }
        Booking saved = check booking;
        Room|error room = store.getRoom(saved.roomId);
        string roomName = room is Room ? room.name : string `Room ${saved.roomId}`;
        _ = start sendBookingConfirmation(saved.cloneReadOnly(), roomName);
        _ = start notifyAvailability("BOOKED", saved.roomId, saved.startTime.substring(0, 10));
        return saved;
    }

    resource function get bookings/me(@http:Header string? authorization)
            returns Booking[]|http:Unauthorized|http:Forbidden|error {
        User|http:Unauthorized|http:Forbidden user = checkToken(authorization);
        if user !is User {
            return user;
        }
        return store.listBookings(user.username);
    }

    @http:ResourceConfig {auth: [{jwtValidatorConfig: jwtConfig, scopes: [ADMIN]}]}
    resource function get bookings() returns Booking[]|error {
        return store.listBookings();
    }

    resource function delete bookings/[int id](@http:Header string? authorization)
            returns Booking|http:Unauthorized|http:NotFound|http:Forbidden|http:Conflict|error {
        User|http:Unauthorized|http:Forbidden user = checkToken(authorization);
        if user !is User {
            return user;
        }
        Booking|error booking = store.cancelBooking(id, user);
        if booking is NotFoundError {
            return notFound(booking);
        }
        if booking is ForbiddenError {
            return forbidden(booking.message());
        }
        if booking is ConflictError {
            return conflictError(booking);
        }
        Booking cancelled = check booking;
        Room|error room = store.getRoom(cancelled.roomId);
        string roomName = room is Room ? room.name : string `Room ${cancelled.roomId}`;
        _ = start sendBookingCancellation(cancelled.cloneReadOnly(), roomName);
        _ = start notifyAvailability("CANCELLED", cancelled.roomId, cancelled.startTime.substring(0, 10));
        return cancelled;
    }

    resource function post bookings/[int id]/'check\-in(@http:Header string? authorization)
            returns Booking|http:Unauthorized|http:NotFound|http:Forbidden|http:Conflict|error {
        User|http:Unauthorized|http:Forbidden user = checkToken(authorization);
        if user !is User {
            return user;
        }
        Booking|error booking = store.checkInBooking(id, user, time:utcNow());
        if booking is NotFoundError {
            return notFound(booking);
        }
        if booking is ForbiddenError {
            return forbidden(booking.message());
        }
        if booking is ConflictError {
            return conflictError(booking);
        }
        return booking;
    }

    @http:ResourceConfig {auth: [{jwtValidatorConfig: jwtConfig, scopes: [ADMIN]}]}
    resource function get reports/usage(string 'from, string to)
            returns UsageReport|http:BadRequest|error {
        time:Utc|error fromDay = time:utcFromString(string `${'from}T00:00:00Z`);
        time:Utc|error toDay = time:utcFromString(string `${to}T00:00:00Z`);
        if fromDay is error || toDay is error {
            return badRequest("Dates must look like 2026-12-01");
        }
        if time:utcDiffSeconds(toDay, fromDay) < 0d {
            return badRequest("'to' date must be on or after 'from' date");
        }
        time:Utc toExclusive = time:utcAddSeconds(toDay, 86400);
        Room[] rooms = check store.listRooms(());
        Booking[] bookings = check store.listBookingsInRange(fromDay, toExclusive);
        return buildUsageReport('from, to, rooms.cloneReadOnly(), bookings.cloneReadOnly());
    }
}
