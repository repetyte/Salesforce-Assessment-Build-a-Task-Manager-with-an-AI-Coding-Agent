/**
 * Shared test fixtures: a test user with Task__c access and a few fictional tasks.
 * Tests run as this user (System.runAs) so the user-mode CRUD/FLS checks in
 * TaskService are exercised the same way a real user would hit them.
 */
@IsTest
public class TaskTestData {
    public static final String TASK_USER_EMAIL = 'task.tester@example.invalid';

    public static final String NO_ACCESS_USER_EMAIL = 'no.access.tester@example.invalid';
    public static final String PERMISSION_SET_NAME = 'Task_Manager_User';

    /**
     * Creates a user on the Minimum Access profile (no Task__c access of its own).
     * With grantAccess = true the user is assigned the real Task_Manager_User
     * permission set, so every test also proves that permission set is sufficient.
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
                PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :PERMISSION_SET_NAME LIMIT 1];
                insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
            }
        }
        return u;
    }

    public static User getTaskUser() {
        return getUserByEmail(TASK_USER_EMAIL);
    }

    public static User getNoAccessUser() {
        return getUserByEmail(NO_ACCESS_USER_EMAIL);
    }

    private static User getUserByEmail(String email) {
        return [SELECT Id FROM User WHERE Email = :email ORDER BY CreatedDate DESC LIMIT 1];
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
