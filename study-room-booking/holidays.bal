import ballerina/http;
import ballerina/log;
import ballerina/time;

configurable string holidayApiUrl = "https://date.nager.at";
configurable string holidayCountry = "GB";
configurable decimal holidayTimeoutSeconds = 5;
configurable int holidayMaxRetries = 2;

const decimal HOLIDAY_CACHE_TTL_SECONDS = 86400;

public type Holiday record {
    string date;
    string name;
};

type CachedHolidays readonly & record {|
    Holiday[] holidays;
    time:Utc fetchedAt;
|};

final http:Client holidayClient = check makeHolidayClient();

isolated function makeHolidayClient() returns http:Client|error {
    return new (holidayApiUrl, {
        timeout: holidayTimeoutSeconds,
        retryConfig: {
            count: holidayMaxRetries,
            interval: 1,
            backOffFactor: 2.0,
            statusCodes: [500, 502, 503, 504]
        }
    });
}

isolated class HolidayCache {
    private map<CachedHolidays> entries = {};

    isolated function getHolidays(string year, string country, time:Utc now) returns Holiday[]|error {
        string cacheKey = string `${year}-${country}`;
        lock {
            CachedHolidays? existing = self.entries[cacheKey];
            if existing is CachedHolidays
                    && time:utcDiffSeconds(now, existing.fetchedAt) < HOLIDAY_CACHE_TTL_SECONDS {
                return existing.holidays;
            }
        }
        Holiday[] fetched = check holidayClient->/api/v3/PublicHolidays/[year]/[country];
        CachedHolidays cached = {
            holidays: fetched.cloneReadOnly(),
            fetchedAt: now
        };
        lock {
            self.entries[cacheKey] = cached;
        }
        return cached.holidays;
    }

    isolated function clear() {
        lock {
            self.entries.removeAll();
        }
    }
}

final HolidayCache holidayCache = new;

isolated function findHolidayName(time:Utc startTime, time:Utc now = time:utcNow()) returns string? {
    string date = time:utcToString(startTime).substring(0, 10);
    string year = date.substring(0, 4);
    Holiday[]|error holidays = holidayCache.getHolidays(year, holidayCountry, now);
    if holidays is error {
        log:printWarn("Holiday API unavailable; allowing booking", 'error = holidays, date = date, country = holidayCountry);
        return ();
    }
    return matchHolidayDate(holidays, date);
}

isolated function matchHolidayDate(Holiday[] holidays, string date) returns string? {
    foreach Holiday holiday in holidays {
        if holiday.date == date {
            return holiday.name;
        }
    }
    return ();
}
