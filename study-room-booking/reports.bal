isolated function buildUsageReport(string fromDate, string toDate, Room[] & readonly rooms,
        Booking[] & readonly bookings) returns UsageReport {
    worker roomStatsWorker returns RoomUsage[] {
        return computeRoomUsage(rooms, bookings);
    }
    worker summaryWorker returns UsageSummary {
        return computeUsageSummary(bookings);
    }
    record {|RoomUsage[] rooms; UsageSummary summary;|} stats = wait {
        rooms: roomStatsWorker,
        summary: summaryWorker
    };
    return {
        'from: fromDate,
        to: toDate,
        rooms: stats.rooms,
        ...stats.summary
    };
}
