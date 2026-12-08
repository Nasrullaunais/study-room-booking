import ballerina/test;
import ballerina/time;
import study_room_booking.db;

// `TIME ZONE=UTC` stops H2 from shifting saved times by this computer's time zone.
@test:Mock {functionName: "initDbClient"}
isolated function initTestDbClient() returns db:Client|error {
    return test:mock(db:Client, check new db:H2Client("jdbc:h2:./test;TIME ZONE=UTC", "sa", ""));
}

@test:BeforeSuite
function createTestTables() returns error? {
    check db:setupTestDB();
}

@test:AfterSuite
function dropTestTables() returns error? {
    check db:cleanupTestDB();
}

final User alice = {username: "alice", isAdmin: false};
final User bob = {username: "bob", isAdmin: false};

isolated function utc(string text) returns time:Utc {
    return checkpanic time:utcFromString(text);
}

function newTestRoom() returns Room|error {
    return store.addRoom({name: "Test room", building: "Test block", capacity: 4});
}

@test:Config
function testRooms() returns error? {
    Room room = check store.addRoom({name: "Big hall", building: "Test block", capacity: 40, hasScreen: true});
    test:assertEquals(check store.getRoom(room.id), room);
    test:assertTrue((check store.listRooms(30)).some(r => r.id == room.id));
    test:assertFalse((check store.listRooms(41)).some(r => r.id == room.id));

    Room changed = check store.updateRoom(room.id, {name: "Small hall", building: "Test block", capacity: 10});
    Room expected = {id: room.id, name: "Small hall", building: "Test block", capacity: 10, hasScreen: false};
    test:assertEquals(changed, expected);
    test:assertTrue(store.getRoom(99999) is NotFoundError);
    test:assertTrue(store.updateRoom(99999, {name: "x", building: "y", capacity: 1}) is NotFoundError);
}

@test:Config
function testBookingTimesAreSavedUnchanged() returns error? {
    Room room = check newTestRoom();
    _ = check store.addBooking(alice, room.id, utc("2026-12-01T10:00:00Z"), utc("2026-12-01T11:30:00Z"), testNow);
    DaySlots slots = check store.availability(room.id, utc("2026-12-01T00:00:00Z"));
    test:assertEquals(slots.booked, [{startTime: "2026-12-01T10:00:00Z", endTime: "2026-12-01T11:30:00Z"}]);
}

@test:Config
function testOverlappingBookingIsRefused() returns error? {
    Room room = check newTestRoom();
    _ = check store.addBooking(alice, room.id, utc("2026-12-01T10:00:00Z"), utc("2026-12-01T11:00:00Z"), testNow);
    Booking|error clash =
        store.addBooking(bob, room.id, utc("2026-12-01T10:30:00Z"), utc("2026-12-01T11:30:00Z"), testNow);
    test:assertTrue(clash is ConflictError);
    _ = check store.addBooking(bob, room.id, utc("2026-12-01T11:00:00Z"), utc("2026-12-01T12:00:00Z"), testNow);
}

@test:Config
function testStudentBookingLimit() returns error? {
    Room room = check newTestRoom();
    User carol = {username: "carol", isAdmin: false};
    _ = check store.addBooking(carol, room.id, utc("2026-12-01T08:00:00Z"), utc("2026-12-01T09:00:00Z"), testNow);
    _ = check store.addBooking(carol, room.id, utc("2026-12-01T09:00:00Z"), utc("2026-12-01T10:00:00Z"), testNow);
    Booking|error third =
        store.addBooking(carol, room.id, utc("2026-12-01T10:00:00Z"), utc("2026-12-01T11:00:00Z"), testNow);
    test:assertTrue(third is ConflictError);
}

@test:Config
function testBookingUnknownRoom() {
    Booking|error booking =
        store.addBooking(alice, 99999, utc("2026-12-01T10:00:00Z"), utc("2026-12-01T11:00:00Z"), testNow);
    test:assertTrue(booking is NotFoundError);
}

@test:Config
function testCancelBooking() returns error? {
    Room room = check newTestRoom();
    Booking booking =
        check store.addBooking(alice, room.id, utc("2026-12-01T14:00:00Z"), utc("2026-12-01T15:00:00Z"), testNow);
    test:assertTrue(store.cancelBooking(booking.id, bob) is ForbiddenError);

    Booking cancelled = check store.cancelBooking(booking.id, alice);
    test:assertEquals(cancelled.status, CANCELLED);
    test:assertTrue(store.cancelBooking(booking.id, alice) is ConflictError);
    test:assertTrue(store.cancelBooking(99999, alice) is NotFoundError);
    // The cancelled slot can be booked again.
    _ = check store.addBooking(bob, room.id, utc("2026-12-01T14:00:00Z"), utc("2026-12-01T15:00:00Z"), testNow);
}

@test:Config
function testRemoveRoom() returns error? {
    Room room = check newTestRoom();
    User admin = {username: "admin1", isAdmin: true};
    Booking booking =
        check store.addBooking(admin, room.id, utc("2026-12-01T16:00:00Z"), utc("2026-12-01T17:00:00Z"), testNow);
    test:assertTrue(store.removeRoom(room.id, testNow) is ConflictError);

    _ = check store.cancelBooking(booking.id, admin);
    check store.removeRoom(room.id, testNow);
    test:assertTrue(store.getRoom(room.id) is NotFoundError);
    test:assertTrue(store.cancelBooking(booking.id, admin) is NotFoundError);
    test:assertTrue(store.removeRoom(room.id, testNow) is NotFoundError);
}
