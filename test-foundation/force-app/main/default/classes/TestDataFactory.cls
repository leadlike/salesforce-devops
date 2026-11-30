/**
 * Builds isolated, deterministic test records for Account, Contact, Lead, Opportunity and Case.
 *
 * Design rules
 *  - Never relies on existing org data (no SeeAllData, no hard-coded Ids).
 *  - Only the fields that are required by the standard object are populated by default.
 *    Anything an org adds (validation rules, required custom fields, record types) is supplied
 *    through `overrides`, so the factory never has to be edited when the org changes.
 *  - Overrides are applied to every record. A String value may contain the token {n}, which is
 *    replaced by the 1-based record index so values stay unique inside one batch.
 *  - Records are built in memory unless `doInsert` is true. Insert failures are rethrown as a
 *    TestDataException that lists every failing row, which is far easier to read than the raw
 *    DmlException.
 *
 * Insert Users / permission sets with TestUserFactory, not here (Mixed DML).
 */
@IsTest
public class TestDataFactory {
    private static Integer sequence = 0;

    private static Integer nextSequence() {
        sequence++;
        return sequence;
    }

    // ---------------------------------------------------------------- Account

    public static List<Account> accounts(Integer count, Map<String, Object> overrides, Boolean doInsert) {
        List<Account> records = new List<Account>();
        for (Integer i = 1; i <= count; i++) {
            Account record = new Account(Name = 'TF Account ' + nextSequence());
            records.add((Account) applyOverrides(record, overrides, i));
        }
        return (List<Account>) finish(records, doInsert);
    }

    public static Account account(Map<String, Object> overrides, Boolean doInsert) {
        return accounts(1, overrides, doInsert)[0];
    }

    // ---------------------------------------------------------------- Contact

    /** @param accountId optional parent. Pass null to build contacts without an Account. */
    public static List<Contact> contacts(Integer count, Id accountId, Map<String, Object> overrides, Boolean doInsert) {
        List<Contact> records = new List<Contact>();
        for (Integer i = 1; i <= count; i++) {
            Integer n = nextSequence();
            Contact record = new Contact(LastName = 'TF Contact ' + n, Email = 'tf.contact.' + n + '@example.com');
            if (accountId != null) {
                record.AccountId = accountId;
            }
            records.add((Contact) applyOverrides(record, overrides, i));
        }
        return (List<Contact>) finish(records, doInsert);
    }

    // ------------------------------------------------------------------- Lead

    public static List<Lead> leads(Integer count, Map<String, Object> overrides, Boolean doInsert) {
        List<Lead> records = new List<Lead>();
        for (Integer i = 1; i <= count; i++) {
            Integer n = nextSequence();
            Lead record = new Lead(LastName = 'TF Lead ' + n, Company = 'TF Company ' + n, Email = 'tf.lead.' + n + '@example.com');
            records.add((Lead) applyOverrides(record, overrides, i));
        }
        return (List<Lead>) finish(records, doInsert);
    }

    // ------------------------------------------------------------ Opportunity

    /**
     * StageName defaults to the first active, open stage of the org (OpportunityStage), so the
     * factory works whatever the sales process is. CloseDate defaults to 30 days from today.
     */
    public static List<Opportunity> opportunities(Integer count, Id accountId, Map<String, Object> overrides, Boolean doInsert) {
        String stageName = firstOpenOpportunityStage();
        List<Opportunity> records = new List<Opportunity>();
        for (Integer i = 1; i <= count; i++) {
            Opportunity record = new Opportunity(
                Name = 'TF Opportunity ' + nextSequence(),
                StageName = stageName,
                CloseDate = Date.today().addDays(30)
            );
            if (accountId != null) {
                record.AccountId = accountId;
            }
            records.add((Opportunity) applyOverrides(record, overrides, i));
        }
        return (List<Opportunity>) finish(records, doInsert);
    }

    // ------------------------------------------------------------------- Case

    public static List<Case> cases(Integer count, Id accountId, Id contactId, Map<String, Object> overrides, Boolean doInsert) {
        List<Case> records = new List<Case>();
        for (Integer i = 1; i <= count; i++) {
            Case record = new Case(Subject = 'TF Case ' + nextSequence(), Origin = 'Web');
            if (accountId != null) {
                record.AccountId = accountId;
            }
            if (contactId != null) {
                record.ContactId = contactId;
            }
            records.add((Case) applyOverrides(record, overrides, i));
        }
        return (List<Case>) finish(records, doInsert);
    }

    // ----------------------------------------------------------- Record types

    /**
     * Resolves a record type Id from its developer name at run time.
     * Throws if the record type does not exist, so a missing configuration fails loudly
     * instead of silently falling back to the default record type.
     */
    public static Id recordTypeId(Schema.SObjectType objectType, String developerName) {
        Schema.RecordTypeInfo info = objectType.getDescribe().getRecordTypeInfosByDeveloperName().get(developerName);
        if (info == null) {
            throw new TestDataException('Record type ' + developerName + ' not found on ' + objectType + '.');
        }
        return info.getRecordTypeId();
    }

    // -------------------------------------------------------------- Internals

    /** Applies overrides to one record. Exposed for tests of the factory itself. */
    public static SObject applyOverrides(SObject record, Map<String, Object> overrides, Integer index) {
        if (overrides == null) {
            return record;
        }
        for (String fieldName : overrides.keySet()) {
            Object value = overrides.get(fieldName);
            if (value instanceof String) {
                value = ((String) value).replace('{n}', String.valueOf(index));
            }
            try {
                record.put(fieldName, value);
            } catch (Exception e) {
                throw new TestDataException(
                    'Cannot set ' + fieldName + ' on ' + record.getSObjectType() + ': ' + e.getMessage()
                );
            }
        }
        return record;
    }

    private static List<SObject> finish(List<SObject> records, Boolean doInsert) {
        if (doInsert == true) {
            insertOrExplain(records);
        }
        return records;
    }

    private static void insertOrExplain(List<SObject> records) {
        List<Database.SaveResult> results = Database.insert(records, false);
        List<String> failures = new List<String>();
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                failures.add('row ' + (i + 1) + ': ' + results[i].getErrors()[0].getMessage());
            }
        }
        if (!failures.isEmpty()) {
            throw new TestDataException(
                'Insert of ' + records.getSObjectType() + ' failed. This is an org constraint (validation rule, required field, '
                    + 'duplicate rule, trigger): supply the missing values through overrides. ' + String.join(failures, ' | ')
            );
        }
    }

    private static String firstOpenOpportunityStage() {
        List<OpportunityStage> stages = [
            SELECT MasterLabel
            FROM OpportunityStage
            WHERE IsActive = TRUE AND IsClosed = FALSE
            ORDER BY SortOrder
            LIMIT 1
        ];
        if (stages.isEmpty()) {
            throw new TestDataException('No active open OpportunityStage found; pass StageName in overrides.');
        }
        return stages[0].MasterLabel;
    }
}
