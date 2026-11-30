/**
 * Raised by the test helpers when an org constraint prevents a test fixture from being built
 * (missing profile, incompatible permission set, validation rule, ...). The message always
 * names what was attempted so the failing test is diagnosable without a debug log.
 */
@IsTest
public class TestDataException extends Exception {
}
