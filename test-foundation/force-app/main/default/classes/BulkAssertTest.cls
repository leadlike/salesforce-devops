@IsTest
private class BulkAssertTest {
    @IsTest
    static void bulkInsertStaysWithinABudgetAndTheOutcomeIsCountedExactly() {
        List<Account> records = TestDataFactory.accounts(200, new Map<String, Object>{ 'Name' => 'BulkAssertProbe {n}' }, false);

        Test.startTest();
        BulkAssert.Snapshot before = BulkAssert.snapshot();
        insert records;
        // Generous on purpose: this tests the helper, not the org's automation, which may add DML of its own.
        BulkAssert.assertWithin(before, new BulkAssert.Budget().maxDmlStatements(20).maxDmlRows(2000));
        Test.stopTest();

        BulkAssert.assertCount('Account', 'Name LIKE \'BulkAssertProbe%\'', 200);
    }

    @IsTest
    static void dmlBudgetBreachIsDetected() {
        Test.startTest();
        BulkAssert.Snapshot before = BulkAssert.snapshot();
        insert TestDataFactory.accounts(1, null, false);
        try {
            BulkAssert.assertWithin(before, new BulkAssert.Budget().maxDmlStatements(0));
            Assert.fail('One DML statement must breach a budget of zero.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('DML statements used'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void queryInsideALoopExceedsTheQueryBudget() {
        Test.startTest();
        BulkAssert.Snapshot before = BulkAssert.snapshot();
        Integer seen = 0;
        // Deliberate anti-pattern: this probe needs six queries to prove that the budget detects them.
        for (Integer i = 0; i < 6; i++) {
            seen += [SELECT COUNT() FROM Account]; // NOPMD - intentional SOQL in a loop
        }
        Assert.isTrue(seen >= 0);
        try {
            BulkAssert.assertWithin(before, new BulkAssert.Budget().maxQueries(5));
            Assert.fail('Six queries must breach a budget of five.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('SOQL queries used 6'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void unsetBudgetEntriesAreNotChecked() {
        Test.startTest();
        BulkAssert.Snapshot before = BulkAssert.snapshot();
        Integer accounts = [SELECT COUNT() FROM Account];

        BulkAssert.assertWithin(before, new BulkAssert.Budget().maxDmlStatements(0));
        Test.stopTest();

        Assert.isNotNull(accounts);
    }

    @IsTest
    static void assertCountFailsOnAMismatch() {
        TestDataFactory.accounts(2, new Map<String, Object>{ 'Name' => 'CountMismatch {n}' }, true);

        try {
            BulkAssert.assertCount('Account', 'Name LIKE \'CountMismatch%\'', 3);
            Assert.fail('Expected 3 but 2 exist.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('Unexpected row count'), e.getMessage());
        }
    }

    @IsTest
    static void assertAllFieldEqualsDetectsOneDeviatingRecord() {
        List<Account> records = TestDataFactory.accounts(3, new Map<String, Object>{ 'Description' => 'done' }, false);
        records[1].Description = 'pending';

        try {
            BulkAssert.assertAllFieldEquals(records, 'Description', 'done');
            Assert.fail('One record deviates.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('#1=pending'), e.getMessage());
        }
    }

    @IsTest
    static void assertAllFieldEqualsAcceptsAUniformBatch() {
        List<Account> records = TestDataFactory.accounts(3, new Map<String, Object>{ 'Description' => 'done' }, false);

        BulkAssert.assertAllFieldEquals(records, 'Description', 'done');
    }

    @IsTest
    static void emptyBatchIsNotAcceptedAsProof() {
        try {
            BulkAssert.assertAllFieldEquals(new List<Account>(), 'Description', 'x');
            Assert.fail('An empty batch must not pass.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('empty batch'), e.getMessage());
        }
    }
}
