import ballerina/http;

isolated table<Room> key(id) rooms = table [
    {id: 1, name: "Library L2-04", building: "Main Library", capacity: 6, hasScreen: true},
    {id: 2, name: "Library L3-01", building: "Main Library", capacity: 2, hasScreen: false},
    {id: 3, name: "Science S1-12", building: "Science Block", capacity: 10, hasScreen: true}
];

service /api on new http:Listener(9090) {
    resource function get rooms(int? minCapacity) returns Room[] {
        lock {
            Room[] result = from Room r in rooms
                where minCapacity is () || r.capacity >= minCapacity
                select r;
            return result.clone();
        }
    }

    resource function get rooms/[int id]() returns Room|http:NotFound {
        lock {
            Room? room = rooms[id];
            if room is () {
                return http:NOT_FOUND;
            }
            return room.clone();
        }
    }
}
