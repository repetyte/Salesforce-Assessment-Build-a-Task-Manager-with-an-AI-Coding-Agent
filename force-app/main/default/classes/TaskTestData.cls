/**
 * Shared test fixtures: a test user with Task__c access and a few fictional tasks.
 * Tests run as this user (System.runAs) so the user-mode CRUD/FLS checks in
 * TaskService are exercised the same way a real user would hit them.
 */
@IsTest
public class TaskTestData {
    public static final String TASK_USER_EMAIL = 'task.tester@example.invalid';

    /**
     * Creates a user on the Minimum Access profile. With grantAccess = true the user
     * also gets a test-only permission set with Task__c CRUD and FLS on Description__c
     * and Status__c (Name and Due_Date__c are required, so always accessible).
     */
    public static User createUser(String email, Boolean grantAccess) {
        Profile minimum = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce' LIMIT 1];
        String unique = EncodingUtil.convertToHex(Crypto.generateAesKey(128)).left(10);
        User u = new User(
            Alias = 'tsk' + unique.left(5),
            Email = email,
            EmailEncodingKey = 'UTF-8',
            FirstName = 'Test',
            LastName = 'Tasker',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = minimum.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'task.tester.' + unique + '@example.invalid'
        );
        // Setup-object DML runs in its own runAs block to avoid mixed-DML errors.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            if (grantAccess) {
                PermissionSet ps = createAccessPermissionSet();
                insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
            }
        }
        return u;
    }

    public static User getTaskUser() {
        return [SELECT Id FROM User WHERE Email = :TASK_USER_EMAIL ORDER BY CreatedDate DESC LIMIT 1];
    }

    private static PermissionSet createAccessPermissionSet() {
        PermissionSet ps = new PermissionSet(Name = 'Task_Test_Access', Label = 'Task Test Access');
        insert ps;
        insert new ObjectPermissions(
            ParentId = ps.Id,
            SobjectType = 'Task__c',
            PermissionsRead = true,
            PermissionsCreate = true,
            PermissionsEdit = true,
            PermissionsDelete = true
        );
        insert new List<FieldPermissions>{
            new FieldPermissions(
                ParentId = ps.Id,
                SobjectType = 'Task__c',
                Field = 'Task__c.Description__c',
                PermissionsRead = true,
                PermissionsEdit = true
            ),
            new FieldPermissions(
                ParentId = ps.Id,
                SobjectType = 'Task__c',
                Field = 'Task__c.Status__c',
                PermissionsRead = true,
                PermissionsEdit = true
            )
        };
        return ps;
    }

    /** Three fictional tasks with distinct words for search tests. */
    public static List<Task__c> buildTasks() {
        Date today = Date.today();
        return new List<Task__c>{
            new Task__c(
                Name = 'Plan quarterly budget review',
                Description__c = 'Gather Alpha figures from the finance team',
                Status__c = 'Pending',
                Due_Date__c = today.addDays(5)
            ),
            new Task__c(Name = 'Book venue for team offsite', Status__c = 'In Progress', Due_Date__c = today.addDays(-2)),
            new Task__c(
                Name = 'Write onboarding guide',
                Description__c = 'Include the zephyr checklist',
                Status__c = 'Completed',
                Due_Date__c = today.addDays(10)
            )
        };
    }
}
