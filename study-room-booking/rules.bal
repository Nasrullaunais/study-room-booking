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
