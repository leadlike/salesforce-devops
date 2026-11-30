/**
 * Explicit CRUD / field-level-security / sharing assertions.
 *
 * Why this class exists: System.runAs(user) changes WHO runs the code, but Apex runs in system
 * mode by default, so a query or DML inside runAs still ignores the user's CRUD and FLS unless the
 * code under test enforces it. A passing runAs test therefore proves nothing about enforcement.
 *
 * Each assertion below names the enforcement mechanism it exercises:
 *  - assertObjectPermissions: schema describe under runAs. Proves what the PROFILE/PERMISSION SETS grant.
 *  - assertFieldPermissions:  field describe under runAs. Proves field-level security as configured.
 *  - assertUserModeQueryBlocked / assertUserModeInsertBlocked: WITH USER_MODE and AccessLevel.USER_MODE.
 *    Prove the PLATFORM enforces the permissions when the code asks it to.
 *  - assertVisibleRecordIds: a query in user mode returns only records the user can see. Proves SHARING.
 *
 * Testing that YOUR code enforces security means calling your code under runAs and asserting the
 * denied result; see templates/SecurityTest.cls.template.
 */
@IsTest
public class SecurityAssert {
    public static void assertObjectPermissions(
        User user,
        Schema.SObjectType objectType,
        Boolean canCreate,
        Boolean canRead,
        Boolean canUpdate,
        Boolean canDelete
    ) {
        System.runAs(user) {
            // Describe inside runAs: the permissions reported belong to the running user.
            Schema.DescribeSObjectResult describe = objectType.getDescribe();
            String name = String.valueOf(objectType);
            TestCheck.areEqual(canCreate, describe.isCreateable(), name + ' create permission');
            TestCheck.areEqual(canRead, describe.isAccessible(), name + ' read permission');
            TestCheck.areEqual(canUpdate, describe.isUpdateable(), name + ' update permission');
            TestCheck.areEqual(canDelete, describe.isDeletable(), name + ' delete permission');
        }
    }

    public static void assertFieldPermissions(User user, Schema.SObjectField field, Boolean canRead, Boolean canEdit) {
        System.runAs(user) {
            Schema.DescribeFieldResult describe = field.getDescribe();
            TestCheck.areEqual(canRead, describe.isAccessible(), describe.getName() + ' read (FLS)');
            TestCheck.areEqual(canEdit, describe.isUpdateable(), describe.getName() + ' edit (FLS)');
        }
    }

    /** The query must be rejected in user mode. `soql` is test-authored static text. */
    public static void assertUserModeQueryBlocked(User user, String soql) {
        Boolean blocked = false;
        System.runAs(user) {
            try {
                Database.query(soql, AccessLevel.USER_MODE);
            } catch (Exception e) {
                blocked = true;
            }
        }
        TestCheck.isTrue(blocked, 'User-mode query should have been blocked for ' + user.Username + ': ' + soql);
    }

    public static void assertUserModeInsertBlocked(User user, SObject record) {
        Boolean blocked = false;
        System.runAs(user) {
            try {
                Database.insert(record, AccessLevel.USER_MODE);
            } catch (Exception e) {
                blocked = true;
            }
        }
        TestCheck.isTrue(blocked, 'User-mode insert should have been blocked for ' + user.Username + ' on ' + record.getSObjectType());
    }

    /**
     * Sharing check: the set of Ids the user can actually query (user mode, with sharing applied)
     * must equal `expectedVisible`. Pass the Ids that SHOULD be visible; any extra or missing Id fails.
     */
    public static void assertVisibleRecordIds(User user, String objectApiName, Set<Id> candidateIds, Set<Id> expectedVisible) {
        Set<Id> visible = new Set<Id>();
        System.runAs(user) {
            String soql = 'SELECT Id FROM ' + String.escapeSingleQuotes(objectApiName) + ' WHERE Id IN :candidateIds';
            for (SObject record : Database.queryWithBinds(soql, new Map<String, Object>{ 'candidateIds' => candidateIds }, AccessLevel.USER_MODE)) {
                visible.add(record.Id);
            }
        }
        TestCheck.areEqual(expectedVisible, visible, 'Visible ' + objectApiName + ' records differ from what sharing should allow.');
    }
}
