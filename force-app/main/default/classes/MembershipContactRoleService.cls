// TODO(flow-migration): Manages account contact roles when memberships are created or contacts change accounts.
// A shared membership covers everyone on its account, including contacts the creator can't see.
// Trigger maintenance runs without sharing so the set of roles is independent of record visibility.
public without sharing class MembershipContactRoleService {
    @TestVisible private ConfigurationService cs;

    public MembershipContactRoleService() {
        cs = new ConfigurationService();
    }

    public void deactivateContactRolesForMovedContacts(
        Map<Id, Id> movedContactsFromHouseholdsMap
    ) {
        // Locate the Memberships associated with the former
        // Households of these moved Contacts

        List<String> applicableMembershipTypes = cs.getNonIndividualMembershipTypes();

        List<Membership_Contact_Role__c> mcrs = [
            SELECT Id, Contact__c, Membership__r.Account__c
            FROM Membership_Contact_Role__c
            WHERE Contact__c IN :movedContactsFromHouseholdsMap.keySet()
                  AND Membership__r.Account__c IN :movedContactsFromHouseholdsMap.values()
                  AND Membership__r.Type__c IN :applicableMembershipTypes
        ];
        List<Membership_Contact_Role__c> toUpdate = new List<Membership_Contact_Role__c>();

        // Update their End Dates to today.
        for (Membership_Contact_Role__c mcr : mcrs) {
            // Ensure this is an affected MCR - we over-select and may get cross-household MCRs.
            if (movedContactsFromHouseholdsMap.get(mcr.Contact__c) == mcr.Membership__r.Account__c) {
                mcr.End_Date__c = Date.today();
                toUpdate.add(mcr);
            }
        }

        update mcrs;
    }

    /**
     * Adds missing roles for contacts already on the account when a shared membership is created.
     * An authorized membership insert must succeed even when the creator cannot read Contacts
     * or create roles directly. The trigger uses system access only for the inserted memberships
     * and their accounts' contacts. It returns no contact data to the creator.
     * @param newMemberships Memberships from the current insert only.
     */
    public void addContactRolesForNewMemberships(List<Membership__c> newMemberships) {
        List<String> applicableMembershipTypes = cs.getNonIndividualMembershipTypes();
        Map<Id, Membership__c> memberships = new Map<Id, Membership__c>();
        for (Membership__c m : newMemberships) {
            if (m.Account__c != null && applicableMembershipTypes.contains(m.Type__c)) {
                memberships.put(m.Id, m);
            }
        }
        if (memberships.isEmpty()) {
            return;
        }

        Map<Id, List<Membership__c>> byAccount = groupByAccount(memberships.values());
        List<Membership_Contact_Role__c> toInsert = new List<Membership_Contact_Role__c>();
        for (Contact c : [
            SELECT Id, AccountId, (SELECT Membership__c FROM Membership_Contact_Roles__r
                                   WHERE Membership__c IN :memberships.keySet())
            FROM Contact
            WHERE AccountId IN :byAccount.keySet()
        ]) {
            Set<Id> existingMembershipIds = new Set<Id>();
            for (Membership_Contact_Role__c role : c.Membership_Contact_Roles__r) {
                existingMembershipIds.add(role.Membership__c);
            }
            for (Membership__c m : byAccount.get(c.AccountId)) {
                if (!existingMembershipIds.contains(m.Id)) {
                    toInsert.add(createMemberRole(c.Id, m));
                }
            }
        }
        insert toInsert;
    }

    public void addContactRolesForAddedContacts(
        Map<Id, Id> addedContactsToHouseholdsMap
    ) {
        // Locate all Household-type memberships for the Households to which Contacts
        // have been added.

        List<String> applicableMembershipTypes = cs.getNonIndividualMembershipTypes();

        List<Membership__c> memberships = [
            SELECT Id, Name, Type__c, End_Date__c, Account__c
            FROM Membership__c
            WHERE Account__c IN :addedContactsToHouseholdsMap.values()
                  AND Type__c IN :applicableMembershipTypes
                  AND (Start_Date__c <= :Date.today() OR Start_Date__c = null)
                  AND (End_Date__c >= :Date.today() OR Does_Not_Expire__c = true)
        ];

        Map<Id, List<Membership__c>> membershipMap = groupByAccount(memberships);

        // Iterate over Contacts and accumulate a list of new Membership Contact Roles.
        List<Membership_Contact_Role__c> toInsert = new List<Membership_Contact_Role__c>();
        for (Id contactId : addedContactsToHouseholdsMap.keySet()) {
            if (!membershipMap.containsKey(addedContactsToHouseholdsMap.get(contactId))) {
                continue;
            }
        
            for (Membership__c m : membershipMap.get(addedContactsToHouseholdsMap.get(contactId))) {
                toInsert.add(createMemberRole(contactId, m));
            }
        }

        insert toInsert;
    }

    private Map<Id, List<Membership__c>> groupByAccount(List<Membership__c> memberships) {
        Map<Id, List<Membership__c>> byAccount = new Map<Id, List<Membership__c>>();
        for (Membership__c m : memberships) {
            if (!byAccount.containsKey(m.Account__c)) {
                byAccount.put(m.Account__c, new List<Membership__c>());
            }
            byAccount.get(m.Account__c).add(m);
        }
        return byAccount;
    }

    private Membership_Contact_Role__c createMemberRole(Id contactId, Membership__c membership) {
        return new Membership_Contact_Role__c(
            Name = membership.Name + ' ' + String.valueOf(Date.today().year()),
            Contact__c = contactId,
            Membership__c = membership.Id,
            Role__c = cs.getHouseholdMemberRole(),
            Start_Date__c = Date.today(),
            End_Date__c = membership.End_Date__c
        );
    }
}
