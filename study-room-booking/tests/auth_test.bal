import ballerina/auth;
import ballerina/http;
import ballerina/test;

final auth:UserDetails & readonly aliceDetails = {username: "alice", scopes: [STUDENT]};
final auth:UserDetails & readonly adminDetails = {username: "admin1", scopes: [ADMIN]};
final auth:UserDetails & readonly carolDetails = {username: "carol", scopes: []};

// A fake LDAP: it knows three users, and refuses every other username and password.
@test:Mock {functionName: "initLdapHandler"}
isolated function initFakeLdapHandler() returns http:ListenerLdapUserStoreBasicAuthHandler {
    http:ListenerLdapUserStoreBasicAuthHandler fake = test:mock(http:ListenerLdapUserStoreBasicAuthHandler);
    test:prepare(fake).when("authenticate").thenReturn(<http:Unauthorized>{});
    test:prepare(fake).when("authenticate").withArguments(basicAuth("alice", "alice@123")).thenReturn(aliceDetails);
    test:prepare(fake).when("authenticate").withArguments(basicAuth("admin1", "admin1@123")).thenReturn(adminDetails);
    test:prepare(fake).when("authenticate").withArguments(basicAuth("carol", "carol@123")).thenReturn(carolDetails);
    test:prepare(fake).when("authorize").thenReturn(());
    test:prepare(fake).when("authorize").withArguments(carolDetails, <string[]>[STUDENT, ADMIN]).thenReturn(<http:Forbidden>{});
    return fake;
}

isolated function basicAuth(string username, string password) returns string {
    return "Basic " + string `${username}:${password}`.toBytes().toBase64();
}

@test:Config
function testNoLoginIsUnauthorized() {
    test:assertTrue(checkPassword(()) is http:Unauthorized);
}

@test:Config
function testWrongPasswordIsUnauthorized() {
    test:assertTrue(checkPassword(basicAuth("alice", "wrong")) is http:Unauthorized);
}

@test:Config
function testUserWithoutGroupIsForbidden() {
    test:assertTrue(checkPassword(basicAuth("carol", "carol@123")) is http:Forbidden);
}

@test:Config
function testStudentAndAdminLogIn() {
    test:assertEquals(checkPassword(basicAuth("alice", "alice@123")), <User>{username: "alice", isAdmin: false});
    test:assertEquals(checkPassword(basicAuth("admin1", "admin1@123")), <User>{username: "admin1", isAdmin: true});
}
