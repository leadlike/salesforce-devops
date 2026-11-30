/**
 * Raised by the TestCheck helpers when a check fails. It is a normal, catchable exception on purpose:
 * Apex cannot catch System.AssertException, so a helper built on Assert.* could never be tested for
 * its own failure path. An uncaught TestCheckException still fails the test, with the same message.
 */
public class TestCheckException extends Exception {
}
