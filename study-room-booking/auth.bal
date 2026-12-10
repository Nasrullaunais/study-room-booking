import ballerina/auth;
import ballerina/http;
import ballerina/jwt;
import ballerina/log;

const STUDENT = "student";
const ADMIN = "admin";

const TOKEN_ISSUER = "study-room-booking";
const TOKEN_AUDIENCE = "study-room-booking-api";
const decimal TOKEN_SECONDS = 3600;

configurable string ldapUrl = "ldap://localhost:1389";
configurable string ldapPassword = ?;
configurable string privateKeyFile = "resources/private.key";
configurable string publicCertFile = "resources/public.crt";

# Where users and groups live in LDAP. Group names become the user's scopes, such as "student" or "admin".
final http:LdapUserStoreConfig & readonly ldapConfig = {
    domainName: "university.lk",
    connectionUrl: ldapUrl,
    connectionName: "cn=readonly,dc=university,dc=lk",
    connectionPassword: ldapPassword,
    userSearchBase: "ou=Users,dc=university,dc=lk",
    userEntryObjectClass: "inetOrgPerson",
    userNameAttribute: "uid",
    userNameSearchFilter: "(&(objectClass=inetOrgPerson)(uid=?))",
    userNameListFilter: "(objectClass=inetOrgPerson)",
    groupSearchBase: ["ou=Groups,dc=university,dc=lk"],
    groupEntryObjectClass: "groupOfNames",
    groupNameAttribute: "cn",
    groupNameSearchFilter: "(&(objectClass=groupOfNames)(cn=?))",
    groupNameListFilter: "(objectClass=groupOfNames)",
    membershipAttribute: "member",
    userRolesCacheEnabled: true,
    connectionPoolingEnabled: false,
    connectionTimeout: 5,
    readTimeout: 60
};

final http:ListenerLdapUserStoreBasicAuthHandler ldapHandler = initLdapHandler();

// Creating the handler connects to LDAP, so tests replace this function with a fake.
isolated function initLdapHandler() returns http:ListenerLdapUserStoreBasicAuthHandler {
    return new (ldapConfig);
}

# Checks the username and password in the `Authorization` header against LDAP.
# Only members of the student or admin group get through.
isolated function checkPassword(string? authorization) returns auth:UserDetails|http:Unauthorized|http:Forbidden {
    if authorization is () {
        return unauthorized("Log in with a username and password");
    }
    auth:UserDetails|http:Unauthorized details = ldapHandler->authenticate(authorization);
    if details is http:Unauthorized {
        // The caller only sees "wrong password", but the real reason may be that LDAP can't be reached.
        log:printWarn("Password login refused", reason = details?.body.toString());
        return unauthorized("Wrong username or password");
    }
    http:Forbidden? notAllowed = ldapHandler->authorize(details, [STUDENT, ADMIN]);
    if notAllowed is http:Forbidden {
        return forbidden("You need to be a student or an admin");
    }
    return details;
}

# Makes a signed token that says who the user is and which of our roles they have.
# The roles go in the `scp` claim as one string, such as "admin student".
isolated function issueToken(auth:UserDetails user) returns string|jwt:Error {
    string[] roles = from string scope in user.scopes ?: []
        where scope == STUDENT || scope == ADMIN
        select scope;
    return jwt:issue({
        issuer: TOKEN_ISSUER,
        audience: TOKEN_AUDIENCE,
        username: user.username,
        expTime: TOKEN_SECONDS,
        customClaims: {scp: string:'join(" ", ...roles)},
        signatureConfig: {config: {keyFile: privateKeyFile}}
    });
}

# How the service checks tokens: our name, and the certificate that matches the private key that signs them.
final http:JwtValidatorConfig & readonly jwtConfig = {
    issuer: TOKEN_ISSUER,
    audience: TOKEN_AUDIENCE,
    signatureConfig: {certFile: publicCertFile},
    scopeKey: "scp"
};

final http:ListenerJwtAuthHandler jwtHandler = new (jwtConfig);

# Checks the token in the `Authorization` header. Only students and admins get through.
isolated function checkToken(string? authorization) returns User|http:Unauthorized|http:Forbidden {
    if authorization is () {
        return unauthorized("Log in first: get a token from POST /api/auth/token");
    }
    jwt:Payload|http:Unauthorized payload = jwtHandler.authenticate(authorization);
    if payload !is jwt:Payload {
        return unauthorized("Your token is not valid or has expired. Get a new one from POST /api/auth/token");
    }
    string? username = payload.sub;
    if username is () {
        return unauthorized("Your token doesn't say who you are");
    }
    if jwtHandler.authorize(payload, [STUDENT, ADMIN]) is http:Forbidden {
        return forbidden("You need to be a student or an admin");
    }
    User user = {username, isAdmin: jwtHandler.authorize(payload, ADMIN) is ()};
    return user;
}
