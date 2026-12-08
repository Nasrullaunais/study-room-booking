import ballerina/auth;
import ballerina/http;

const STUDENT = "student";
const ADMIN = "admin";

configurable string ldapUrl = "ldap://localhost:1389";
configurable string ldapPassword = ?;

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
isolated function checkPassword(string? authorization) returns User|http:Unauthorized|http:Forbidden {
    if authorization is () {
        return unauthorized("Log in with a username and password");
    }
    auth:UserDetails|http:Unauthorized details = ldapHandler->authenticate(authorization);
    if details is http:Unauthorized {
        return unauthorized("Wrong username or password");
    }
    http:Forbidden? notAllowed = ldapHandler->authorize(details, [STUDENT, ADMIN]);
    if notAllowed is http:Forbidden {
        return forbidden("You need to be a student or an admin");
    }
    string[] scopes = details.scopes ?: [];
    return {username: details.username, isAdmin: scopes.indexOf(ADMIN) != ()};
}
