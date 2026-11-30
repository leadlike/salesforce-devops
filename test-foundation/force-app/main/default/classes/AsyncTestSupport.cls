/**
 * Helpers for asynchronous Apex tests, with the platform limits written down next to the code
 * that has to respect them.
 *
 * Platform facts these helpers rely on (verify against current Apex Developer Guide release notes):
 *  - Async work enqueued between Test.startTest() and Test.stopTest() runs synchronously at stopTest().
 *  - Queueable chaining: a queueable started by a test cannot enqueue a second queueable in the
 *    same test unless the chain depth is controlled with AsyncOptions. Test each link of a chain
 *    on its own, calling the link's execute logic directly, rather than trying to run the chain.
 *  - Batch: in a test, Database.executeBatch runs only ONE execute() chunk, so the number of
 *    records must not exceed the scope size (max 200 per chunk). executeBatch() below enforces that.
 *  - Schedulable: System.schedule registers a job but does not run it at the cron time during a
 *    test. Test the schedule registration with registerSchedule() and the logic by calling
 *    execute(null) directly (executeDirectly()).
 */
@IsTest
public class AsyncTestSupport {
    public static final Integer MAX_TEST_BATCH_SCOPE = 200;

    /** Enqueues, runs to completion at stopTest, and returns the finished job. */
    public static AsyncApexJob runQueueable(Queueable job) {
        Id jobId;
        Test.startTest();
        jobId = System.enqueueJob(job);
        Test.stopTest();
        return jobFor(jobId);
    }

    /**
     * Runs a batch in a test. Fails fast if `recordCount` would need more than one chunk, because
     * the second chunk would silently never run and the test would pass on partial work.
     */
    public static AsyncApexJob executeBatch(Database.Batchable<SObject> batch, Integer scopeSize, Integer recordCount) {
        TestCheck.isTrue(
            scopeSize <= MAX_TEST_BATCH_SCOPE,
            'Scope ' + scopeSize + ' exceeds the 200-record limit of one test chunk.'
        );
        TestCheck.isTrue(
            recordCount <= scopeSize,
            recordCount + ' records need more than one chunk of ' + scopeSize + '; a test only runs one chunk. Split the assertion per chunk.'
        );
        Id jobId;
        Test.startTest();
        jobId = Database.executeBatch(batch, scopeSize);
        Test.stopTest();
        return jobFor(jobId);
    }

    /** Registers a schedule and returns its CronTrigger. Does not run the job body. */
    public static CronTrigger registerSchedule(String jobName, String cronExpression, Schedulable job) {
        Id triggerId;
        Test.startTest();
        triggerId = System.schedule(jobName, cronExpression, job);
        Test.stopTest();
        return [SELECT Id, CronExpression, State, TimesTriggered FROM CronTrigger WHERE Id = :triggerId];
    }

    /** Runs the job body immediately, bypassing the scheduler. */
    public static void executeDirectly(Schedulable job) {
        Test.startTest();
        job.execute(null);
        Test.stopTest();
    }

    /** Asserts the job finished cleanly; the message carries the platform's own status detail. */
    public static void assertCompleted(AsyncApexJob job) {
        TestCheck.areEqual('Completed', job.Status, 'Async job ended as ' + job.Status + ': ' + job.ExtendedStatus);
        TestCheck.areEqual(0, job.NumberOfErrors, 'Async job reported errors: ' + job.ExtendedStatus);
    }

    private static AsyncApexJob jobFor(Id jobId) {
        return [SELECT Id, Status, NumberOfErrors, JobItemsProcessed, TotalJobItems, ExtendedStatus FROM AsyncApexJob WHERE Id = :jobId];
    }
}
