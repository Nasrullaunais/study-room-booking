import ballerina/auth;
import ballerina/http;
import ballerina/jwt;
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
    test:assertEquals(checkPassword(basicAuth("alice", "alice@123")), aliceDetails);
    test:assertEquals(checkPassword(basicAuth("admin1", "admin1@123")), adminDetails);
}

isolated function bearer(auth:UserDetails user) returns string {
    return "Bearer " + checkpanic issueToken(user);
}

@test:Config
function testTokenSaysWhoYouAre() {
    test:assertEquals(checkToken(bearer(aliceDetails)), <User>{username: "alice", isAdmin: false});
    test:assertEquals(checkToken(bearer(adminDetails)), <User>{username: "admin1", isAdmin: true});
}

@test:Config
function testTokenKeepsOnlyOurRoles() returns error? {
    string token = check issueToken({username: "dana", scopes: ["staff", STUDENT, "library"]});
    [jwt:Header, jwt:Payload] [_, payload] = check jwt:decode(token);
    test:assertEquals(payload["scp"], STUDENT);
}

@test:Config
function testBadTokensAreUnauthorized() returns error? {
    test:assertTrue(checkToken(()) is http:Unauthorized);
    test:assertTrue(checkToken("Bearer not.a.token") is http:Unauthorized);
    test:assertTrue(checkToken(basicAuth("alice", "alice@123")) is http:Unauthorized);

    string expired = check jwt:issue({
        issuer: TOKEN_ISSUER,
        audience: TOKEN_AUDIENCE,
        username: "alice",
        expTime: -60,
        customClaims: {scp: STUDENT},
        signatureConfig: {config: {keyFile: privateKeyFile}}
    });
    test:assertTrue(checkToken("Bearer " + expired) is http:Unauthorized);
}

@test:Config
function testTokenWithoutRoleIsForbidden() {
    test:assertTrue(checkToken(bearer(carolDetails)) is http:Forbidden);
}
