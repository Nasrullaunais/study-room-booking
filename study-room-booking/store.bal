import ballerina/time;

public type NotFoundError distinct error;

public type ConflictError distinct error;

public type ForbiddenError distinct error;

# Holds all rooms and bookings. Keeping them in one object lets a single `lock`
# check and change both, so no other request can slip in between.
isolated class Store {
    private final table<Room> key(id) rooms = table [];
    private final table<Booking> key(id) bookings = table [];
    private int lastRoomId = 0;

    isolated function init(readonly & NewRoom[] startRooms) {
        foreach NewRoom room in startRooms {
            _ = self.addRoom(room);
        }
    }

    isolated function listRooms(int? minCapacity) returns Room[] {
        lock {
            Room[] result = from Room room in self.rooms
                where minCapacity is () || room.capacity >= minCapacity
                select room;
            return result.clone();
        }
    }

    isolated function getRoom(int id) returns Room|NotFoundError {
        lock {
            Room? room = self.rooms[id];
            return room is () ? roomNotFound(id) : room.clone();
        }
    }

    isolated function addRoom(NewRoom newRoom) returns Room {
        lock {
            // A counter, not `rooms.nextKey()`, so a deleted room's id is never given to a new room.
            self.lastRoomId += 1;
            Room room = {id: self.lastRoomId, ...newRoom.clone()};
            self.rooms.add(room);
            return room.clone();
        }
    }

    isolated function updateRoom(int id, NewRoom changes) returns Room|NotFoundError {
        lock {
            if !self.rooms.hasKey(id) {
                return roomNotFound(id);
            }
            Room room = {id, ...changes.clone()};
            self.rooms.put(room);
            return room.clone();
        }
    }

    isolated function removeRoom(int id, time:Utc now) returns NotFoundError|ConflictError? {
        lock {
            if !self.rooms.hasKey(id) {
                return roomNotFound(id);
            }
            if hasUpcomingBookings(self.bookings, id, now) {
                return error ConflictError(string `Room ${id} has upcoming bookings. Cancel them first`);
            }
            _ = self.rooms.remove(id);
        }
    }

    isolated function availability(int roomId, time:Utc day) returns DaySlots|NotFoundError {
        lock {
            if !self.rooms.hasKey(roomId) {
                return roomNotFound(roomId);
            }
            return findAvailability(self.bookings, roomId, day).clone();
        }
    }

    isolated function addBooking(User user, int roomId, time:Utc startTime, time:Utc endTime, time:Utc now)
            returns Booking|NotFoundError|ConflictError {
        lock {
            if !self.rooms.hasKey(roomId) {
                return roomNotFound(roomId);
            }
            error? overLimit = checkBookingLimit(self.bookings, user.username, user.isAdmin, now);
            if overLimit is error {
                return error ConflictError(overLimit.message());
            }
            Booking? clash = findOverlap(self.bookings, roomId, startTime, endTime);
            if clash is Booking {
                return error ConflictError(
                    string `Room ${roomId} is already booked from ${clash.startTime} to ${clash.endTime}`);
            }
            Booking booking = {
                id: self.bookings.nextKey(),
                roomId,
                username: user.username,
                startTime: time:utcToString(startTime),
                endTime: time:utcToString(endTime),
                status: CONFIRMED,
                createdAt: time:utcToString(now)
            };
            self.bookings.add(booking);
            return booking.clone();
        }
    }

    isolated function cancelBooking(int id, User user) returns Booking|NotFoundError|ForbiddenError|ConflictError {
        lock {
            Booking? booking = self.bookings[id];
            if booking is () {
                return error NotFoundError(string `Booking ${id} not found`);
            }
            if !canCancel(booking, user.username, user.isAdmin) {
                return error ForbiddenError(string `Only ${booking.username} or an admin can cancel booking ${id}`);
            }
            if booking.status != CONFIRMED {
                return error ConflictError(string `Booking ${id} is ${booking.status} and can't be cancelled`);
            }
            // `booking` is the record stored in the table, so this changes it there too.
            booking.status = CANCELLED;
            return booking.clone();
        }
    }
}

isolated function roomNotFound(int id) returns NotFoundError {
    return error NotFoundError(string `Room ${id} not found`);
}
