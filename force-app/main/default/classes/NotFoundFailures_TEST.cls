/**
 * A lookup step that finds nothing must stop the submission with Status__c = Failed and an
 * explanation (architecture rule D3; DEP-10, #291, #318).
 *
 * These cover the "not found" outcomes of the Product, Price Book Entry and Campaign steps, which
 * Apex can force. They are guards: the listeners set Failed for these outcomes today.
 *
 * Not covered: a missing standard price book. The step finds it by name and Salesforce does not allow
 * renaming or deleting it, so a test cannot make that lookup find nothing.
 *
 * Not covered here: DEP-10's actual faults (a Get Records element throwing, a missing fault
 * connector). Apex can't make a query throw inside a flow. Those need a static check on the
 * fault connectors (see scripts/static_checks) or a run in an org.
 */
@IsTest
private class NotFoundFailures_TEST {

    static Membership_Form_Submission__c submissionFor(String sku) {
        Contact purchaser = new Contact(FirstName = 'Nina', LastName = 'Notfound', Email = 'nina.notfound@example.com');
        Product2 shell = new Product2(StockKeepingUnit = sku);
        return MembershipTestData.submission(purchaser, 'Notfound Household', shell, 'Individual');
    }

    static void assertFailedBeforeOpportunity(MfsPipelineDriver driver, String expectedInfo) {
        Membership_Form_Submission__c m = driver.mfs();
        Assert.areEqual('Failed', m.Status__c, 'Status__c.' + driver.trail());
        Assert.areEqual(expectedInfo, m.Failure_Information__c, 'Failure_Information__c.' + driver.trail());
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity], 'No Opportunity should be created.' + driver.trail());
        Assert.areEqual(0, [SELECT COUNT() FROM Membership__c], 'No Membership should be created.' + driver.trail());
    }

    @IsTest
    static void noProductForSku_submissionFails() {
        MembershipTestData.membershipProduct('REAL', 1, 1);
        MfsPipelineDriver driver = MfsPipelineDriver.submit(submissionFor('NO-SUCH-SKU')).runIntake();
        assertFailedBeforeOpportunity(driver, 'Product SKU was specified but no product was found');
    }

    @IsTest
    static void productHasNoPriceBookEntry_submissionFails() {
        update new Pricebook2(Id = Test.getStandardPricebookId(), IsActive = true);
        insert new Product2(Name = 'Unpriced', StockKeepingUnit = 'UNPRICED', Family = 'Membership', IsActive = true,
            Term__c = 1, Term_Unit__c = 'Year', Renewal_Option__c = 'Renewable', Membership_Tier__c = 1);
        MfsPipelineDriver driver = MfsPipelineDriver.submit(submissionFor('UNPRICED')).runIntake();
        assertFailedBeforeOpportunity(driver, 'No Pricebook Entry Found');
    }

    @IsTest
    static void campaignNotFound_submissionFails() {
        MembershipTestData.membershipProduct('ANNUAL', 1, 1);
        Membership_Form_Submission__c mfs = submissionFor('ANNUAL');
        mfs.Source_Code__c = 'NO-SUCH-CODE';
        MfsPipelineDriver driver = MfsPipelineDriver.submit(mfs).runIntake();
        assertFailedBeforeOpportunity(driver, 'A campaign was specified but wasn\'t found.');
    }
}
