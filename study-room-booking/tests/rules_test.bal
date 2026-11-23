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
