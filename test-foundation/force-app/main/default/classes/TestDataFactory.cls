/**
 * Builds isolated, deterministic test records for Account, Contact, Lead, Opportunity and Case.
 *
 * Design rules
 *  - Never relies on existing org data (no SeeAllData, no hard-coded Ids).
 *  - Fields the object itself requires are populated by default, and so is every other field the org
 *    makes mandatory (required custom field, required at the object level) when its type can be
 *    filled safely: text, picklist (first active value), number, date, email, url, phone. A required
 *    lookup gets a parent record when the records are inserted. Validation rules, duplicate rules and
 *    record types cannot be guessed: supply those through `overrides`. Overrides always win over the
 *    generated defaults.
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
            records.add((Account) applyOverrides(fillRequiredFields(record), overrides, i));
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
            records.add((Contact) applyOverrides(fillRequiredFields(record), overrides, i));
        }
        return (List<Contact>) finish(records, doInsert);
    }

    // ------------------------------------------------------------------- Lead

    public static List<Lead> leads(Integer count, Map<String, Object> overrides, Boolean doInsert) {
        List<Lead> records = new List<Lead>();
        for (Integer i = 1; i <= count; i++) {
            Integer n = nextSequence();
            Lead record = new Lead(LastName = 'TF Lead ' + n, Company = 'TF Company ' + n, Email = 'tf.lead.' + n + '@example.com');
            records.add((Lead) applyOverrides(fillRequiredFields(record), overrides, i));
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
            records.add((Opportunity) applyOverrides(fillRequiredFields(record), overrides, i));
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
            records.add((Case) applyOverrides(fillRequiredFields(record), overrides, i));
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

    private static final Map<String, List<Schema.SObjectField>> REQUIRED_FIELDS = new Map<String, List<Schema.SObjectField>>();

    /**
     * Fills every field that the org requires on create and that the record has not set yet.
     * "Required" means createable, not nillable and not defaulted by the platform. Lookups and
     * unsupported types are skipped, so an insert can still fail; the error then names the field.
     */
    public static SObject fillRequiredFields(SObject record) {
        for (Schema.SObjectField field : requiredFields(record.getSObjectType())) {
            Schema.DescribeFieldResult describe = field.getDescribe();
            if (record.get(field) != null) {
                continue;
            }
            Object value = defaultValue(describe);
            if (value != null) {
                record.put(field, value);
            }
        }
        return record;
    }

    private static List<Schema.SObjectField> requiredFields(Schema.SObjectType objectType) {
        String key = String.valueOf(objectType);
        if (!REQUIRED_FIELDS.containsKey(key)) {
            List<Schema.SObjectField> found = new List<Schema.SObjectField>();
            for (Schema.SObjectField field : objectType.getDescribe().fields.getMap().values()) {
                Schema.DescribeFieldResult describe = field.getDescribe();
                if (describe.isCreateable() && !describe.isNillable() && !describe.isDefaultedOnCreate()) {
                    found.add(field);
                }
            }
            REQUIRED_FIELDS.put(key, found);
        }
        return REQUIRED_FIELDS.get(key);
    }

    private static Object defaultValue(Schema.DescribeFieldResult describe) {
        Schema.DisplayType type = describe.getType();
        if (type == Schema.DisplayType.STRING || type == Schema.DisplayType.TEXTAREA) {
            String text = 'TF ' + describe.getName();
            return text.length() > describe.getLength() ? text.substring(0, describe.getLength()) : text;
        }
        if (type == Schema.DisplayType.PICKLIST || type == Schema.DisplayType.MULTIPICKLIST) {
            for (Schema.PicklistEntry entry : describe.getPicklistValues()) {
                if (entry.isActive()) {
                    return entry.getValue();
                }
            }
            return null;
        }
        if (type == Schema.DisplayType.EMAIL) {
            return 'tf.required@example.com';
        }
        if (type == Schema.DisplayType.URL) {
            return 'https://example.com';
        }
        if (type == Schema.DisplayType.PHONE) {
            return '555-0100';
        }
        if (type == Schema.DisplayType.INTEGER) {
            return 1;
        }
        if (type == Schema.DisplayType.DOUBLE || type == Schema.DisplayType.CURRENCY || type == Schema.DisplayType.PERCENT) {
            return 1;
        }
        if (type == Schema.DisplayType.DATE) {
            return Date.today();
        }
        if (type == Schema.DisplayType.DATETIME) {
            return Datetime.now();
        }
        return null;
    }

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
            resolveRequiredLookups(records, 0);
            insertOrExplain(records);
        }
        return records;
    }

    private static final Integer MAX_PARENT_DEPTH = 3;

    /**
     * Required lookups cannot be generated like a text field: they need a parent record. When the records
     * are about to be inserted, each unset required lookup gets one shared parent, built and inserted with
     * the same rules (required fields filled, its own required lookups resolved, up to 3 levels).
     * A lookup to User gets the running user. A lookup that cannot be resolved is left unset, so the insert
     * error names it and the test supplies it through overrides.
     */
    private static void resolveRequiredLookups(List<SObject> records, Integer depth) {
        if (records.isEmpty() || depth >= MAX_PARENT_DEPTH) {
            return;
        }
        Schema.SObjectType recordType = records[0].getSObjectType();
        for (Schema.SObjectField field : requiredFields(recordType)) {
            Schema.DescribeFieldResult describe = field.getDescribe();
            if (describe.getType() != Schema.DisplayType.REFERENCE || records[0].get(field) != null) {
                continue;
            }
            List<Schema.SObjectType> targets = describe.getReferenceTo();
            Id parentId = null;
            if (targets.size() == 1 && targets[0] == User.SObjectType) {
                parentId = UserInfo.getUserId();
            } else if (targets.size() == 1 && targets[0] != recordType) {
                SObject parent = fillRequiredFields(targets[0].newSObject());
                List<SObject> parents = new List<SObject>{ parent };
                resolveRequiredLookups(parents, depth + 1);
                insertOrExplain(parents);
                parentId = parent.Id;
            }
            if (parentId != null) {
                for (SObject record : records) {
                    record.put(field, parentId);
                }
            }
        }
    }

    private static void insertOrExplain(List<SObject> records) {
        String typeName = records.isEmpty() ? 'records' : String.valueOf(records[0].getSObjectType());
        List<Database.SaveResult> results = Database.insert(records, false);
        List<String> failures = new List<String>();
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                failures.add('row ' + (i + 1) + ': ' + results[i].getErrors()[0].getMessage());
            }
        }
        if (!failures.isEmpty()) {
            throw new TestDataException(
                'Insert of ' + typeName + ' failed. This is an org constraint (validation rule, required field, '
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
