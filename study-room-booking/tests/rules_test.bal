import ballerina/test;
import ballerina/time;

final time:Utc testNow = check time:utcFromString("2026-12-01T06:00:00Z");

function bookingTimesCases() returns map<[string, string, string?]> {
    return {
        "ok": ["2026-12-01T10:00:00Z", "2026-12-01T12:00:00Z", ()],
        "exactly 3 hours": ["2026-12-01T10:00:00Z", "2026-12-01T13:00:00Z", ()],
        "starts exactly at 08:00": ["2026-12-01T08:00:00Z", "2026-12-01T09:00:00Z", ()],
        "ends exactly at 22:00": ["2026-12-01T19:00:00Z", "2026-12-01T22:00:00Z", ()],
        "in the past": ["2026-11-30T10:00:00Z", "2026-11-30T11:00:00Z", "A booking must start in the future"],
        "end before start": ["2026-12-01T12:00:00Z", "2026-12-01T10:00:00Z", "A booking must end after it starts"],
        "zero length": ["2026-12-01T10:00:00Z", "2026-12-01T10:00:00Z", "A booking must end after it starts"],
        "3 hours 1 minute": ["2026-12-01T10:00:00Z", "2026-12-01T13:01:00Z", "A booking can be at most 3 hours long"],
        "before opening": ["2026-12-01T07:30:00Z", "2026-12-01T09:00:00Z", "Rooms can only be booked between 08:00 and 22:00 (UTC)"],
        "after closing": ["2026-12-01T21:00:00Z", "2026-12-01T22:30:00Z", "Rooms can only be booked between 08:00 and 22:00 (UTC)"],
        "past midnight": ["2026-12-01T23:00:00Z", "2026-12-02T01:00:00Z", "Rooms can only be booked between 08:00 and 22:00 (UTC)"]
    };
}

@test:Config {dataProvider: bookingTimesCases}
function testCheckBookingTimes(string startText, string endText, string? expectedMessage) returns error? {
    time:Utc startTime = check time:utcFromString(startText);
    time:Utc endTime = check time:utcFromString(endText);
    error? result = checkBookingTimes(startTime, endTime, testNow);
    test:assertEquals(result is error ? result.message() : (), expectedMessage);
}

final table<Booking> key(id) & readonly existingBookings = table [
    {id: 0, roomId: 1, username: "alice", startTime: "2026-12-01T10:00:00Z", endTime: "2026-12-01T12:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 1, roomId: 1, username: "bob", startTime: "2026-12-01T14:00:00Z", endTime: "2026-12-01T15:00:00Z", status: CANCELLED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 2, roomId: 2, username: "bob", startTime: "2026-12-01T10:00:00Z", endTime: "2026-12-01T12:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"}
];

function overlapCases() returns map<[int, string, string, int?]> {
    return {
        "same times": [1, "2026-12-01T10:00:00Z", "2026-12-01T12:00:00Z", 0],
        "starts inside": [1, "2026-12-01T11:00:00Z", "2026-12-01T13:00:00Z", 0],
        "ends inside": [1, "2026-12-01T09:00:00Z", "2026-12-01T11:00:00Z", 0],
        "covers it": [1, "2026-12-01T09:00:00Z", "2026-12-01T13:00:00Z", 0],
        "inside it": [1, "2026-12-01T10:30:00Z", "2026-12-01T11:30:00Z", 0],
        "touches its end": [1, "2026-12-01T12:00:00Z", "2026-12-01T13:00:00Z", ()],
        "touches its start": [1, "2026-12-01T08:00:00Z", "2026-12-01T10:00:00Z", ()],
        "cancelled booking is ignored": [1, "2026-12-01T14:00:00Z", "2026-12-01T15:00:00Z", ()],
        "other room is free": [3, "2026-12-01T10:00:00Z", "2026-12-01T12:00:00Z", ()],
        "same moment, other time zone": [1, "2026-12-01T15:30:00+05:30", "2026-12-01T17:30:00+05:30", 0]
    };
}

@test:Config {dataProvider: overlapCases}
function testFindOverlap(int roomId, string startText, string endText, int? expectedClashId) returns error? {
    time:Utc startTime = check time:utcFromString(startText);
    time:Utc endTime = check time:utcFromString(endText);
    Booking? clash = findOverlap(existingBookings, roomId, startTime, endTime);
    test:assertEquals(clash is Booking ? clash.id : (), expectedClashId);
}

final table<Booking> key(id) & readonly aliceBookings = table [
    {id: 0, roomId: 1, username: "alice", startTime: "2026-12-01T10:00:00Z", endTime: "2026-12-01T11:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 1, roomId: 2, username: "alice", startTime: "2026-12-02T10:00:00Z", endTime: "2026-12-02T11:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 2, roomId: 1, username: "bob", startTime: "2026-12-01T12:00:00Z", endTime: "2026-12-01T13:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 3, roomId: 1, username: "bob", startTime: "2026-12-01T14:00:00Z", endTime: "2026-12-01T15:00:00Z", status: CANCELLED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 4, roomId: 1, username: "bob", startTime: "2026-11-30T10:00:00Z", endTime: "2026-11-30T11:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"}
];

function bookingLimitCases() returns map<[string, boolean, string?]> {
    return {
        "student with 2 upcoming is refused": ["alice", false, "You already have 2 upcoming bookings"],
        "admin with 2 upcoming is allowed": ["alice", true, ()],
        "cancelled and past bookings don't count": ["bob", false, ()],
        "new user is allowed": ["carol", false, ()]
    };
}

@test:Config {dataProvider: bookingLimitCases}
function testCheckBookingLimit(string username, boolean isAdmin, string? expectedMessage) {
    error? result = checkBookingLimit(aliceBookings, username, isAdmin, testNow);
    test:assertEquals(result is error ? result.message() : (), expectedMessage);
}

final Booking & readonly aliceBooking = {id: 0, roomId: 1, username: "alice", startTime: "2026-12-01T10:00:00Z",
    endTime: "2026-12-01T11:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"};

function canCancelCases() returns map<[string, boolean, boolean]> {
    return {
        "owner can cancel": ["alice", false, true],
        "someone else can't": ["bob", false, false],
        "admin can cancel anyone's": ["admin1", true, true]
    };
}

@test:Config {dataProvider: canCancelCases}
function testCanCancel(string username, boolean isAdmin, boolean expected) {
    test:assertEquals(canCancel(aliceBooking, username, isAdmin), expected);
}

final table<Booking> key(id) & readonly dayBookings = table [
    {id: 0, roomId: 1, username: "alice", startTime: "2026-12-01T14:00:00Z", endTime: "2026-12-01T15:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 1, roomId: 1, username: "bob", startTime: "2026-12-01T10:00:00Z", endTime: "2026-12-01T12:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 2, roomId: 1, username: "bob", startTime: "2026-12-01T12:00:00Z", endTime: "2026-12-01T13:00:00Z", status: CHECKED_IN, createdAt: "2026-11-24T00:00:00Z"},
    {id: 3, roomId: 1, username: "carol", startTime: "2026-12-01T16:00:00Z", endTime: "2026-12-01T17:00:00Z", status: CANCELLED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 4, roomId: 1, username: "carol", startTime: "2026-12-01T19:00:00Z", endTime: "2026-12-01T22:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 5, roomId: 1, username: "carol", startTime: "2026-12-02T10:00:00Z", endTime: "2026-12-02T11:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"},
    {id: 6, roomId: 2, username: "dave", startTime: "2026-12-01T09:00:00Z", endTime: "2026-12-01T10:00:00Z", status: CONFIRMED, createdAt: "2026-11-24T00:00:00Z"}
];

@test:Config
function testFindAvailability() returns error? {
    time:Utc day = check time:utcFromString("2026-12-01T00:00:00Z");
    DaySlots expected = {
        booked: [
            {startTime: "2026-12-01T10:00:00Z", endTime: "2026-12-01T12:00:00Z"},
            {startTime: "2026-12-01T12:00:00Z", endTime: "2026-12-01T13:00:00Z"},
            {startTime: "2026-12-01T14:00:00Z", endTime: "2026-12-01T15:00:00Z"},
            {startTime: "2026-12-01T19:00:00Z", endTime: "2026-12-01T22:00:00Z"}
        ],
        free: [
            {startTime: "2026-12-01T08:00:00Z", endTime: "2026-12-01T10:00:00Z"},
            {startTime: "2026-12-01T13:00:00Z", endTime: "2026-12-01T14:00:00Z"},
            {startTime: "2026-12-01T15:00:00Z", endTime: "2026-12-01T19:00:00Z"}
        ]
    };
    test:assertEquals(findAvailability(dayBookings, 1, day), expected);
}

@test:Config
function testFindAvailabilityEmptyDay() returns error? {
    time:Utc day = check time:utcFromString("2026-12-05T00:00:00Z");
    DaySlots expected = {booked: [], free: [{startTime: "2026-12-05T08:00:00Z", endTime: "2026-12-05T22:00:00Z"}]};
    test:assertEquals(findAvailability(dayBookings, 1, day), expected);
}

function upcomingBookingsCases() returns map<[int, string, boolean]> {
    return {
        "room with a later booking": [1, "2026-12-01T06:00:00Z", true],
        "booking still running": [1, "2026-12-01T10:30:00Z", true],
        "only cancelled or past bookings": [1, "2026-12-01T12:00:00Z", false],
        "room with no bookings": [3, "2026-12-01T06:00:00Z", false]
    };
}

@test:Config {dataProvider: upcomingBookingsCases}
function testHasUpcomingBookings(int roomId, string nowText, boolean expected) returns error? {
    time:Utc now = check time:utcFromString(nowText);
    test:assertEquals(hasUpcomingBookings(existingBookings, roomId, now), expected);
}
