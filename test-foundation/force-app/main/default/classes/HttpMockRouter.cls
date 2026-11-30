/**
 * Configurable HttpCalloutMock. One instance can serve every callout of a test.
 *
 * Routing: a request is matched on HTTP method, endpoint and (optionally) request body. Routes
 * are evaluated in registration order; the first match wins. An endpoint pattern is a plain
 * "contains" match, or a regular expression when it starts with "regex:".
 *
 * Each route holds one or more responses. Responses are served in order and the LAST one is
 * repeated, which models retry behavior (500, 500, 200) and idempotency (same key twice).
 *
 * A request that matches no route is NOT answered silently: it is recorded and the mock throws
 * an UnmatchedRequestException. Because production code may swallow exceptions, call
 * assertNoUnmatched() at the end of the test.
 *
 * Usage:
 *   HttpMockRouter mock = new HttpMockRouter();
 *   mock.route('POST', '/v1/orders', HttpMockRouter.json(201, new Map<String, Object>{ 'id' => 'o-1' }));
 *   Test.setMock(HttpCalloutMock.class, mock);
 *   // ... run code under test ...
 *   Assert.areEqual(1, mock.callsTo('POST', '/v1/orders').size());
 *   mock.assertNoUnmatched();
 */
@IsTest
public class HttpMockRouter implements HttpCalloutMock {
    public class UnmatchedRequestException extends Exception {
    }

    /** What a route answers. Build with the static factories below. */
    public class MockResponse {
        public Integer statusCode;
        public String status;
        public String body;
        public Map<String, String> headers = new Map<String, String>();
        /** When set, the mock throws a CalloutException instead of returning a response. */
        public String calloutExceptionMessage;
    }

    /** What the code under test sent. */
    public class RecordedCall {
        public String method;
        public String endpoint;
        public String body;
        public Map<String, String> headers = new Map<String, String>();
    }

    private class Route {
        String method;
        String endpointPattern;
        String bodyContains;
        List<MockResponse> responses;
        Integer served = 0;
    }

    private final List<Route> routes = new List<Route>();
    private final List<RecordedCall> calls = new List<RecordedCall>();
    private final List<String> unmatched = new List<String>();

    // ------------------------------------------------------- Response factories

    public static MockResponse json(Integer statusCode, Object payload) {
        MockResponse response = raw(statusCode, JSON.serialize(payload));
        response.headers.put('Content-Type', 'application/json');
        return response;
    }

    public static MockResponse raw(Integer statusCode, String body) {
        MockResponse response = new MockResponse();
        response.statusCode = statusCode;
        response.status = statusText(statusCode);
        response.body = body;
        return response;
    }

    /** A 2xx whose body is not valid JSON: exercises the parser error path of the caller. */
    public static MockResponse malformedJson(Integer statusCode) {
        MockResponse response = raw(statusCode, '{"id": "truncated", ');
        response.headers.put('Content-Type', 'application/json');
        return response;
    }

    public static MockResponse httpError(Integer statusCode) {
        return json(statusCode, new Map<String, Object>{ 'error' => 'simulated ' + statusCode });
    }

    /** Simulates a network failure / timeout: Http.send() throws System.CalloutException. */
    public static MockResponse calloutException(String message) {
        MockResponse response = new MockResponse();
        response.calloutExceptionMessage = message;
        return response;
    }

    // ----------------------------------------------------------------- Routing

    public HttpMockRouter route(String method, String endpointPattern, MockResponse response) {
        return route(method, endpointPattern, null, new List<MockResponse>{ response });
    }

    public HttpMockRouter route(String method, String endpointPattern, List<MockResponse> sequence) {
        return route(method, endpointPattern, null, sequence);
    }

    /** @param bodyContains optional substring the request body must contain (e.g. an idempotency key). */
    public HttpMockRouter route(String method, String endpointPattern, String bodyContains, List<MockResponse> sequence) {
        if (sequence == null || sequence.isEmpty()) {
            throw new IllegalArgumentException('A route needs at least one response.');
        }
        Route entry = new Route();
        entry.method = method == null ? null : method.toUpperCase();
        entry.endpointPattern = endpointPattern;
        entry.bodyContains = bodyContains;
        entry.responses = sequence;
        routes.add(entry);
        return this;
    }

    // ------------------------------------------------------------ HttpCalloutMock

    public HttpResponse respond(HttpRequest request) {
        RecordedCall call = new RecordedCall();
        call.method = request.getMethod() == null ? null : request.getMethod().toUpperCase();
        call.endpoint = request.getEndpoint();
        call.body = request.getBody();
        call.headers.put('Content-Type', request.getHeader('Content-Type'));
        calls.add(call);

        for (Route entry : routes) {
            if (matches(entry, call)) {
                MockResponse chosen = entry.responses[Math.min(entry.served, entry.responses.size() - 1)];
                entry.served++;
                if (chosen.calloutExceptionMessage != null) {
                    throw new CalloutException(chosen.calloutExceptionMessage);
                }
                HttpResponse response = new HttpResponse();
                response.setStatusCode(chosen.statusCode);
                response.setStatus(chosen.status);
                response.setBody(chosen.body);
                for (String name : chosen.headers.keySet()) {
                    response.setHeader(name, chosen.headers.get(name));
                }
                return response;
            }
        }
        String description = call.method + ' ' + call.endpoint;
        unmatched.add(description);
        throw new UnmatchedRequestException('No mock route for ' + description);
    }

    // -------------------------------------------------------------- Inspection

    public List<RecordedCall> allCalls() {
        return calls;
    }

    public List<RecordedCall> callsTo(String method, String endpointPattern) {
        List<RecordedCall> found = new List<RecordedCall>();
        for (RecordedCall call : calls) {
            if ((method == null || call.method == method.toUpperCase()) && endpointMatches(endpointPattern, call.endpoint)) {
                found.add(call);
            }
        }
        return found;
    }

    public void assertNoUnmatched() {
        TestCheck.isTrue(unmatched.isEmpty(), 'Callouts without a mock route: ' + String.join(unmatched, ', '));
    }

    // --------------------------------------------------------------- Internals

    private Boolean matches(Route entry, RecordedCall call) {
        if (entry.method != null && entry.method != call.method) {
            return false;
        }
        if (!endpointMatches(entry.endpointPattern, call.endpoint)) {
            return false;
        }
        return entry.bodyContains == null || (call.body != null && call.body.contains(entry.bodyContains));
    }

    private static Boolean endpointMatches(String endpointPattern, String endpoint) {
        if (endpointPattern == null) {
            return true;
        }
        if (endpoint == null) {
            return false;
        }
        if (endpointPattern.startsWith('regex:')) {
            // The parameter must not be named "pattern": Apex is case-insensitive and it would hide System.Pattern.
            return Pattern.compile(endpointPattern.substringAfter('regex:')).matcher(endpoint).find();
        }
        return endpoint.contains(endpointPattern);
    }

    private static String statusText(Integer code) {
        if (code >= 200 && code < 300) {
            return 'OK';
        }
        if (code >= 400 && code < 500) {
            return 'Client Error';
        }
        return code >= 500 ? 'Server Error' : 'Unknown';
    }
}
