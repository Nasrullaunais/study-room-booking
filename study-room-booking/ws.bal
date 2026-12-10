import ballerina/websocket;

configurable int wsPort = 9096;

public type AvailabilityEvent readonly & record {|
    string event;
    int roomId;
    string date;
|};

isolated class AvailabilityHub {
    private map<websocket:Caller> clients = {};

    isolated function addClient(websocket:Caller caller) {
        lock {
            self.clients[caller.getConnectionId()] = caller;
        }
    }

    isolated function removeClient(websocket:Caller caller) {
        lock {
            _ = self.clients.removeIfHasKey(caller.getConnectionId());
        }
    }

    isolated function broadcast(AvailabilityEvent event) {
        string payload = event.toJsonString();
        string[] ids = [];
        lock {
            ids = self.clients.keys().clone();
        }
        foreach string id in ids {
            websocket:Caller? caller = ();
            lock {
                caller = self.clients[id];
            }
            if caller is websocket:Caller {
                websocket:Error? writeResult = caller->writeTextMessage(payload);
                if writeResult is websocket:Error {
                    lock {
                        _ = self.clients.removeIfHasKey(id);
                    }
                }
            }
        }
    }
}

final AvailabilityHub availabilityHub = new;

isolated function notifyAvailability(string event, int roomId, string date) {
    availabilityHub.broadcast({event, roomId, date});
}

service /availability on new websocket:Listener(wsPort) {
    resource function get .() returns websocket:Service {
        return new AvailabilitySocket();
    }
}

isolated service class AvailabilitySocket {
    *websocket:Service;

    remote function onOpen(websocket:Caller caller) {
        availabilityHub.addClient(caller);
    }

    remote function onClose(websocket:Caller caller, int statusCode, string reason) {
        availabilityHub.removeClient(caller);
    }

    remote function onError(websocket:Caller caller, error err) {
        availabilityHub.removeClient(caller);
    }
}
