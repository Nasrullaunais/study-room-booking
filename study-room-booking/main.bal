import ballerina/http;
import ballerina/time;

final Store store = new ([
    {name: "Library L2-04", building: "Main Library", capacity: 6, hasScreen: true},
    {name: "Library L3-01", building: "Main Library", capacity: 2, hasScreen: false},
    {name: "Science S1-12", building: "Science Block", capacity: 10, hasScreen: true}
]);

service http:InterceptableService /api on new http:Listener(9090) {
    public function createInterceptors() returns ErrorBodyInterceptor {
        return new;
    }

    resource function get rooms(int? minCapacity) returns Room[] {
        return store.listRooms(minCapacity);
    }

    resource function get rooms/[int id]() returns Room|http:NotFound {
        Room|NotFoundError room = store.getRoom(id);
        return room is NotFoundError ? notFound(room) : room;
    }

    resource function get rooms/[int id]/availability(string date)
            returns Availability|http:BadRequest|http:NotFound {
        time:Utc|error day = time:utcFromString(string `${date}T00:00:00Z`);
        if day is error {
            return badRequest("Date must look like 2026-12-01");
        }
        DaySlots|NotFoundError slots = store.availability(id, day);
        if slots is NotFoundError {
            return notFound(slots);
        }
        return {roomId: id, date, ...slots};
    }

    resource function post rooms(NewRoom newRoom) returns Room {
        return store.addRoom(newRoom);
    }

    resource function put rooms/[int id](NewRoom changes) returns Room|http:NotFound {
        Room|NotFoundError room = store.updateRoom(id, changes);
        return room is NotFoundError ? notFound(room) : room;
    }

    resource function delete rooms/[int id]() returns http:NoContent|http:NotFound|http:Conflict {
        NotFoundError|ConflictError? result = store.removeRoom(id, time:utcNow());
        if result is NotFoundError {
            return notFound(result);
        }
        if result is ConflictError {
            return conflictError(result);
        }
        return http:NO_CONTENT;
    }

    resource function post bookings(@http:Header {name: "X-User"} string username,
            @http:Header {name: "X-Role"} string? role, NewBooking newBooking)
            returns Booking|http:BadRequest|http:NotFound|http:Conflict {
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
        Booking|NotFoundError|ConflictError booking =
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
            returns Booking|http:NotFound|http:Forbidden|http:Conflict {
        Booking|NotFoundError|ForbiddenError|ConflictError booking = store.cancelBooking(id, toUser(username, role));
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
