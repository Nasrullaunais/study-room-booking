import ballerina/persist as _;
import ballerina/time;
import ballerinax/persist.sql;

public enum BookingStatus {
    CONFIRMED,
    CHECKED_IN,
    CANCELLED,
    NO_SHOW
}

public type Room record {|
    @sql:Generated
    readonly int id;
    string name;
    string building;
    int capacity;
    boolean hasScreen;
    Booking[] bookings;
|};

public type Booking record {|
    @sql:Generated
    readonly int id;
    Room room;
    string username;
    time:Utc startTime;
    time:Utc endTime;
    BookingStatus status;
    time:Utc createdAt;
|};
