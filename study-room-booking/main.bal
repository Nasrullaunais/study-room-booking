import ballerina/http;
import ballerina/time;

isolated table<Room> key(id) rooms = table [
    {id: 1, name: "Library L2-04", building: "Main Library", capacity: 6, hasScreen: true},
    {id: 2, name: "Library L3-01", building: "Main Library", capacity: 2, hasScreen: false},
    {id: 3, name: "Science S1-12", building: "Science Block", capacity: 10, hasScreen: true}
];

isolated table<Booking> key(id) bookings = table [];

service /api on new http:Listener(9090) {
    resource function get rooms(int? minCapacity) returns Room[] {
        lock {
            Room[] result = from Room r in rooms
                where minCapacity is () || r.capacity >= minCapacity
                select r;
            return result.clone();
        }
    }

    resource function get rooms/[int id]() returns Room|http:NotFound {
        lock {
            Room? room = rooms[id];
            if room is () {
                return roomNotFound(id);
            }
            return room.clone();
        }
    }

    resource function post rooms(NewRoom newRoom) returns Room {
        lock {
            Room room = {id: rooms.nextKey(), ...newRoom.clone()};
            rooms.add(room);
            return room.clone();
        }
    }

    resource function put rooms/[int id](NewRoom changes) returns Room|http:NotFound {
        lock {
            if !rooms.hasKey(id) {
                return roomNotFound(id);
            }
            Room room = {id, ...changes.clone()};
            rooms.put(room);
            return room.clone();
        }
    }

    resource function delete rooms/[int id]() returns http:NoContent|http:NotFound {
        lock {
            Room? removed = rooms.removeIfHasKey(id);
            if removed is () {
                return roomNotFound(id);
            }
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
        error? brokenRule = checkBookingTimes(startTime, endTime, time:utcNow());
        if brokenRule is error {
            return badRequest(brokenRule.message());
        }
        boolean roomExists;
        lock {
            roomExists = rooms.hasKey(newBooking.roomId);
        }
        if !roomExists {
            return roomNotFound(newBooking.roomId);
        }
        lock {
            error? overLimit = checkBookingLimit(bookings, username, role == "admin", time:utcNow());
            if overLimit is error {
                return conflictError(overLimit.message());
            }
            Booking? clash = findOverlap(bookings, newBooking.roomId, startTime, endTime);
            if clash is Booking {
                return conflictError(string `Room ${clash.roomId} is already booked from ${clash.startTime} to ${clash.endTime}`);
            }
            Booking booking = {
                id: bookings.nextKey(),
                roomId: newBooking.roomId,
                username,
                startTime: time:utcToString(startTime),
                endTime: time:utcToString(endTime),
                status: CONFIRMED,
                createdAt: time:utcToString(time:utcNow())
            };
            bookings.add(booking);
            return booking.clone();
        }
    }

    resource function delete bookings/[int id](@http:Header {name: "X-User"} string username,
            @http:Header {name: "X-Role"} string? role)
            returns Booking|http:NotFound|http:Forbidden|http:Conflict {
        lock {
            Booking? booking = bookings[id];
            if booking is () {
                return bookingNotFound(id);
            }
            if !canCancel(booking, username, role == "admin") {
                return forbidden(string `Only ${booking.username} or an admin can cancel booking ${id}`);
            }
            if booking.status != CONFIRMED {
                return conflictError(string `Booking ${id} is ${booking.status} and can't be cancelled`);
            }
            // `booking` is the record stored in the table, so this changes it there too.
            booking.status = CANCELLED;
            return booking.clone();
        }
    }
}

isolated function roomNotFound(int id) returns http:NotFound {
    ErrorBody body = {message: string `Room ${id} not found`};
    return {body};
}

isolated function bookingNotFound(int id) returns http:NotFound {
    ErrorBody body = {message: string `Booking ${id} not found`};
    return {body};
}

isolated function forbidden(string message) returns http:Forbidden {
    ErrorBody body = {message};
    return {body};
}

isolated function badRequest(string message) returns http:BadRequest {
    ErrorBody body = {message};
    return {body};
}

isolated function conflictError(string message) returns http:Conflict {
    ErrorBody body = {message};
    return {body};
}
