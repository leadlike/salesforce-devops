/**
 * Creates test users with a given profile and permission sets.
 *
 * What this class does NOT do (platform limits, by design):
 *  - It cannot create arbitrary permissions. A permission set must already exist in the org
 *    (deployed metadata); tests can assign it, not invent it.
 *  - It does not assign Permission Set Licenses. A permission set that requires a license the
 *    org does not own, or that is incompatible with the profile's user license, is rejected
 *    with a TestDataException that names the permission set.
 *
 * Licenses: test users consume real user licenses. If every license of the profile's type is
 * already assigned, the insert fails; the error says so and the test must use another profile.
 *
 * Mixed DML: User and PermissionSetAssignment are setup objects. Inserting them in the same
 * transaction as business records raises MIXED_DML_OPERATION. Every DML in this class therefore
 * runs inside System.runAs(<current user>), which is the supported way to separate the two.
 * Create users BEFORE the business records of the test, or call this from @TestSetup.
 */
@IsTest
public class TestUserFactory {
    private static Integer sequence = 0;

    /** Names tried in order by anyStandardProfileName(); org-specific, hence a list. */
    private static final List<String> STANDARD_PROFILE_CANDIDATES = new List<String>{
        'Standard User',
        'Minimum Access - Salesforce',
        'Salesforce'
    };

    public static User createUser(String profileName, Set<String> permissionSetNames) {
        return createUser(profileName, permissionSetNames, null);
    }

    /**
     * @param profileName         Profile.Name. Must exist in the org.
     * @param permissionSetNames  PermissionSet.Name values (API names). May be null or empty.
     * @param overrides           User fields to override (e.g. LanguageLocaleKey).
     */
    public static User createUser(String profileName, Set<String> permissionSetNames, Map<String, Object> overrides) {
        Id profileId = profileId(profileName);
        Integer n = nextSequence();
        String unique = String.valueOf(Crypto.getRandomInteger()).replace('-', 'n');
        String alias = ('tf' + n + unique).left(8);

        User user = new User(
            Alias = alias,
            Email = 'tf.user.' + n + '@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'TF User ' + n,
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            TimeZoneSidKey = 'GMT',
            ProfileId = profileId,
            Username = 'tf.' + n + '.' + unique + '.' + UserInfo.getOrganizationId().toLowerCase() + '@example.com'
        );
        if (overrides != null) {
            for (String fieldName : overrides.keySet()) {
                user.put(fieldName, overrides.get(fieldName));
            }
        }

        System.runAs(new User(Id = UserInfo.getUserId())) {
            try {
                insert user;
            } catch (DmlException e) {
                throw new TestDataException(
                    'Cannot create a test user on profile "' + profileName + '": ' + e.getMessage()
                        + ' If this is a license error, the org has no free license of that type: use a profile on another license.'
                );
            }
            assignPermissionSets(user, permissionSetNames);
        }
        return user;
    }

    public static Boolean profileExists(String profileName) {
        return ![SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1].isEmpty();
    }

    /** First existing profile among the usual low-privilege candidates, or throws. */
    public static String anyStandardProfileName() {
        for (String candidate : STANDARD_PROFILE_CANDIDATES) {
            if (profileExists(candidate)) {
                return candidate;
            }
        }
        throw new TestDataException(
            'None of the profiles ' + STANDARD_PROFILE_CANDIDATES + ' exist in this org; pass an explicit profile name.'
        );
    }

    // -------------------------------------------------------------- Internals

    private static Integer nextSequence() {
        sequence++;
        return sequence;
    }

    private static Id profileId(String profileName) {
        List<Profile> profiles = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1];
        if (profiles.isEmpty()) {
            throw new TestDataException('Profile "' + profileName + '" does not exist in this org.');
        }
        return profiles[0].Id;
    }

    private static void assignPermissionSets(User user, Set<String> permissionSetNames) {
        if (permissionSetNames == null || permissionSetNames.isEmpty()) {
            return;
        }
        Map<String, Id> idsByName = new Map<String, Id>();
        for (PermissionSet permissionSet : [SELECT Id, Name FROM PermissionSet WHERE Name IN :permissionSetNames]) {
            idsByName.put(permissionSet.Name, permissionSet.Id);
        }
        List<String> missing = new List<String>();
        for (String name : permissionSetNames) {
            if (!idsByName.containsKey(name)) {
                missing.add(name);
            }
        }
        if (!missing.isEmpty()) {
            throw new TestDataException('Permission set(s) not found: ' + String.join(missing, ', ') + '. Deploy them first.');
        }

        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (String name : idsByName.keySet()) {
            assignments.add(new PermissionSetAssignment(AssigneeId = user.Id, PermissionSetId = idsByName.get(name)));
        }
        List<Database.SaveResult> results = Database.insert(assignments, false);
        List<String> failures = new List<String>();
        for (Integer i = 0; i < results.size(); i++) {
            if (!results[i].isSuccess()) {
                failures.add(assignments[i].PermissionSetId + ': ' + results[i].getErrors()[0].getMessage());
            }
        }
        if (!failures.isEmpty()) {
            throw new TestDataException(
                'Permission set assignment failed (license or profile incompatibility?): ' + String.join(failures, ' | ')
            );
        }
    }
}
