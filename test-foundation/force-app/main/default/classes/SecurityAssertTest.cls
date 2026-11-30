@IsTest
private class SecurityAssertTest {
    private static User standardUser() {
        return TestUserFactory.createUser(TestUserFactory.anyStandardProfileName(), null);
    }

    @IsTest
    static void objectPermissionsAreReadFromTheRunningUser() {
        User user = standardUser();

        // The Profile object is read-only for every non-admin: no create, update or delete.
        SecurityAssert.assertObjectPermissions(user, Profile.SObjectType, false, true, false, false);
    }

    @IsTest
    static void aWrongExpectationFailsWithTheObjectAndPermissionNamed() {
        User user = standardUser();

        try {
            SecurityAssert.assertObjectPermissions(user, Profile.SObjectType, true, true, false, false);
            Assert.fail('Profile cannot be created by a standard user.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('Profile create permission'), e.getMessage());
        }
    }

    @IsTest
    static void fieldPermissionsFollowFieldLevelSecurity() {
        User user = standardUser();

        // Profile.Name is readable but not editable by non-admins.
        SecurityAssert.assertFieldPermissions(user, Profile.Name, true, false);
    }

    @IsTest
    static void userModeInsertIsBlockedWhereTheUserHasNoCreatePermission() {
        User user = standardUser();

        SecurityAssert.assertUserModeInsertBlocked(user, new Profile(Name = 'Should Not Be Created'));
    }

    @IsTest
    static void userModeQueryBlockedHelperFailsWhenNothingIsBlocked() {
        User user = standardUser();

        // The user can query their own Id in user mode, so "blocked" must NOT be reported.
        try {
            SecurityAssert.assertUserModeQueryBlocked(user, 'SELECT Id FROM User WHERE Id = \'' + user.Id + '\'');
            Assert.fail('A permitted query must not be reported as blocked.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('should have been blocked'), e.getMessage());
        }
    }

    @IsTest
    static void sharingIsAssertedOnTheIdsTheUserCanActuallyQuery() {
        // A user always sees the Users they are allowed to see; the helper compares exact Id sets.
        User viewer = standardUser();

        SecurityAssert.assertVisibleRecordIds(viewer, 'User', new Set<Id>{ viewer.Id }, new Set<Id>{ viewer.Id });
    }

    @IsTest
    static void aSharingMismatchIsReported() {
        User viewer = standardUser();

        try {
            SecurityAssert.assertVisibleRecordIds(viewer, 'User', new Set<Id>{ viewer.Id }, new Set<Id>());
            Assert.fail('The user can see their own record, so an empty expectation must fail.');
        } catch (TestCheckException e) {
            Assert.isTrue(e.getMessage().contains('differ from what sharing should allow'), e.getMessage());
        }
    }
}
