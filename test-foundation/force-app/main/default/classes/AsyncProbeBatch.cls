/**
 * Probe batch used by AsyncTestSupportTest. It marks matching accounts through Account.Site so the
 * test can assert on an outcome. It is a top-level class because an inner class cannot implement
 * Database.Batchable. It has no test methods, so the gate's discovery lists it as a test utility.
 */
@IsTest
public class AsyncProbeBatch implements Database.Batchable<SObject> {
    private final String prefix;

    public AsyncProbeBatch(String prefix) {
        this.prefix = prefix;
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        String namePattern = prefix + '%';
        return Database.getQueryLocator([SELECT Id FROM Account WHERE Name LIKE :namePattern]);
    }

    public void execute(Database.BatchableContext context, List<SObject> scope) {
        for (SObject record : scope) {
            record.put('Site', 'batched');
        }
        update scope;
    }

    public void finish(Database.BatchableContext context) {
        // Nothing to do: the probe's outcome is written in execute().
    }
}
