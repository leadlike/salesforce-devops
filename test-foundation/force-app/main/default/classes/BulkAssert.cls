/**
 * Assertions for bulk behavior: did the business outcome happen for EVERY record, and did the
 * operation stay inside an explicit governor-limit budget?
 *
 * What is deliberately NOT here: CPU-time thresholds. CPU time varies with org load and
 * platform release, so asserting on it makes tests flaky. SOQL and DML counts are deterministic
 * properties of the code and are safe to budget.
 *
 * Typical use inside a test:
 *   Test.startTest();                       // fresh limits
 *   BulkAssert.Snapshot before = BulkAssert.snapshot();
 *   insert records;                         // 200 rows
 *   BulkAssert.assertWithin(before, new BulkAssert.Budget().maxQueries(5).maxDmlStatements(3));
 *   Test.stopTest();
 *   BulkAssert.assertCount('Account', 'Name LIKE \'Bulk%\'', 200);
 */
@IsTest
public class BulkAssert {
    /** Limit counters at one point in time. */
    public class Snapshot {
        public Integer queries;
        public Integer queryRows;
        public Integer dmlStatements;
        public Integer dmlRows;
    }

    /** Maximum consumption since a snapshot. A null limit is simply not checked. */
    public class Budget {
        public Integer queries;
        public Integer queryRows;
        public Integer dmlStatements;
        public Integer dmlRows;

        public Budget maxQueries(Integer value) {
            queries = value;
            return this;
        }
        public Budget maxQueryRows(Integer value) {
            queryRows = value;
            return this;
        }
        public Budget maxDmlStatements(Integer value) {
            dmlStatements = value;
            return this;
        }
        public Budget maxDmlRows(Integer value) {
            dmlRows = value;
            return this;
        }
    }

    public static Snapshot snapshot() {
        Snapshot current = new Snapshot();
        current.queries = Limits.getQueries();
        current.queryRows = Limits.getQueryRows();
        current.dmlStatements = Limits.getDmlStatements();
        current.dmlRows = Limits.getDmlRows();
        return current;
    }

    /** Fails if more than the budgeted resources were consumed since `before`. */
    public static void assertWithin(Snapshot before, Budget budget) {
        Snapshot now = snapshot();
        check('SOQL queries', now.queries - before.queries, budget.queries);
        check('SOQL rows', now.queryRows - before.queryRows, budget.queryRows);
        check('DML statements', now.dmlStatements - before.dmlStatements, budget.dmlStatements);
        check('DML rows', now.dmlRows - before.dmlRows, budget.dmlRows);
    }

    /**
     * Counts records with a dynamic query. `whereClause` is test-authored and must never contain
     * external input (it is concatenated, not bound). Pass null or blank to count all rows.
     */
    public static void assertCount(String objectApiName, String whereClause, Integer expected) {
        String soql = 'SELECT COUNT() FROM ' + String.escapeSingleQuotes(objectApiName);
        if (String.isNotBlank(whereClause)) {
            soql += ' WHERE ' + whereClause;
        }
        Integer actual = Database.countQuery(soql);
        TestCheck.areEqual(expected, actual, 'Unexpected row count for: ' + soql);
    }

    /** Every record must have the same value in the given field: the outcome applied to the whole batch. */
    public static void assertAllFieldEquals(List<SObject> records, String fieldName, Object expected) {
        TestCheck.isFalse(records.isEmpty(), 'No records to check: an empty batch proves nothing.');
        List<String> offenders = new List<String>();
        for (Integer i = 0; i < records.size(); i++) {
            Object actual = records[i].get(fieldName);
            if (actual != expected) {
                offenders.add('#' + i + '=' + actual);
            }
        }
        TestCheck.isTrue(
            offenders.isEmpty(),
            fieldName + ' expected ' + expected + ' on all ' + records.size() + ' records; differing: '
                + String.join(offenders.size() > 10 ? slice(offenders, 10) : offenders, ', ')
        );
    }

    private static void check(String label, Integer used, Integer allowed) {
        if (allowed != null) {
            TestCheck.isTrue(used <= allowed, label + ' used ' + used + ' but the budget is ' + allowed + '. Likely a query/DML inside a loop.');
        }
    }

    private static List<String> slice(List<String> source, Integer size) {
        List<String> part = new List<String>();
        for (Integer i = 0; i < size; i++) {
            part.add(source[i]);
        }
        return part;
    }
}
