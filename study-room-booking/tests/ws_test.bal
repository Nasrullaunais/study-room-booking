import ballerina/lang.runtime;
import ballerina/test;
import ballerina/websocket;

@test:Config
function testWebSocketBroadcastsBookingAndCancellation() returns error? {
    websocket:Client client1 = check new (string `ws://localhost:${wsPort}/availability`);
    websocket:Client client2 = check new (string `ws://localhost:${wsPort}/availability`);
    runtime:sleep(0.1);

    Room room = check api->/rooms.post({name: "Live room", building: "Library", capacity: 4},
        loggedInAs(adminDetails));
    map<string> wsStudent = loggedInAs({username: "ws_student", scopes: [STUDENT]});
    string startTime = tomorrowAt("16");
    string expectedDate = startTime.substring(0, 10);

    Booking booked = check api->/bookings.post(
        {roomId: room.id, startTime, endTime: tomorrowAt("17")}, wsStudent);

    string msg1 = check client1->readTextMessage();
    string msg2 = check client2->readTextMessage();
    AvailabilityEvent expectedBooked = {event: "BOOKED", roomId: room.id, date: expectedDate};
    test:assertEquals(check msg1.fromJsonStringWithType(AvailabilityEvent), expectedBooked);
    test:assertEquals(check msg2.fromJsonStringWithType(AvailabilityEvent), expectedBooked);

    Booking _ = check api->/bookings/[booked.id].delete(headers = wsStudent);

    string cancel1 = check client1->readTextMessage();
    string cancel2 = check client2->readTextMessage();
    AvailabilityEvent expectedCancelled = {event: "CANCELLED", roomId: room.id, date: expectedDate};
    test:assertEquals(check cancel1.fromJsonStringWithType(AvailabilityEvent), expectedCancelled);
    test:assertEquals(check cancel2.fromJsonStringWithType(AvailabilityEvent), expectedCancelled);

    check client1->close();
    check client2->close();
}
