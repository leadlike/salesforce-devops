@IsTest
private class HttpMockRouterTest {
    private static HttpResponse send(String method, String endpoint, String body) {
        HttpRequest request = new HttpRequest();
        request.setMethod(method);
        request.setEndpoint(endpoint);
        if (body != null) {
            request.setBody(body);
        }
        return new Http().send(request);
    }

    @IsTest
    static void routesByMethodAndEndpoint() {
        HttpMockRouter mock = new HttpMockRouter();
        mock.route('GET', '/v1/items', HttpMockRouter.json(200, new Map<String, Object>{ 'n' => 1 }));
        mock.route('POST', '/v1/items', HttpMockRouter.json(201, new Map<String, Object>{ 'created' => true }));
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        HttpResponse read = send('GET', 'https://api.example.com/v1/items', null);
        HttpResponse write = send('POST', 'https://api.example.com/v1/items', '{}');
        Test.stopTest();

        Assert.areEqual(200, read.getStatusCode());
        Assert.areEqual(201, write.getStatusCode());
        Assert.areEqual(1, mock.callsTo('POST', '/v1/items').size());
        mock.assertNoUnmatched();
    }

    @IsTest
    static void routesOnRequestBodyContent() {
        HttpMockRouter mock = new HttpMockRouter();
        mock.route('POST', '/pay', 'KEY-A', new List<HttpMockRouter.MockResponse>{ HttpMockRouter.json(200, 'a') });
        mock.route('POST', '/pay', 'KEY-B', new List<HttpMockRouter.MockResponse>{ HttpMockRouter.httpError(409) });
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        HttpResponse first = send('POST', 'https://api.example.com/pay', '{"key":"KEY-A"}');
        HttpResponse second = send('POST', 'https://api.example.com/pay', '{"key":"KEY-B"}');
        Test.stopTest();

        Assert.areEqual(200, first.getStatusCode());
        Assert.areEqual(409, second.getStatusCode(), 'Body-based routing must distinguish idempotency keys.');
    }

    @IsTest
    static void sequenceModelsRetriesAndRepeatsTheLastResponse() {
        HttpMockRouter mock = new HttpMockRouter();
        mock.route(
            'GET',
            '/flaky',
            new List<HttpMockRouter.MockResponse>{ HttpMockRouter.httpError(500), HttpMockRouter.httpError(503), HttpMockRouter.json(200, 'ok') }
        );
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        List<Integer> codes = new List<Integer>();
        for (Integer i = 0; i < 4; i++) {
            codes.add(send('GET', 'https://api.example.com/flaky', null).getStatusCode());
        }
        Test.stopTest();

        Assert.areEqual(new List<Integer>{ 500, 503, 200, 200 }, codes);
    }

    @IsTest
    static void malformedJsonIsReturnedAsReceived() {
        HttpMockRouter mock = new HttpMockRouter();
        mock.route('GET', '/bad', HttpMockRouter.malformedJson(200));
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        HttpResponse response = send('GET', 'https://api.example.com/bad', null);
        Test.stopTest();

        Assert.areEqual(200, response.getStatusCode());
        try {
            JSON.deserializeUntyped(response.getBody());
            Assert.fail('The body must not be parseable.');
        } catch (JSONException e) {
            Assert.isNotNull(e.getMessage());
        }
    }

    @IsTest
    static void calloutExceptionIsThrownToTheCaller() {
        HttpMockRouter mock = new HttpMockRouter();
        mock.route('GET', '/down', HttpMockRouter.calloutException('Read timed out'));
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        try {
            send('GET', 'https://api.example.com/down', null);
            Assert.fail('A simulated network failure must surface as CalloutException.');
        } catch (CalloutException e) {
            Assert.areEqual('Read timed out', e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void regexEndpointPatternsAreSupported() {
        HttpMockRouter mock = new HttpMockRouter();
        mock.route('GET', 'regex:/v[0-9]+/ping$', HttpMockRouter.json(200, 'pong'));
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        HttpResponse response = send('GET', 'https://api.example.com/v7/ping', null);
        Test.stopTest();

        Assert.areEqual(200, response.getStatusCode());
    }

    @IsTest
    static void unmatchedRequestsAreRecordedAndFailTheAssertion() {
        HttpMockRouter mock = new HttpMockRouter();
        mock.route('GET', '/known', HttpMockRouter.json(200, 'x'));
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        try {
            send('GET', 'https://api.example.com/unknown', null);
            Assert.fail('An unrouted request must throw.');
        } catch (HttpMockRouter.UnmatchedRequestException e) {
            Assert.isTrue(e.getMessage().contains('/unknown'));
        }
        Test.stopTest();

        try {
            mock.assertNoUnmatched();
            Assert.fail('assertNoUnmatched must fail when a request had no route.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('/unknown'));
        }
    }

    @IsTest
    static void routeWithoutResponsesIsRejected() {
        try {
            new HttpMockRouter().route('GET', '/x', new List<HttpMockRouter.MockResponse>());
            Assert.fail('Empty response list must be rejected.');
        } catch (IllegalArgumentException e) {
            Assert.isNotNull(e.getMessage());
        }
    }
}
