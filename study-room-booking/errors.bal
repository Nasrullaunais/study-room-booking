import ballerina/http;
import ballerina/log;

# Gives errors made by the HTTP library itself (bad JSON, an unknown path, a login refused by an annotation)
# the same `{"message": "..."}` body as our own errors. The status code stays as it was.
service class ErrorBodyInterceptor {
    *http:ResponseErrorInterceptor;

    remote function interceptResponseError(error err, http:Response res) returns http:Response {
        string message = err.message();
        // Logins refused by an `auth` annotation arrive here with an empty message.
        if err is http:ListenerAuthError {
            message = res.statusCode == 401 ? "Log in first, or check your login details"
                : "You don't have permission to do this";
        } else if res.statusCode >= 500 {
            log:printError("Request failed", err);
            message = "Something went wrong on the server";
        }
        ErrorBody body = {message};
        res.setJsonPayload(body);
        return res;
    }
}

isolated function badRequest(string message) returns http:BadRequest {
    ErrorBody body = {message};
    return {body};
}

isolated function notFound(NotFoundError err) returns http:NotFound {
    ErrorBody body = {message: err.message()};
    return {body};
}

isolated function unauthorized(string message) returns http:Unauthorized {
    ErrorBody body = {message};
    return {body};
}

isolated function forbidden(string message) returns http:Forbidden {
    ErrorBody body = {message};
    return {body};
}

isolated function conflictError(ConflictError err) returns http:Conflict {
    ErrorBody body = {message: err.message()};
    return {body};
}
