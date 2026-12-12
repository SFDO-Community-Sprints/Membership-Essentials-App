/**
* Created by ChrisPifer on 2/10/2021.
*/
 /*
* Created by ChrisPifer on 9/24/2020.
*/

// TODO(flow-migration): Dispatches Membership__c after-insert and after-update trigger events to sync Primary_Contact__c with Membership_Contact_Role__c records and roll up primary memberships to Account and Contact.
public with sharing class MembershipHandler extends TriggerHandler{
    
    private Map<Id, Membership__c> newMembershipsMap;
    private Map<Id, Membership__c> oldMembershipsMap;
    @TestVisible private ConfigurationService cs;
    
    public MembershipHandler(){
        cs = new ConfigurationService();
        this.newMembershipsMap = (Map<Id, Membership__c>) Trigger.newMap;
        if (Trigger.oldMap != null) {
            this.oldMembershipsMap = (Map<Id, Membership__c>) Trigger.oldMap;
        } else {
            this.oldMembershipsMap = new Map<Id, Membership__c>();
        }
    }
    
    public override void afterInsert(){
        managePrimaryContactRole();
        new MembershipContactRoleService().addContactRolesForNewMemberships(newMembershipsMap.values());
        
        Set<Id> contactSet = new Set<Id>();
        Set<Id> accountSet = new Set<Id>();
       // ConfigurationService cs = new ConfigurationService();
        
        for(Membership__c m : (List<Membership__c>)Trigger.new){
            //Anything we can do to prevent this running every time?!
            // always check for changes: status, end date, primary, do not expire
            // statuses = current or renewal
            // if end date > Today or do not expire is changed
            // primary is changed
            
            // if new and active, call service 
            if(m.Primary__c == true 
               && cs.getActiveMembershipStatuses().contains(m.Status__c)
               && (m.End_Date__c >= System.today() || m.Does_Not_Expire__c == true)) {
                   if(m.Primary_Contact__c != null) {
                       contactSet.add(m.Primary_Contact__c);
                   }
                   if(m.Account__c != null) {
                       accountSet.add(m.Account__c);
                   }
               }
            
        }
        MembershipService ms = new MembershipService();
        if(contactSet.size() > 0) {
            ms.rollupPrimaryMembershipContact(contactSet);
        }
        if(accountSet.size() > 0) {
            ms.rollupPrimaryMembershipAccount(accountSet);
        }
        
    }
   
    
    public override void afterUpdate(){
        managePrimaryContactRole();
    }

    // The submission flow can assign the primary after the contact already has a role.
    private void managePrimaryContactRole() {
        Map<Id, Id> toPromote = new Map<Id, Id>();
        Map<Id, Id> toDemote = new Map<Id, Id>();
        for (Membership__c membership : newMembershipsMap.values()) {
            Membership__c previous = oldMembershipsMap.get(membership.Id);
            Id oldPrimary = previous == null ? null : previous.Primary_Contact__c;
            if (oldPrimary == membership.Primary_Contact__c) {
                continue;
            }
            if (oldPrimary != null) {
                toDemote.put(membership.Id, oldPrimary);
            }
            if (membership.Primary_Contact__c != null) {
                toPromote.put(membership.Id, membership.Primary_Contact__c);
            }
        }

        if (toPromote.isEmpty() && toDemote.isEmpty()) {
            return;
        }

        List<Membership_Contact_Role__c> toUpdate = new List<Membership_Contact_Role__c>();
        for (Membership_Contact_Role__c role : [
            SELECT Id, Name, Contact__c, Membership__c
            FROM Membership_Contact_Role__c
            WHERE (Membership__c IN :toPromote.keySet() AND Contact__c IN :toPromote.values())
               OR (Membership__c IN :toDemote.keySet() AND Contact__c IN :toDemote.values())
        ]) {
            if (toDemote.get(role.Membership__c) == role.Contact__c) {
                toUpdate.add(demoteRole(role));
            } else if (toPromote.get(role.Membership__c) == role.Contact__c) {
                toUpdate.add(promoteRole(role));
                toPromote.remove(role.Membership__c);
            }
        }

        List<Membership_Contact_Role__c> toInsert = new List<Membership_Contact_Role__c>();
        for (Id membershipId : toPromote.keySet()) {
            toInsert.add(new Membership_Contact_Role__c(
                Name = cs.getPrimaryMember(),
                Contact__c = toPromote.get(membershipId),
                Membership__c = membershipId,
                Is_Primary__c = true,
                Start_Date__c = Date.today()
            ));
        }
        update toUpdate;
        insert toInsert;
    }
    
    private Membership_Contact_Role__c demoteRole(Membership_Contact_Role__c mcr){
        if(mcr.name == cs.getPrimaryMember()){
            mcr.name = cs.getMember();
        }
        mcr.Is_Primary__c = false;
        return mcr;
    }
    
    private Membership_Contact_Role__c promoteRole(Membership_Contact_Role__c mcr){
        mcr.Name = cs.getPrimaryMember();
        mcr.Is_Primary__c = true;
        mcr.Start_Date__c = Date.today();
        return mcr;
    }
}
