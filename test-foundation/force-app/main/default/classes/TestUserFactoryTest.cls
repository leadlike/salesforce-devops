@IsTest
private class TestUserFactoryTest {
    @IsTest
    static void createsAnActiveUserOnTheRequestedProfile() {
        String profileName = TestUserFactory.anyStandardProfileName();

        User created = TestUserFactory.createUser(profileName, null);

        User reloaded = [SELECT IsActive, Profile.Name FROM User WHERE Id = :created.Id];
        Assert.isTrue(reloaded.IsActive);
        Assert.areEqual(profileName, reloaded.Profile.Name);
    }

    @IsTest
    static void usernamesAreUniqueAcrossUsers() {
        String profileName = TestUserFactory.anyStandardProfileName();

        User first = TestUserFactory.createUser(profileName, null);
        User second = TestUserFactory.createUser(profileName, null);

        Assert.areNotEqual(first.Username, second.Username);
    }

    @IsTest
    static void businessDmlAfterUserCreationDoesNotRaiseMixedDml() {
        User created = TestUserFactory.createUser(TestUserFactory.anyStandardProfileName(), null);

        // Business record created in the same test transaction: must not throw MIXED_DML_OPERATION.
        Account record = new Account(Name = 'Mixed DML probe');
        insert record;

        Assert.isNotNull(created.Id);
        Assert.isNotNull(record.Id);
    }

    @IsTest
    static void unknownProfileFailsWithTheProfileName() {
        try {
            TestUserFactory.createUser('No Such Profile', null);
            Assert.fail('Unknown profile must be rejected.');
        } catch (TestDataException e) {
            Assert.isTrue(e.getMessage().contains('No Such Profile'));
        }
    }

    @IsTest
    static void unknownPermissionSetFailsAndNamesIt() {
        try {
            TestUserFactory.createUser(TestUserFactory.anyStandardProfileName(), new Set<String>{ 'No_Such_Permission_Set' });
            Assert.fail('Unknown permission set must be rejected.');
        } catch (TestDataException e) {
            Assert.isTrue(e.getMessage().contains('No_Such_Permission_Set'));
        }
    }

    @IsTest
    static void profileExistsIsFalseForUnknownProfile() {
        Assert.isFalse(TestUserFactory.profileExists('No Such Profile'));
    }
}
