@IsTest
private class TestCheckTest {
    @IsTest
    static void passingChecksDoNotThrow() {
        TestCheck.isTrue(true, 'true');
        TestCheck.isFalse(false, 'false');
        TestCheck.areEqual(3, 3, 'integers');
        TestCheck.areEqual('Abc', 'Abc', 'strings');
        Assert.isTrue(true);
    }

    @IsTest
    static void failingChecksThrowACatchableExceptionWithTheMessage() {
        try {
            TestCheck.isTrue(false, 'condition was false');
            Assert.fail('isTrue(false) must throw.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('condition was false'), e.getMessage());
        }
        try {
            TestCheck.areEqual(1, 2, 'numbers differ');
            Assert.fail('areEqual(1, 2) must throw.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('numbers differ: Expected: 1, Actual: 2'), e.getMessage());
        }
    }

    @IsTest
    static void stringComparisonIsCaseSensitive() {
        // In Apex 'a' == 'A' is true; a test helper must not inherit that.
        try {
            TestCheck.areEqual('Abc', 'abc', 'case');
            Assert.fail('Strings that differ only by case must not be equal.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('case'), e.getMessage());
        }
    }
}
