/**
 * Assertions used inside the test helpers (BulkAssert, SecurityAssert, AsyncTestSupport, HttpMockRouter).
 *
 * They throw TestCheckException instead of calling Assert.*, so the helpers' failure behavior can itself
 * be tested with try/catch. In ordinary tests keep using the platform's Assert class directly.
 */
@IsTest
public class TestCheck {
    public static void isTrue(Boolean condition, String message) {
        if (condition != true) {
            throw new TestCheckException(message);
        }
    }

    public static void isFalse(Boolean condition, String message) {
        if (condition != false) {
            throw new TestCheckException(message);
        }
    }

    public static void areEqual(Object expected, Object actual, String message) {
        if (!same(expected, actual)) {
            throw new TestCheckException(message + ': Expected: ' + expected + ', Actual: ' + actual);
        }
    }

    // String == is case-insensitive in Apex; a test helper must compare case-sensitively.
    private static Boolean same(Object expected, Object actual) {
        if (expected instanceof String && actual instanceof String) {
            return ((String) expected).equals((String) actual);
        }
        return expected == actual;
    }
}
