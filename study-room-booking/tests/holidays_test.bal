import ballerina/http;
import ballerina/test;

@test:Mock {functionName: "makeHolidayClient"}
isolated function fakeHolidayClient() returns http:Client|error {
    http:Client fake = test:mock(http:Client);
    Holiday[] holidays = [
        {date: "2026-12-25", name: "Christmas Day"},
        {date: "2027-01-01", name: "New Year's Day"}
    ];
    test:prepare(fake).whenResource("::path").onMethod("get").thenReturn(holidays);
    return fake;
}

@test:Config
function testHolidayIsBlocked() {
    holidayCache.clear();
    string? christmas = findHolidayName(utc("2026-12-25T10:00:00Z"), utc("2026-12-01T00:00:00Z"));
    test:assertEquals(christmas, "Christmas Day");

    string? normalDay = findHolidayName(utc("2026-12-24T10:00:00Z"), utc("2026-12-01T00:00:00Z"));
    test:assertEquals(normalDay, ());
}

@test:Config
function testHolidayBookingReturnsBadRequest() returns error? {
    holidayCache.clear();
    Room room = check api->/rooms.post({name: "Holiday test room", building: "Test block", capacity: 4},
        loggedInAs(adminDetails));
    http:Response res = check api->post("/bookings", {
        roomId: room.id,
        startTime: "2026-12-25T10:00:00Z",
        endTime: "2026-12-25T11:00:00Z"
    }, loggedInAs(aliceDetails));
    test:assertEquals(res.statusCode, 400);
    json body = check res.getJsonPayload();
    string message = check body.message;
    test:assertTrue(message.includes("Christmas Day"));
}

@test:Config
function testHolidayCacheReusesWithinDay() returns error? {
    holidayCache.clear();
    Holiday[] first = check holidayCache.getHolidays("2026", "GB", utc("2026-12-01T08:00:00Z"));
    Holiday[] second = check holidayCache.getHolidays("2026", "GB", utc("2026-12-01T20:00:00Z"));
    test:assertEquals(first, second);
}
