import ballerina/time;

const decimal MAX_BOOKING_SECONDS = 3 * 60 * 60;
const decimal OPENING_SECONDS = 8 * 60 * 60;
const decimal CLOSING_SECONDS = 22 * 60 * 60;

# Checks rules 1 and 2. `now` is a parameter so tests can choose the current time.
public isolated function checkBookingTimes(time:Utc startTime, time:Utc endTime, time:Utc now) returns error? {
    if time:utcDiffSeconds(startTime, now) <= 0d {
        return error("A booking must start in the future");
    }
    decimal length = time:utcDiffSeconds(endTime, startTime);
    if length <= 0d {
        return error("A booking must end after it starts");
    }
    if length > MAX_BOOKING_SECONDS {
        return error("A booking can be at most 3 hours long");
    }
    // Measured from midnight of the start day, so a booking that runs past midnight ends after 22:00.
    decimal startOfDay = secondsSinceMidnight(time:utcToCivil(startTime));
    if startOfDay < OPENING_SECONDS || startOfDay + length > CLOSING_SECONDS {
        return error("Rooms can only be booked between 08:00 and 22:00 (UTC)");
    }
}

isolated function secondsSinceMidnight(time:Civil t) returns decimal {
    return <decimal>(t.hour * 3600 + t.minute * 60) + (t.second ?: 0d);
}

# Rule 3: returns the first active booking of `roomId` that overlaps the new time range, or `()` if none.
public isolated function findOverlap(table<Booking> existing, int roomId, time:Utc startTime, time:Utc endTime)
        returns Booking? {
    foreach Booking booking in existing {
        if booking.roomId != roomId || !isActive(booking) {
            continue;
        }
        // Saved times were written by this service, so they always parse.
        time:Utc bookedStart = checkpanic time:utcFromString(booking.startTime);
        time:Utc bookedEnd = checkpanic time:utcFromString(booking.endTime);
        if isBefore(startTime, bookedEnd) && isBefore(bookedStart, endTime) {
            return booking;
        }
    }
    return ();
}

isolated function isActive(Booking booking) returns boolean {
    return booking.status == CONFIRMED || booking.status == CHECKED_IN;
}

isolated function isBefore(time:Utc a, time:Utc b) returns boolean {
    return time:utcDiffSeconds(b, a) > 0d;
}

const int MAX_UPCOMING_BOOKINGS = 2;

# Rule 4: a student can have at most 2 upcoming bookings at once. Admins have no limit.
public isolated function checkBookingLimit(table<Booking> existing, string username, boolean isAdmin, time:Utc now)
        returns error? {
    if isAdmin {
        return;
    }
    int upcoming = 0;
    foreach Booking booking in existing {
        if booking.username == username && booking.status == CONFIRMED
                && isBefore(now, checkpanic time:utcFromString(booking.startTime)) {
            upcoming += 1;
        }
    }
    if upcoming >= MAX_UPCOMING_BOOKINGS {
        return error(string `You already have ${MAX_UPCOMING_BOOKINGS} upcoming bookings`);
    }
}

# Rule 5: only the person who made a booking, or an admin, can cancel it.
public isolated function canCancel(Booking booking, string username, boolean isAdmin) returns boolean {
    return isAdmin || booking.username == username;
}

# A room can't be removed while it has active bookings that haven't ended yet.
public isolated function hasUpcomingBookings(table<Booking> existing, int roomId, time:Utc now) returns boolean {
    foreach Booking booking in existing {
        if booking.roomId == roomId && isActive(booking)
                && isBefore(now, checkpanic time:utcFromString(booking.endTime)) {
            return true;
        }
    }
    return false;
}

# Splits the opening hours of `day` (given as its midnight, UTC) into booked and free slots of a room, in time order.
public isolated function findAvailability(table<Booking> existing, int roomId, time:Utc day) returns DaySlots {
    time:Utc open = time:utcAddSeconds(day, OPENING_SECONDS);
    time:Utc close = time:utcAddSeconds(day, CLOSING_SECONDS);
    TimeSlot[] booked = [];
    TimeSlot[] free = [];
    time:Utc freeFrom = open;
    foreach var [bookedStart, bookedEnd] in activeBookingTimes(existing, roomId, open, close) {
        if isBefore(freeFrom, bookedStart) {
            free.push(toSlot(freeFrom, bookedStart));
        }
        booked.push(toSlot(bookedStart, bookedEnd));
        freeFrom = bookedEnd;
    }
    if isBefore(freeFrom, close) {
        free.push(toSlot(freeFrom, close));
    }
    return {booked, free};
}

isolated function activeBookingTimes(table<Booking> existing, int roomId, time:Utc open, time:Utc close)
        returns [time:Utc, time:Utc][] {
    return from Booking booking in existing
        where booking.roomId == roomId && isActive(booking)
        let time:Utc bookedStart = checkpanic time:utcFromString(booking.startTime)
        let time:Utc bookedEnd = checkpanic time:utcFromString(booking.endTime)
        where isBefore(bookedStart, close) && isBefore(open, bookedEnd)
        order by bookedStart ascending
        select [bookedStart, bookedEnd];
}

isolated function toSlot(time:Utc startTime, time:Utc endTime) returns TimeSlot {
    return {startTime: time:utcToString(startTime), endTime: time:utcToString(endTime)};
}
