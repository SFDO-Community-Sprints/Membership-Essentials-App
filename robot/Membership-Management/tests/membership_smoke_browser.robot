*** Settings ***
Documentation     Browser variation of membership_smoke.robot: one new purchase, typed into the New
...               Membership Form Submission modal, followed through the real, asynchronous event
...               pipeline, and then checked on the record pages. Needs an org built by dev_org or
...               qa_org, and a browser set up as described under "Running the browser tests" in
...               Documentation/Automated Testing.md.
...
...               The submitted values match Submit Membership Form in Membership.resource, so a
...               difference between the two smoke tests points at the UI.
Resource          ../resources/Membership.resource
Library           cumulusci.robotframework.PageObjects
Library           ../resources/cci_logging.py
Suite Setup       Run Keywords
...               Set Suite Variable    ${TOKEN}    smkui${{ __import__('random').randint(10**7, 10**8 - 1) }}
...               AND    Open Test Browser
Suite Teardown    Run Keywords
...               Delete Submission Records    ${TOKEN}
...               AND    Close All Browsers
Force Tags        smoke    ui


*** Test Cases ***
New Purchaser Buys A Standard Membership Through The UI
    [Documentation]    A purchaser the org has never seen is entered as a Standard Membership (SKU STD)
    ...                submission in the UI. Expect the same records as the API smoke test, and a
    ...                submission page that shows Imported and links to the new Membership.
    ...                Contact-to-Account linking is an open sprint item and is not checked.
    ${mfs_id}=    Submit Membership Form Through The UI    ${TOKEN}    STD
    &{mfs}=    Wait For Membership    ${mfs_id}
    Should Not Be Equal    ${mfs}[Opportunity__c]    ${None}    Submission has no Opportunity
    Opportunity Should Have One Membership Line    ${mfs}[Opportunity__c]    ${mfs}[Membership__c]    STD
    Contact Should Have Primary Role    ${mfs}[Contact__c]    ${mfs}[Membership__c]
    Exactly One Account Named    Smoke ${TOKEN} Household
    Submission Page Should Show Imported Membership    ${mfs_id}    ${mfs}[Membership__c]
    Open Linked Membership    ${mfs}[Membership__c]


*** Keywords ***
Submit Membership Form Through The UI
    [Documentation]    Creates an MFS for a new purchaser with the New modal. Returns the MFS Id.
    ...                ${token} makes every name and email unique to this run, so teardown can find them.
    [Arguments]    ${token}    ${product_sku}    ${membership_type}=Household
    Go To Page    Home    Membership_Form_Submission__c
    Click Object Button    New
    Wait For Modal    New    Membership_Form_Submission__c    expected_heading=New Membership Form Submission
    Populate Form
    ...    First Name=Smoke
    ...    Last Name=${token}
    ...    Email=smoke.${token}@example.com
    ...    Organization Name=Smoke ${token} Household
    ...    Billing Street=12 Member Way
    ...    Billing City=Springfield
    ...    Billing State/Province=IL
    ...    Billing Zip/Postal Code=62701
    ...    Product SKU=${product_sku}
    ...    Sale Price=500
    ...    Membership Type=${membership_type}
    Click Modal Button    Save
    Wait Until Modal Is Closed
    Wait Until Location Contains    /lightning/r/Membership_Form_Submission__c/
    ${mfs_id}=    Get Current Record Id
    RETURN    ${mfs_id}

Submission Page Should Show Imported Membership
    [Documentation]    Reloads the submission page after the pipeline has finished. Status is matched
    ...                inside its own field, because the import status fields can also read Imported.
    [Arguments]    ${mfs_id}    ${membership_id}
    Go To Page    Detail    Membership_Form_Submission__c    ${mfs_id}
    Wait Until Page Contains Element
    ...    xpath://*[contains(@class, 'slds-form-element')][.//*[contains(@class, 'test-id__field-label') and text()='Status']]//*[text()='Imported']
    Capture Page Screenshot
    Wait Until Keyword Succeeds    30s    2s    Scroll Down To Record Link    ${membership_id}

Scroll Down To Record Link
    [Documentation]    One scroll to the bottom of the page, then a check for a link to the record.
    ...                Lightning renders lower sections of a record page only once they are scrolled to,
    ...                so call this with Wait Until Keyword Succeeds. Use the height of
    ...                document.documentElement: document.body.scrollHeight does not move this page.
    [Arguments]    ${record_id}
    Execute Javascript    window.scrollTo(0, document.documentElement.scrollHeight)
    Page Should Contain Element    xpath://a[contains(@href, '${record_id}')]

Open Linked Membership
    [Documentation]    Follows the submission page's Membership link and checks that the record opens.
    ...                Clicks with JavaScript: another element on the page intercepts a native click.
    [Arguments]    ${membership_id}
    &{membership}=    Salesforce Get    Membership__c    ${membership_id}
    ${link}=    Get WebElement    xpath://a[contains(@href, '${membership_id}')]
    Execute Javascript    arguments[0].click();    ARGUMENTS    ${link}
    Wait Until Location Contains    ${membership_id}
    Wait Until Page Contains    ${membership}[Name]
    Capture Page Screenshot
