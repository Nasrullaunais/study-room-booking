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

    resource function post rooms(NewRoom newRoom) returns Room|error {
        return store.addRoom(newRoom);
    }

    resource function put rooms/[int id](NewRoom changes) returns Room|http:NotFound|error {
        Room|error room = store.updateRoom(id, changes);
        return room is NotFoundError ? notFound(room) : room;
    }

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

    resource function post bookings(@http:Header {name: "X-User"} string username,
            @http:Header {name: "X-Role"} string? role, NewBooking newBooking)
            returns Booking|http:BadRequest|http:NotFound|http:Conflict|error {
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
        Booking|error booking =
            store.addBooking(toUser(username, role), newBooking.roomId, startTime, endTime, now);
        if booking is NotFoundError {
            return notFound(booking);
        }
        if booking is ConflictError {
            return conflictError(booking);
        }
        return booking;
    }

    resource function delete bookings/[int id](@http:Header {name: "X-User"} string username,
            @http:Header {name: "X-Role"} string? role)
            returns Booking|http:NotFound|http:Forbidden|http:Conflict|error {
        Booking|error booking = store.cancelBooking(id, toUser(username, role));
        if booking is NotFoundError {
            return notFound(booking);
        }
        if booking is ForbiddenError {
            return forbidden(booking);
        }
        if booking is ConflictError {
            return conflictError(booking);
        }
        return booking;
    }
}

// Until logins arrive in stage 3, callers say who they are with the X-User and X-Role headers.
isolated function toUser(string username, string? role) returns User {
    return {username, isAdmin: role == "admin"};
}
