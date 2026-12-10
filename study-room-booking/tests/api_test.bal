import ballerina/auth;
import ballerina/http;
import ballerina/test;
import ballerina/time;

// Calls the service that `bal test` starts on the port from tests/Config.toml.
final http:Client api = check new (string `http://localhost:${port}/api`);

isolated function loggedInAs(auth:UserDetails user) returns map<string> {
    return {"Authorization": bearer(user)};
}

function tomorrowAt(string hour) returns string {
    string tomorrow = time:utcToString(time:utcAddSeconds(time:utcNow(), 86400)).substring(0, 10);
    return string `${tomorrow}T${hour}:00:00Z`;
}

@test:Config
function testTokenEndpoint() returns error? {
    http:Response wrong = check api->post("/auth/token", (), {"Authorization": basicAuth("alice", "wrong")});
    test:assertEquals(wrong.statusCode, 401);

    Token token = check api->post("/auth/token", (), {"Authorization": basicAuth("alice", "alice@123")});
    Booking[] mine = check api->/bookings/me({"Authorization": "Bearer " + token.token});
    test:assertTrue(mine.every(b => b.username == "alice"));
}

@test:Config
function testOnlyAdminsChangeRooms() returns error? {
    NewRoom newRoom = {name: "API test room", building: "Test block", capacity: 3};
    http:Response noToken = check api->post("/rooms", newRoom);
    test:assertEquals(noToken.statusCode, 401);
    http:Response student = check api->post("/rooms", newRoom, loggedInAs(aliceDetails));
    test:assertEquals(student.statusCode, 403);
    http:Response admin = check api->post("/rooms", newRoom, loggedInAs(adminDetails));
    test:assertEquals(admin.statusCode, 201);

    http:Response anyone = check api->get("/rooms");
    test:assertEquals(anyone.statusCode, 200);
}

@test:Config
function testStudentsSeeOnlyTheirOwnBookings() returns error? {
    Room room = check api->/rooms.post({name: "API booking room", building: "Test block", capacity: 3},
        loggedInAs(adminDetails));
    Booking alicesBooking = check api->/bookings.post(
        {roomId: room.id, startTime: tomorrowAt("10"), endTime: tomorrowAt("11")}, loggedInAs(aliceDetails));
    Booking adminsBooking = check api->/bookings.post(
        {roomId: room.id, startTime: tomorrowAt("12"), endTime: tomorrowAt("13")}, loggedInAs(adminDetails));

    Booking[] alicesList = check api->/bookings/me(loggedInAs(aliceDetails));
    test:assertTrue(alicesList.some(b => b.id == alicesBooking.id));
    test:assertFalse(alicesList.some(b => b.id == adminsBooking.id));

    http:Response studentSeesAll = check api->get("/bookings", loggedInAs(aliceDetails));
    test:assertEquals(studentSeesAll.statusCode, 403);
    Booking[] everyone = check api->/bookings(loggedInAs(adminDetails));
    test:assertTrue(everyone.some(b => b.id == alicesBooking.id) && everyone.some(b => b.id == adminsBooking.id));

    http:Response cancelOthers = check api->delete(string `/bookings/${adminsBooking.id}`, (), loggedInAs(aliceDetails));
    test:assertEquals(cancelOthers.statusCode, 403);
}

@test:Config
function testHealthEndpoint() returns error? {
    HealthStatus health = check api->/health;
    test:assertEquals(health, {status: "ok", database: "up"});
}
