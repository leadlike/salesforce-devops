@IsTest
private class TestDataFactoryTest {
    @IsTest
    static void accountsAreBuiltInMemoryWithUniqueNames() {
        List<Account> records = TestDataFactory.accounts(5, null, false);

        Assert.areEqual(5, records.size(), 'Requested count must be honored.');
        Assert.isNull(records[0].Id, 'doInsert=false must not touch the database.');
        Set<String> names = new Set<String>();
        for (Account record : records) {
            names.add(record.Name);
        }
        Assert.areEqual(5, names.size(), 'Default names must be unique within a batch.');
    }

    @IsTest
    static void overridesAreAppliedAndIndexTokenIsExpanded() {
        List<Account> records = TestDataFactory.accounts(
            3,
            new Map<String, Object>{ 'Name' => 'Gate {n}', 'Description' => 'fixed' },
            false
        );

        Assert.areEqual('Gate 1', records[0].Name);
        Assert.areEqual('Gate 3', records[2].Name);
        Assert.areEqual('fixed', records[1].Description);
    }

    @IsTest
    static void unknownOverrideFieldFailsWithReadableMessage() {
        try {
            TestDataFactory.accounts(1, new Map<String, Object>{ 'No_Such_Field__c' => 'x' }, false);
            Assert.fail('An unknown field must be rejected.');
        } catch (TestDataException e) {
            Assert.isTrue(e.getMessage().contains('No_Such_Field__c'), 'Message must name the field: ' + e.getMessage());
        }
    }

    @IsTest
    static void insertedAccountsGetIds() {
        List<Account> records = TestDataFactory.accounts(3, null, true);

        for (Account record : records) {
            Assert.isNotNull(record.Id, 'Inserted records must have an Id.');
        }
        Assert.areEqual(3, [SELECT COUNT() FROM Account WHERE Id IN :records]);
    }

    @IsTest
    static void insertFailureIsReportedPerRowAsOrgConstraint() {
        try {
            // Name is required on Account; forcing it to null reproduces a required-field/validation failure.
            TestDataFactory.accounts(2, new Map<String, Object>{ 'Name' => null }, true);
            Assert.fail('Insert without Name must fail.');
        } catch (TestDataException e) {
            Assert.isTrue(e.getMessage().contains('row 1'), 'Failures must be listed per row: ' + e.getMessage());
            Assert.isTrue(e.getMessage().contains('overrides'), 'Message must point to overrides: ' + e.getMessage());
        }
    }

    @IsTest
    static void contactsAreLinkedToTheGivenAccount() {
        Account parent = TestDataFactory.account(null, true);

        List<Contact> contacts = TestDataFactory.contacts(4, parent.Id, null, true);

        Assert.areEqual(4, [SELECT COUNT() FROM Contact WHERE AccountId = :parent.Id]);
        Assert.isTrue(contacts[0].Email.endsWith('@example.com'), 'Test e-mails must use a reserved domain.');
    }

    @IsTest
    static void leadsCarryTheRequiredFields() {
        List<Lead> leads = TestDataFactory.leads(2, null, true);

        for (Lead lead : leads) {
            Assert.isNotNull(lead.LastName);
            Assert.isNotNull(lead.Company);
        }
    }

    @IsTest
    static void opportunitiesUseAnOpenStageAndAFutureCloseDate() {
        Account parent = TestDataFactory.account(null, true);

        List<Opportunity> records = TestDataFactory.opportunities(2, parent.Id, null, true);

        for (Opportunity record : [SELECT IsClosed, CloseDate, AccountId FROM Opportunity WHERE Id IN :records]) {
            Assert.isFalse(record.IsClosed, 'The default stage must be open.');
            Assert.isTrue(record.CloseDate > Date.today());
            Assert.areEqual(parent.Id, record.AccountId);
        }
    }

    @IsTest
    static void casesCanBeLinkedToAccountAndContact() {
        Account parent = TestDataFactory.account(null, true);
        Contact person = TestDataFactory.contacts(1, parent.Id, null, true)[0];

        List<Case> records = TestDataFactory.cases(2, parent.Id, person.Id, null, true);

        Assert.areEqual(2, [SELECT COUNT() FROM Case WHERE AccountId = :parent.Id AND ContactId = :person.Id]);
        Assert.areEqual(2, records.size());
    }

    @IsTest
    static void missingRecordTypeFailsLoudly() {
        try {
            TestDataFactory.recordTypeId(Account.SObjectType, 'Definitely_Not_A_Record_Type');
            Assert.fail('Unknown record type must throw.');
        } catch (TestDataException e) {
            Assert.isTrue(e.getMessage().contains('Definitely_Not_A_Record_Type'));
        }
    }

    @IsTest
    static void fillRequiredFieldsKeepsValuesAlreadySet() {
        Account preset = new Account(Name = 'Keep me');

        TestDataFactory.fillRequiredFields(preset);

        Assert.areEqual('Keep me', preset.Name);
    }
}
