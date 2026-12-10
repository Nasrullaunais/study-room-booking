import ballerina/constraint;

public type Room record {|
    readonly int id;
    string name;
    string building;
    int capacity;
    boolean hasScreen;
|};

public type NewRoom record {|
    @constraint:String {minLength: 1, maxLength: 50}
    string name;
    @constraint:String {minLength: 1, maxLength: 50}
    string building;
    @constraint:Int {minValue: 1, maxValue: 50}
    int capacity;
    boolean hasScreen = false;
|};

public type ErrorBody record {|
    string message;
|};

public enum BookingStatus {
    CONFIRMED,
    CHECKED_IN,
    CANCELLED,
    NO_SHOW
}

public type Booking record {|
    readonly int id;
    int roomId;
    string username;
    string startTime;
    string endTime;
    BookingStatus status;
    string createdAt;
|};

public type User readonly & record {|
    string username;
    boolean isAdmin;
|};

public type Token record {|
    string token;
    decimal expiresIn;
|};

public type NewBooking record {|
    int roomId;
    string startTime;
    string endTime;
|};

public type TimeSlot record {|
    string startTime;
    string endTime;
|};

public type DaySlots record {|
    TimeSlot[] booked;
    TimeSlot[] free;
|};

public type Availability record {|
    int roomId;
    string date;
    *DaySlots;
|};

public type RoomUsage record {|
    int roomId;
    string roomName;
    string building;
    int bookingCount;
    decimal bookedHours;
|};

public type UsageSummary record {|
    int totalBookings;
    int confirmedCount;
    int checkedInCount;
    int cancelledCount;
    int noShowCount;
    decimal noShowRate;
|};

public type UsageReport record {|
    string 'from;
    string to;
    RoomUsage[] rooms;
    *UsageSummary;
|};

public type HealthStatus record {|
    string status;
    string database;
|};
