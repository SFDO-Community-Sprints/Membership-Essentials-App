/**
 * The Create Opportunity step (DPEV_Listener_Create_Opportunity) when the submission has no price.
 *
 * #273: a blank SalePrice__c must not stop the line item being created. Today the line item is
 *       created with TotalPrice = SalePrice__c and no UnitPrice, so a blank price faults with
 *       "TotalPrice must be specified".
 * #303: when the line item does fault, the Opportunity that was just created must be recorded on
 *       the submission (decided 2026-11-08), so a retry does not create a second Opportunity.
 *
 * Both tests use a blank SalePrice__c to reach the line item. Once #273 is fixed that no longer
 * forces a fault: change forceLineItemFault() to another way of failing the line item, so the #303
 * test keeps testing the fault path.
 *
 * Asserts on the submission and the records it leaves, not on log rows (see Automated Testing.md).
 */
@IsTest
private class CreateOpportunityStep_TEST {

    /** A submission whose Create Opportunity Line Item should fault today (blank price). */
    static Membership_Form_Submission__c forceLineItemFault(Membership_Form_Submission__c mfs) {
        mfs.SalePrice__c = null;
        return mfs;
    }

    static MfsPipelineDriver submitNewPurchaserWithBlankPrice() {
        Product2 annual = MembershipTestData.membershipProduct('ANNUAL', 1, 1);
        Contact purchaser = new Contact(FirstName = 'Pru', LastName = 'Pricefree', Email = 'pru.pricefree@example.com');
        Membership_Form_Submission__c mfs = forceLineItemFault(
            MembershipTestData.submission(purchaser, 'Pricefree Household', annual, 'Individual'));
        return MfsPipelineDriver.submit(mfs).runIntake();
    }

    /** #273: a blank price still produces the Opportunity and its line item, and does not fail. */
    @IsTest
    static void blankSalePrice_lineItemIsStillCreated() {
        MfsPipelineDriver driver = submitNewPurchaserWithBlankPrice();

        MembershipAssert.notFailed(driver);
        Opportunity opp = MembershipAssert.submissionOpportunity(driver);
        Assert.areEqual(1, [SELECT COUNT() FROM OpportunityLineItem WHERE OpportunityId = :opp.Id],
            'The Opportunity should have its line item.' + driver.trail());
    }

    /** #303: the line item faults, so the submission fails, but it keeps the Opportunity it created. */
    @IsTest
    static void lineItemFault_submissionRecordsTheOpportunityAndExplainsRetry() {
        MfsPipelineDriver driver = submitNewPurchaserWithBlankPrice();

        Membership_Form_Submission__c m = driver.mfs();
        Assert.areEqual('Failed', m.Status__c, 'Precondition: the line item must have faulted.' + driver.trail());
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity],
            'Precondition: the Opportunity was created before the line item faulted.' + driver.trail());
        Assert.areEqual([SELECT Id FROM Opportunity][0].Id, m.Opportunity__c,
            'The submission must record the Opportunity it created.' + driver.trail());
        Assert.isNotNull(m.Failure_Information__c, 'Failure_Information__c.' + driver.trail());
        String info = m.Failure_Information__c.toLowerCase();
        Assert.isTrue(info.contains('opportunity') && (info.contains('delete') || info.contains('add')),
            'Failure_Information__c should tell the admin to add the membership line to the Opportunity, or delete the '
            + 'Opportunity and clear Opportunity__c, before retrying. Got: ' + m.Failure_Information__c + driver.trail());
    }

    /** #303: clearing the status to retry must not create a second Opportunity. */
    @IsTest
    static void lineItemFault_retryCreatesNoSecondOpportunity() {
        MfsPipelineDriver driver = submitNewPurchaserWithBlankPrice();
        Assert.areEqual('Failed', driver.mfs().Status__c, 'Precondition: the line item must have faulted.' + driver.trail());

        update new Membership_Form_Submission__c(Id = driver.mfsId, Status__c = null, Failure_Information__c = null);
        driver.runIntake();

        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity],
            'A retry must not create a second Opportunity.' + driver.trail());
    }
}
