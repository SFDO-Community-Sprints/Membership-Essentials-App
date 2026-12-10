/**
 * The Campaign step (DPEV_Listener_Campaign_Finder) matches on the campaign code or name (#302).
 *
 * Decided 2026-11-08: if Source_Code__c is given, match on it alone; otherwise match on
 * Source_Campaign_Name__c. Active campaigns only. Today the lookup requires the name AND the code
 * AND IsActive, so a submission that gives only one of them fails with
 * "A campaign was specified but wasn't found."
 */
@IsTest
private class CampaignFinder_TEST {

    static final String NOT_FOUND = 'A campaign was specified but wasn\'t found.';

    static Campaign campaign(String name, String code, Boolean active) {
        Campaign c = new Campaign(Name = name, Source_Code__c = code, IsActive = active);
        insert c;
        return c;
    }

    /** Runs intake for a new purchaser who gives this campaign name and code (either may be null). */
    static MfsPipelineDriver submitWith(String campaignName, String sourceCode) {
        Product2 annual = MembershipTestData.membershipProduct('ANNUAL', 1, 1);
        Contact purchaser = new Contact(FirstName = 'Cam', LastName = 'Paigner', Email = 'cam.paigner@example.com');
        Membership_Form_Submission__c mfs = MembershipTestData.submission(purchaser, 'Paigner Household', annual, 'Individual');
        mfs.Source_Campaign_Name__c = campaignName;
        mfs.Source_Code__c = sourceCode;
        return MfsPipelineDriver.submit(mfs).runIntake();
    }

    static void assertLinked(Campaign expected, MfsPipelineDriver driver) {
        Membership_Form_Submission__c m = driver.mfs();
        Assert.areEqual(expected.Id, m.Campaign__c, 'Campaign__c on the submission.' + driver.trail());
        Assert.areEqual('Imported', m.Campaign_Import_Status__c, 'Campaign_Import_Status__c.' + driver.trail());
        MembershipAssert.notFailed(driver);
    }

    @IsTest
    static void nameOnly_matchesByName() {
        Campaign spring = campaign('Spring Drive', 'SPR26', true);
        assertLinked(spring, submitWith('Spring Drive', null));
    }

    @IsTest
    static void codeOnly_matchesByCode() {
        Campaign spring = campaign('Spring Drive', 'SPR26', true);
        assertLinked(spring, submitWith(null, 'SPR26'));
    }

    /**
     * Both given and they point at different campaigns: the code wins. The campaign matching the name
     * is created first on purpose: a lookup that matches either field and takes the first record would
     * return it, so this only passes if the code takes priority.
     */
    @IsTest
    static void nameAndCode_codeWins() {
        campaign('Beta Drive', 'BBB', true);
        Campaign byCode = campaign('Alpha Drive', 'AAA', true);
        assertLinked(byCode, submitWith('Beta Drive', 'AAA'));
    }

    /** The campaign exists but is inactive, so it is "specified but not found". */
    @IsTest
    static void inactiveCampaign_failsTheSubmission() {
        campaign('Old Drive', 'OLD', false);
        MfsPipelineDriver driver = submitWith(null, 'OLD');

        Membership_Form_Submission__c m = driver.mfs();
        Assert.areEqual('Failed', m.Status__c, 'Status__c.' + driver.trail());
        Assert.areEqual(NOT_FOUND, m.Failure_Information__c, 'Failure_Information__c.' + driver.trail());
        Assert.isNull(m.Campaign__c, 'No campaign should be linked.' + driver.trail());
    }

    /** Regression guard: no campaign given means the step is skipped, not failed. */
    @IsTest
    static void noCampaignGiven_stepIsSkipped() {
        campaign('Spring Drive', 'SPR26', true);
        MfsPipelineDriver driver = submitWith(null, null);

        MembershipAssert.notFailed(driver);
        Assert.areEqual('Skipped', driver.mfs().Campaign_Import_Status__c, 'Campaign_Import_Status__c.' + driver.trail());
        Assert.isNull(driver.mfs().Campaign__c, 'No campaign should be linked.' + driver.trail());
    }
}
