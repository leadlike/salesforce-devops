@IsTest
private class AsyncTestSupportTest {
    private static final String PREFIX = 'AsyncProbe';

    // Probe jobs: each one writes a marker so the tests assert on an outcome, not on "it ran".
    private class MarkQueueable implements Queueable {
        public void execute(QueueableContext context) {
            List<Account> targets = [SELECT Id FROM Account WHERE Name LIKE :(PREFIX + '%')];
            for (Account target : targets) {
                target.Description = 'queued';
            }
            update targets;
        }
    }

    private class FailingQueueable implements Queueable {
        public void execute(QueueableContext context) {
            throw new IllegalArgumentException('probe failure');
        }
    }

    private class MarkBatch implements Database.Batchable<SObject> {
        public Database.QueryLocator start(Database.BatchableContext context) {
            return Database.getQueryLocator([SELECT Id FROM Account WHERE Name LIKE :(PREFIX + '%')]);
        }
        public void execute(Database.BatchableContext context, List<SObject> scope) {
            for (SObject record : scope) {
                record.put('Description', 'batched');
            }
            update scope;
        }
        public void finish(Database.BatchableContext context) {
            // Nothing to do: the probe's outcome is written in execute().
        }
    }

    private class MarkSchedulable implements Schedulable {
        public void execute(SchedulableContext context) {
            List<Account> targets = [SELECT Id FROM Account WHERE Name LIKE :(PREFIX + '%')];
            for (Account target : targets) {
                target.Description = 'scheduled';
            }
            update targets;
        }
    }

    private static void seed(Integer count) {
        TestDataFactory.accounts(count, new Map<String, Object>{ 'Name' => PREFIX + ' {n}' }, true);
    }

    private static Integer countWithDescription(String description) {
        return [SELECT COUNT() FROM Account WHERE Name LIKE :(PREFIX + '%') AND Description = :description];
    }

    @IsTest
    static void queueableOutcomeIsVisibleAfterStopTest() {
        seed(10);

        AsyncApexJob job = AsyncTestSupport.runQueueable(new MarkQueueable());

        AsyncTestSupport.assertCompleted(job);
        Assert.areEqual(10, countWithDescription('queued'));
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

        AsyncApexJob job = AsyncTestSupport.executeBatch(new MarkBatch(), 200, 50);

        AsyncTestSupport.assertCompleted(job);
        Assert.areEqual(50, countWithDescription('batched'));
    }

    @IsTest
    static void batchHelperRejectsMoreRecordsThanOneChunk() {
        try {
            AsyncTestSupport.executeBatch(new MarkBatch(), 100, 150);
            Assert.fail('150 records cannot be processed in one chunk of 100.');
        } catch (AssertException e) {
            Assert.isTrue(e.getMessage().contains('more than one chunk'), e.getMessage());
        }
    }

    @IsTest
    static void batchHelperRejectsScopeAboveTheTestLimit() {
        try {
            AsyncTestSupport.executeBatch(new MarkBatch(), 201, 1);
            Assert.fail('A scope above 200 must be rejected.');
        } catch (AssertException e) {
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
        Assert.areEqual(0, countWithDescription('scheduled'), 'Registering must not execute the job body.');
    }

    @IsTest
    static void scheduledLogicIsTestedByExecutingItDirectly() {
        seed(5);

        AsyncTestSupport.executeDirectly(new MarkSchedulable());

        Assert.areEqual(5, countWithDescription('scheduled'));
    }
}
