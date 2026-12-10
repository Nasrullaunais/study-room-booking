import ballerina/persist;
import ballerina/time;
import study_room_booking.db;

public type NotFoundError distinct error;

public type ConflictError distinct error;

public type ForbiddenError distinct error;

# Reads and changes rooms and bookings in the database. All `lock` blocks in this class share one lock,
# so a request that checks the rules and then writes can't be interleaved with another one.
isolated class Store {
    private final db:Client db;

    isolated function init(db:Client db) {
        self.db = db;
    }

    isolated function listRooms(int? minCapacity) returns Room[]|persist:Error {
        stream<db:Room, persist:Error?> rooms = self.db->/rooms;
        return from db:Room room in rooms
            where minCapacity is () || room.capacity >= minCapacity
            order by room.id
            select room;
    }

    isolated function getRoom(int id) returns Room|NotFoundError|persist:Error {
        db:Room|persist:Error room = self.db->/rooms/[id];
        return room is persist:NotFoundError ? roomNotFound(id) : room;
    }

    isolated function addRoom(NewRoom newRoom) returns Room|persist:Error {
        int[] ids = check self.db->/rooms.post([newRoom]);
        return {id: ids[0], ...newRoom};
    }

    isolated function updateRoom(int id, NewRoom changes) returns Room|NotFoundError|persist:Error {
        db:Room|persist:Error room = self.db->/rooms/[id].put(changes);
        return room is persist:NotFoundError ? roomNotFound(id) : room;
    }

    # Removes the room and its past and cancelled bookings. Refused while it still has upcoming bookings.
    isolated function removeRoom(int id, time:Utc now) returns NotFoundError|ConflictError|error? {
        lock {
            Room|NotFoundError|persist:Error room = self.getRoom(id);
            if room is error {
                return room;
            }
            table<Booking> key(id) roomBookings = check self.bookingsOfRoom(id);
            if hasUpcomingBookings(roomBookings, id, now) {
                return error ConflictError(string `Room ${id} has upcoming bookings. Cancel them first`);
            }
            // Bookings point at their room, so they must go first. Either everything is removed or nothing is.
            transaction {
                foreach int bookingId in roomBookings.keys() {
                    _ = check self.db->/bookings/[bookingId].delete();
                }
                _ = check self.db->/rooms/[id].delete();
                check commit;
            }
        }
    }

    isolated function availability(int roomId, time:Utc day) returns DaySlots|NotFoundError|persist:Error {
        Room|NotFoundError|persist:Error room = self.getRoom(roomId);
        if room is error {
            return room;
        }
        table<Booking> key(id) roomBookings = check self.bookingsOfRoom(roomId);
        return findAvailability(roomBookings, roomId, day);
    }

    isolated function addBooking(User user, int roomId, time:Utc startTime, time:Utc endTime, time:Utc now)
            returns Booking|NotFoundError|ConflictError|persist:Error {
        lock {
            Room|NotFoundError|persist:Error room = self.getRoom(roomId);
            if room is error {
                return room;
            }
            table<Booking> key(id) userBookings = check self.bookingsOfUser(user.username);
            error? overLimit = checkBookingLimit(userBookings, user.username, user.isAdmin, now);
            if overLimit is error {
                return error ConflictError(overLimit.message());
            }
            table<Booking> key(id) roomBookings = check self.bookingsOfRoom(roomId);
            Booking? clash = findOverlap(roomBookings, roomId, startTime, endTime);
            if clash is Booking {
                return error ConflictError(
                    string `Room ${roomId} is already booked from ${clash.startTime} to ${clash.endTime}`);
            }
            db:BookingInsert newRow =
                {roomId, username: user.username, startTime, endTime, status: CONFIRMED, createdAt: now};
            int[] ids = check self.db->/bookings.post([newRow]);
            // Read it back, because the database rounds `createdAt` to whole seconds.
            db:Booking saved = check self.db->/bookings/[ids[0]];
            return toBooking(saved).clone();
        }
    }

    isolated function cancelBooking(int id, User user)
            returns Booking|NotFoundError|ForbiddenError|ConflictError|persist:Error {
        lock {
            db:Booking|persist:Error row = self.db->/bookings/[id];
            if row is persist:NotFoundError {
                return error NotFoundError(string `Booking ${id} not found`);
            }
            Booking booking = toBooking(check row);
            if !canCancel(booking, user.username, user.isAdmin) {
                return error ForbiddenError(string `Only ${booking.username} or an admin can cancel booking ${id}`);
            }
            if booking.status != CONFIRMED {
                return error ConflictError(string `Booking ${id} is ${booking.status} and can't be cancelled`);
            }
            db:Booking cancelled = check self.db->/bookings/[id].put({status: CANCELLED});
            return toBooking(cancelled);
        }
    }

    isolated function checkInBooking(int id, User user, time:Utc now)
            returns Booking|NotFoundError|ForbiddenError|ConflictError|persist:Error {
        lock {
            db:Booking|persist:Error row = self.db->/bookings/[id];
            if row is persist:NotFoundError {
                return error NotFoundError(string `Booking ${id} not found`);
            }
            Booking booking = toBooking(check row);
            ForbiddenError|ConflictError? blocked = checkCanCheckIn(booking, user.username, now);
            if blocked is ForbiddenError|ConflictError {
                return blocked;
            }
            db:Booking checkedIn = check self.db->/bookings/[id].put({status: CHECKED_IN});
            return toBooking(checkedIn);
        }
    }

    isolated function markNoShows(time:Utc now) returns Booking[]|persist:Error {
        lock {
            stream<db:Booking, persist:Error?> rows = self.db->/bookings;
            Booking[] allBookings = check from db:Booking row in rows
                select toBooking(row);
            Booking[] marked = [];
            foreach Booking booking in allBookings {
                if isNoShow(booking, now) {
                    db:Booking updated = check self.db->/bookings/[booking.id].put({status: NO_SHOW});
                    marked.push(toBooking(updated));
                }
            }
            return marked.clone();
        }
    }

    isolated function listBookingsInRange(time:Utc fromTime, time:Utc toTime) returns Booking[]|persist:Error {
        stream<db:Booking, persist:Error?> rows = self.db->/bookings;
        return from db:Booking row in rows
            where time:utcDiffSeconds(row.startTime, fromTime) >= 0d
                && time:utcDiffSeconds(toTime, row.startTime) > 0d
            order by row.startTime[0], row.id
            select toBooking(row);
    }

    # Lists bookings by start time: only that user's when a username is given, otherwise everyone's.
    isolated function listBookings(string? username = ()) returns Booking[]|persist:Error {
        stream<db:Booking, persist:Error?> rows = self.db->/bookings;
        return from db:Booking row in rows
            where username is () || row.username == username
            order by row.startTime[0], row.id
            select toBooking(row);
    }

    // Filtering happens here rather than in SQL so the same code works on MySQL and on the H2 test database.
    isolated function bookingsOfRoom(int roomId) returns table<Booking> key(id)|persist:Error {
        stream<db:Booking, persist:Error?> rows = self.db->/bookings;
        return table key(id) from db:Booking row in rows
            where row.roomId == roomId
            select toBooking(row);
    }

    isolated function bookingsOfUser(string username) returns table<Booking> key(id)|persist:Error {
        stream<db:Booking, persist:Error?> rows = self.db->/bookings;
        return table key(id) from db:Booking row in rows
            where row.username == username
            select toBooking(row);
    }
}

isolated function toBooking(db:Booking row) returns Booking {
    return {
        id: row.id,
        roomId: row.roomId,
        username: row.username,
        startTime: time:utcToString(row.startTime),
        endTime: time:utcToString(row.endTime),
        status: row.status,
        createdAt: time:utcToString(row.createdAt)
    };
}

isolated function roomNotFound(int id) returns NotFoundError {
    return error NotFoundError(string `Room ${id} not found`);
}
