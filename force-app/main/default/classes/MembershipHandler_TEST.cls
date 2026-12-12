@isTest
private without sharing class MembershipHandler_TEST {
    @testSetup
    private static void testSetup() {
        List<Account> accounts = new List<Account>{
            new Account(Name = 'First Account')
        };
        insert accounts;

        List<Contact> contacts = new List<Contact>{
            new Contact(LastName = 'Member', AccountId = accounts[0].Id),
            new Contact(LastName = 'OtherMember', AccountId = accounts[0].Id)
        };
        insert contacts;

    }

    private static Id assertRole(Id membershipId, String lastName, Boolean expectedPrimary) {
        List<Membership_Contact_Role__c> roles = [
            SELECT Id, Start_Date__c, Is_Primary__c
            FROM Membership_Contact_Role__c
            WHERE Membership__c = :membershipId AND Contact__r.LastName = :lastName
        ];
        System.assertEquals(1, roles.size(), 'Expected one MCR for ' + lastName);
        System.assertEquals(expectedPrimary, roles[0].Is_Primary__c, 'Primary flag for ' + lastName);
        System.assertEquals(Date.today(), roles[0].Start_Date__c, 'Start date for ' + lastName);
        return roles[0].Id;
    }

    private static User membershipCreator() {
        User creator = new User(
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce'].Id,
            Username = 'creator.' + UserInfo.getOrganizationId() + '.' + DateTime.now().getTime() + '@example.com',
            LastName = 'Creator', Alias = 'creator', Email = 'creator@example.com',
            TimeZoneSidKey = UserInfo.getTimeZone().getID(), LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US'
        );
        insert creator;

        // The packaged management permission sets also grant access to contacts and roles.
        PermissionSet access = new PermissionSet(Name = 'TestCreateMembership', Label = 'Test Create Membership');
        insert access;
        insert new List<ObjectPermissions>{
            new ObjectPermissions(ParentId = access.Id, SObjectType = 'Account', PermissionsRead = true),
            new ObjectPermissions(ParentId = access.Id, SObjectType = 'Membership__c',
                PermissionsRead = true, PermissionsCreate = true)
        };
        insert new List<FieldPermissions>{
            new FieldPermissions(ParentId = access.Id, SObjectType = 'Membership__c',
                Field = 'Membership__c.Account__c', PermissionsRead = true, PermissionsEdit = true),
            new FieldPermissions(ParentId = access.Id, SObjectType = 'Membership__c',
                Field = 'Membership__c.Type__c', PermissionsRead = true, PermissionsEdit = true)
        };
        insert new PermissionSetAssignment(AssigneeId = creator.Id, PermissionSetId = access.Id);
        return creator;
    }

    private static void assertReadDenied(Schema.SObjectType objectType) {
        Schema.DescribeSObjectResult description = objectType.getDescribe();
        try {
            Database.query('SELECT Id FROM ' + description.getName() + ' LIMIT 1', AccessLevel.USER_MODE);
            Assert.fail('The membership creator could read ' + description.getName());
        } catch (QueryException denied) {
            Assert.isFalse(description.isAccessible(), denied.getMessage());
        }
    }

    @isTest
    private static void testRestrictedCreatorGetsCompleteMembershipsWithoutContactAccess() {
        User creator = membershipCreator();
        Id accountId = [SELECT Id FROM Account].Id;
        // Make the account visible even in orgs with private Account sharing.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            update new Account(Id = accountId, OwnerId = creator.Id);
        }
        List<Membership__c> memberships = new List<Membership__c>{
            new Membership__c(Name = 'Household', Account__c = accountId, Type__c = 'Household'),
            new Membership__c(Name = 'Corporate', Account__c = accountId, Type__c = 'Corporate')
        };

        System.runAs(creator) {
            assertReadDenied(Contact.SObjectType);
            assertReadDenied(Membership_Contact_Role__c.SObjectType);
            Assert.isFalse(Schema.sObjectType.Membership_Contact_Role__c.isCreateable(),
                'The creator must lack permission to insert roles directly');

            Test.startTest();
            insert as user memberships;
            Test.stopTest();

            assertReadDenied(Contact.SObjectType);
            assertReadDenied(Membership_Contact_Role__c.SObjectType);
        }

        assertRole(memberships[0].Id, 'Member', false);
        assertRole(memberships[0].Id, 'OtherMember', false);
        assertRole(memberships[1].Id, 'Member', false);
        assertRole(memberships[1].Id, 'OtherMember', false);
    }

    @isTest
    private static void testInsertMembershipWithPrimaryCreatesMCR() {
        Membership__c m = new Membership__c(
            Name = 'First Membership',
            Account__c = [SELECT Id FROM Account].Id,
            Primary_Contact__c = [SELECT Id FROM Contact WHERE LastName = 'Member'].Id,
            Start_Date__c = Date.today(),
            Does_Not_Expire__c = true,
            Type__c = 'Corporate'
        );
        insert m;

        assertRole(m.Id, 'Member', true);
        assertRole(m.Id, 'OtherMember', false);
    }

    @isTest
    private static void testUpdateMembershipWithNullPrimaryUpdatesMCR() {
        Membership__c m = new Membership__c(
            Name = 'First Membership',
            Account__c = [SELECT Id FROM Account].Id,
            Primary_Contact__c = [SELECT Id FROM Contact WHERE LastName = 'Member'].Id,
            Start_Date__c = Date.today(),
            Does_Not_Expire__c = true,
            Type__c = 'Corporate'
        );
        insert m;

        m.Primary_Contact__c = null;
        update m;

        assertRole(m.Id, 'Member', false);
        assertRole(m.Id, 'OtherMember', false);
    }

    @isTest
    private static void testUpdateMembershipWithNewPrimaryUpdatesExistingMCRAndAddsNew() {
        Id firstContactId = [SELECT Id FROM Contact WHERE LastName = 'Member'].Id;
        Id secondContactId = [SELECT Id FROM Contact WHERE LastName = 'OtherMember'].Id;
        Membership__c m = new Membership__c(
            Name = 'First Membership',
            Account__c = [SELECT Id FROM Account].Id,
            Primary_Contact__c = firstContactId,
            Start_Date__c = Date.today(),
            Does_Not_Expire__c = true,
            Type__c = 'Corporate'
        );
        insert m;

        m.Primary_Contact__c = secondContactId;
        update m;   

        List<Membership_Contact_Role__c> mcrs = [
            SELECT Id, Start_Date__c, Is_Primary__c
            FROM Membership_Contact_Role__c
            WHERE Contact__c = :firstContactId
        ];
        System.assertEquals(1, mcrs.size(), 'Expected 1 MCR');
        System.assert(!mcrs[0].Is_Primary__c, 'Should not be primary');
        System.assertEquals(Date.today(), mcrs[0].Start_Date__c);

        mcrs = [
            SELECT Id, Start_Date__c, Is_Primary__c
            FROM Membership_Contact_Role__c
            WHERE Contact__c = :secondContactId
        ];
        System.assertEquals(1, mcrs.size(), 'Expected 1 MCR');
        System.assert(mcrs[0].Is_Primary__c, 'Should be primary');
        System.assertEquals(Date.today(), mcrs[0].Start_Date__c);
    }

    @isTest
    private static void testUpdateMembershipWithNewPrimaryUpdatesExistingMCRs() {
        Membership__c m = new Membership__c(
            Name = 'First Membership',
            Account__c = [SELECT Id FROM Account].Id,
            Primary_Contact__c = [SELECT Id FROM Contact WHERE LastName = 'Member'].Id,
            Start_Date__c = Date.today(),
            Does_Not_Expire__c = true,
            Type__c = 'Corporate'
        );
        insert m;
        Id otherRoleId = assertRole(m.Id, 'OtherMember', false);

        m.Primary_Contact__c = [SELECT Id FROM Contact WHERE LastName = 'OtherMember'].Id;
        update m;

        assertRole(m.Id, 'Member', false);
        System.assertEquals(otherRoleId, assertRole(m.Id, 'OtherMember', true), 'Promote the existing role');
    }
}
