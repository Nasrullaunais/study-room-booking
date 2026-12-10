import ballerina/log;
import ballerina/task;
import ballerina/time;

configurable decimal noShowCheckSeconds = 300;
configurable boolean noShowJobEnabled = true;

class NoShowJob {
    *task:Job;

    public function execute() {
        Booking[]|error marked = store.markNoShows(time:utcNow());
        if marked is error {
            log:printError("No-show sweep failed", 'error = marked);
            return;
        }
        if marked.length() > 0 {
            log:printInfo("Marked late bookings as no-show", count = marked.length());
            foreach Booking booking in marked {
                notifyAvailability("NO_SHOW", booking.roomId, booking.startTime.substring(0, 10));
            }
        }
    }
}

function init() returns error? {
    if noShowJobEnabled {
        _ = check task:scheduleJobRecurByFrequency(new NoShowJob(), noShowCheckSeconds);
    }
}
