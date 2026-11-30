/**
 * Raised by the test helpers when an org constraint prevents a test fixture from being built
 * (missing profile, incompatible permission set, validation rule, ...). The message always
 * names what was attempted so the failing test is diagnosable without a debug log.
 *
 * Not annotated @IsTest on purpose: the platform refuses that annotation on exception classes.
 * It has no executable lines, so it does not affect coverage.
 */
public class TestDataException extends Exception {
}
