import ballerina/http;
import ballerina/test;
import ballerina/time;

function makeBooking(int id, int roomId, string username, string startTime, string endTime,
        BookingStatus status = CONFIRMED) returns Booking {
    return {id, roomId, username, startTime, endTime, status, createdAt: "2026-12-01T07:00:00Z"};
}

@test:Config
function testCheckInWindowEdges() {
    Booking b = makeBooking(1, 1, "alice", "2026-12-01T10:00:00Z", "2026-12-01T11:00:00Z");

    test:assertTrue(checkCanCheckIn(b, "bob", utc("2026-12-01T10:00:00Z")) is ForbiddenError);
    test:assertTrue(checkCanCheckIn(b, "alice", utc("2026-12-01T09:44:59Z")) is ConflictError);
    test:assertEquals(checkCanCheckIn(b, "alice", utc("2026-12-01T09:45:00Z")), ());
    test:assertEquals(checkCanCheckIn(b, "alice", utc("2026-12-01T10:00:00Z")), ());
    test:assertEquals(checkCanCheckIn(b, "alice", utc("2026-12-01T10:15:00Z")), ());
    test:assertTrue(checkCanCheckIn(b, "alice", utc("2026-12-01T10:15:01Z")) is ConflictError);

    Booking checkedIn = makeBooking(2, 1, "alice", "2026-12-01T10:00:00Z", "2026-12-01T11:00:00Z", CHECKED_IN);
    test:assertTrue(checkCanCheckIn(checkedIn, "alice", utc("2026-12-01T10:00:00Z")) is ConflictError);
}

@test:Config
function testNoShowDetection() {
    Booking confirmed = makeBooking(1, 1, "alice", "2026-12-01T10:00:00Z", "2026-12-01T11:00:00Z");
    test:assertFalse(isNoShow(confirmed, utc("2026-12-01T10:15:00Z")));
    test:assertTrue(isNoShow(confirmed, utc("2026-12-01T10:15:01Z")));

    Booking checkedIn = makeBooking(2, 1, "alice", "2026-12-01T10:00:00Z", "2026-12-01T11:00:00Z", CHECKED_IN);
    test:assertFalse(isNoShow(checkedIn, utc("2026-12-01T10:30:00Z")));

    Booking cancelled = makeBooking(3, 1, "alice", "2026-12-01T10:00:00Z", "2026-12-01T11:00:00Z", CANCELLED);
    test:assertFalse(isNoShow(cancelled, utc("2026-12-01T10:30:00Z")));
}

@test:Config
function testStoreCheckInAndNoShowSweep() returns error? {
    Room room = check newTestRoom();
    User dana = {username: "dana", isAdmin: false};
    User evan = {username: "evan", isAdmin: false};

    Booking checkedInBooking = check store.addBooking(
        dana, room.id, utc("2026-12-05T10:00:00Z"), utc("2026-12-05T11:00:00Z"), utc("2026-12-05T08:00:00Z"));
    Booking lateBooking = check store.addBooking(
        evan, room.id, utc("2026-12-05T11:00:00Z"), utc("2026-12-05T12:00:00Z"), utc("2026-12-05T08:00:00Z"));

    Booking updated = check store.checkInBooking(checkedInBooking.id, dana, utc("2026-12-05T09:50:00Z"));
    test:assertEquals(updated.status, CHECKED_IN);

    Booking[] marked = check store.markNoShows(utc("2026-12-05T11:20:00Z"));
    test:assertTrue(marked.some(b => b.id == lateBooking.id && b.status == NO_SHOW));
    test:assertFalse(marked.some(b => b.id == checkedInBooking.id));

    _ = check store.addBooking(
        dana, room.id, utc("2026-12-05T11:00:00Z"), utc("2026-12-05T12:00:00Z"), utc("2026-12-05T10:30:00Z"));
}

@test:Config
function testCheckInEndpoint() returns error? {
    Room room = check api->/rooms.post({name: "Check-in room", building: "Test block", capacity: 4},
        loggedInAs(adminDetails));
    map<string> checkInStudent = loggedInAs({username: "checkin_student", scopes: [STUDENT]});
    Booking futureBooking = check api->/bookings.post(
        {roomId: room.id, startTime: tomorrowAt("15"), endTime: tomorrowAt("16")}, checkInStudent);

    http:Response tooEarly = check api->post(string `/bookings/${futureBooking.id}/check-in`, (),
        checkInStudent);
    test:assertEquals(tooEarly.statusCode, 409);

    http:Response wrongUser = check api->post(string `/bookings/${futureBooking.id}/check-in`, (),
        loggedInAs(adminDetails));
    test:assertEquals(wrongUser.statusCode, 403);

    http:Response missing = check api->post("/bookings/99999/check-in", (), checkInStudent);
    test:assertEquals(missing.statusCode, 404);
}

@test:Config
function testUsageReportEndpointAndWorkers() returns error? {
    Room room = check store.addRoom({name: "Report room", building: "Science", capacity: 6});
    User frank = {username: "frank", isAdmin: true};
    time:Utc createdAt = utc("2026-12-08T07:00:00Z");

    Booking b1 = check store.addBooking(
        frank, room.id, utc("2026-12-10T09:00:00Z"), utc("2026-12-10T11:00:00Z"), createdAt);
    _ = check store.checkInBooking(b1.id, frank, utc("2026-12-10T09:05:00Z"));

    Booking b2 = check store.addBooking(
        frank, room.id, utc("2026-12-10T12:00:00Z"), utc("2026-12-10T13:30:00Z"), createdAt);
    _ = check store.markNoShows(utc("2026-12-10T12:20:00Z"));

    Booking b3 = check store.addBooking(
        frank, room.id, utc("2026-12-10T14:00:00Z"), utc("2026-12-10T15:00:00Z"), createdAt);
    _ = check store.cancelBooking(b3.id, frank);

    http:Response studentDenied = check api->get("/reports/usage?from=2026-12-10&to=2026-12-10",
        loggedInAs(aliceDetails));
    test:assertEquals(studentDenied.statusCode, 403);

    http:Response badDates = check api->get("/reports/usage?from=2026-12-12&to=2026-12-10",
        loggedInAs(adminDetails));
    test:assertEquals(badDates.statusCode, 400);

    UsageReport report = check api->/reports/usage('from = "2026-12-10", to = "2026-12-10",
        headers = loggedInAs(adminDetails));
    test:assertEquals(report.'from, "2026-12-10");
    test:assertEquals(report.to, "2026-12-10");
    test:assertTrue(report.checkedInCount >= 1);
    test:assertTrue(report.noShowCount >= 1);
    test:assertTrue(report.cancelledCount >= 1);
    test:assertTrue(report.noShowRate > 0d);

    RoomUsage[] matchingRooms = from RoomUsage r in report.rooms
        where r.roomId == room.id
        select r;
    test:assertEquals(matchingRooms.length(), 1);
    test:assertEquals(matchingRooms[0].bookingCount, 1);
    test:assertEquals(matchingRooms[0].bookedHours, 2.0d);
    test:assertEquals(b2.roomId, room.id);
}
