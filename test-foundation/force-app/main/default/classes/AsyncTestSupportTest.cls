@IsTest
private class AsyncTestSupportTest {
    private static final String PREFIX = 'AsyncProbe';

    // Probe jobs: each one writes a marker (Account.Site, a filterable text field) so the tests assert
    // on an outcome, not on "it ran". The Batchable probe is a top-level class: the platform does not
    // allow an inner class to implement Database.Batchable.
    private class MarkQueueable implements Queueable {
        public void execute(QueueableContext context) {
            List<Account> targets = [SELECT Id FROM Account WHERE Name LIKE :(PREFIX + '%')];
            for (Account target : targets) {
                target.Site = 'queued';
            }
            update targets;
        }
    }

    private class FailingQueueable implements Queueable {
        public void execute(QueueableContext context) {
            throw new IllegalArgumentException('probe failure');
        }
    }

    private class MarkSchedulable implements Schedulable {
        public void execute(SchedulableContext context) {
            List<Account> targets = [SELECT Id FROM Account WHERE Name LIKE :(PREFIX + '%')];
            for (Account target : targets) {
                target.Site = 'scheduled';
            }
            update targets;
        }
    }

    private static void seed(Integer count) {
        TestDataFactory.accounts(count, new Map<String, Object>{ 'Name' => PREFIX + ' {n}' }, true);
    }

    private static Integer countWithMarker(String marker) {
        return [SELECT COUNT() FROM Account WHERE Name LIKE :(PREFIX + '%') AND Site = :marker];
    }

    @IsTest
    static void queueableOutcomeIsVisibleAfterStopTest() {
        seed(10);

        AsyncApexJob job = AsyncTestSupport.runQueueable(new MarkQueueable());

        AsyncTestSupport.assertCompleted(job);
        Assert.areEqual(10, countWithMarker('queued'));
    }

    @IsTest
    static void aFailingQueueableIsReportedAsFailedNotCompleted() {
        // The platform may either rethrow the unhandled exception at stopTest() or record the job
        // as Failed. Both are "not completed"; the test accepts either and rejects a silent pass.
        String thrownMessage = null;
        AsyncApexJob job = null;
        try {
            job = AsyncTestSupport.runQueueable(new FailingQueueable());
        } catch (Exception e) {
            thrownMessage = e.getMessage();
        }

        if (thrownMessage != null) {
            Assert.isTrue(thrownMessage.contains('probe failure'), 'Unexpected exception: ' + thrownMessage);
        } else {
            Assert.areNotEqual('Completed', job.Status, 'A failing queueable must not be reported as completed.');
        }
    }

    @IsTest
    static void batchProcessesAllRecordsOfTheSingleTestChunk() {
        seed(50);

        AsyncApexJob job = AsyncTestSupport.executeBatch(new AsyncProbeBatch(PREFIX), 200, 50);

        AsyncTestSupport.assertCompleted(job);
        Assert.areEqual(50, countWithMarker('batched'));
    }

    @IsTest
    static void batchHelperRejectsMoreRecordsThanOneChunk() {
        try {
            AsyncTestSupport.executeBatch(new AsyncProbeBatch(PREFIX), 100, 150);
            Assert.fail('150 records cannot be processed in one chunk of 100.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('more than one chunk'), e.getMessage());
        }
    }

    @IsTest
    static void batchHelperRejectsScopeAboveTheTestLimit() {
        try {
            AsyncTestSupport.executeBatch(new AsyncProbeBatch(PREFIX), 201, 1);
            Assert.fail('A scope above 200 must be rejected.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('200-record limit'), e.getMessage());
        }
    }

    @IsTest
    static void scheduleIsRegisteredAsWaitingWithoutRunningTheBody() {
        seed(5);

        CronTrigger registered = AsyncTestSupport.registerSchedule('AsyncTestSupportProbe', '0 0 3 * * ?', new MarkSchedulable());

        Assert.areEqual('WAITING', registered.State);
        Assert.areEqual('0 0 3 * * ?', registered.CronExpression);
        Assert.areEqual(0, registered.TimesTriggered);
        Assert.areEqual(0, countWithMarker('scheduled'), 'Registering must not execute the job body.');
    }

    @IsTest
    static void scheduledLogicIsTestedByExecutingItDirectly() {
        seed(5);

        AsyncTestSupport.executeDirectly(new MarkSchedulable());

        Assert.areEqual(5, countWithMarker('scheduled'));
    }
}
