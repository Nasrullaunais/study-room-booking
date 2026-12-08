import ballerina/http;
import ballerina/log;

# Gives errors made by the HTTP library itself (bad JSON, a missing header, an unknown path)
# the same `{"message": "..."}` body as our own errors. The status code stays as it was.
service class ErrorBodyInterceptor {
    *http:ResponseErrorInterceptor;

    remote function interceptResponseError(error err, http:Response res) returns http:Response {
        string message = err.message();
        if res.statusCode >= 500 {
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

isolated function forbidden(ForbiddenError err) returns http:Forbidden {
    ErrorBody body = {message: err.message()};
    return {body};
}

isolated function conflictError(ConflictError err) returns http:Conflict {
    ErrorBody body = {message: err.message()};
    return {body};
}
