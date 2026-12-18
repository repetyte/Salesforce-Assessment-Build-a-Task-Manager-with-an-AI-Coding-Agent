/**
 * Access control: a user WITHOUT the Task_Manager_User permission set is denied
 * through every entry point (service, LWC controller, REST), and a user WITH it
 * can work with tasks. Proves the user-mode checks are actually enforced.
 */
@IsTest
private class TaskSecurityTest {
    @TestSetup
    static void setup() {
        TaskTestData.createUser(TaskTestData.TASK_USER_EMAIL, true);
        TaskTestData.createUser(TaskTestData.NO_ACCESS_USER_EMAIL, false);
        insert TaskTestData.buildTasks(); // system mode, as the running admin
    }

    private static void assertDenied(String operation, Id taskId) {
        try {
            switch on operation {
                when 'list' {
                    TaskService.getTasks('');
                }
                when 'search' {
                    TaskService.getTasks('venue');
                }
                when 'count' {
                    TaskService.countTasks();
                }
                when 'create' {
                    TaskService.createTasks(new List<Task__c>{ new Task__c(Name = 'Sneaky', Due_Date__c = Date.today()) });
                }
                when 'update' {
                    TaskService.updateTasks(new List<Task__c>{ new Task__c(Id = taskId, Status__c = 'Completed') });
                }
                when 'delete' {
                    TaskService.deleteTasks(new List<Id>{ taskId });
                }
            }
            Assert.fail(operation + ' should be denied without the permission set');
        } catch (TaskService.AccessException e) {
            Assert.isTrue(e.getMessage().startsWith('You do not have permission'), e.getMessage());
        }
    }

    @IsTest
    static void userWithoutPermissionSet_isDeniedByService() {
        // Read the Id as the admin: a user with no object access cannot query Task__c at all.
        Id taskId = [SELECT Id FROM Task__c WHERE Name = 'Plan quarterly budget review'].Id;
        System.runAs(TaskTestData.getNoAccessUser()) {
            for (String operation : new List<String>{ 'list', 'search', 'count', 'create', 'update', 'delete' }) {
                assertDenied(operation, taskId);
            }
        }
        Assert.areEqual(3, [SELECT COUNT() FROM Task__c], 'Nothing was created or deleted');
        Assert.areEqual(0, [SELECT COUNT() FROM Task__c WHERE Status__c = 'Completed' AND Name != 'Write onboarding guide']);
    }

    @IsTest
    static void userWithoutPermissionSet_isDeniedByController() {
        System.runAs(TaskTestData.getNoAccessUser()) {
            try {
                TaskController.getTasks('');
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual('You do not have permission to read tasks.', e.getMessage());
            }
        }
    }

    @IsTest
    static void userWithoutPermissionSet_getsRest403() {
        System.runAs(TaskTestData.getNoAccessUser()) {
            RestContext.request = new RestRequest();
            RestContext.request.httpMethod = 'GET';
            RestContext.request.requestURI = '/tasks';
            RestContext.response = new RestResponse();
            TaskRestResource.handleGet();
            Assert.areEqual(403, RestContext.response.statusCode);
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(RestContext.response.responseBody.toString());
            Assert.areEqual('You do not have permission to read tasks.', body.get('error'));
        }
    }

    @IsTest
    static void userWithPermissionSet_canReadAndWrite() {
        System.runAs(TaskTestData.getTaskUser()) {
            Assert.areEqual(3, TaskService.countTasks(), 'Public Read/Write: sees tasks created by others');
            Task__c created = TaskService.createTasks(
                new List<Task__c>{ new Task__c(Name = 'Allowed task', Due_Date__c = Date.today()) }
            )[0];
            Assert.isNotNull(created.Id);
            Assert.areEqual('Pending', created.Status__c, 'Status__c is readable (FLS granted)');
            TaskService.deleteTasks(new List<Id>{ created.Id });
        }
    }

    @IsTest
    static void permissionSet_grantsExactlyTheExpectedAccess() {
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = :TaskTestData.PERMISSION_SET_NAME];
        ObjectPermissions op = [
            SELECT PermissionsRead, PermissionsCreate, PermissionsEdit, PermissionsDelete, PermissionsViewAllRecords, PermissionsModifyAllRecords
            FROM ObjectPermissions
            WHERE ParentId = :ps.Id AND SobjectType = 'Task__c'
        ];
        Assert.isTrue(op.PermissionsRead && op.PermissionsCreate && op.PermissionsEdit && op.PermissionsDelete, 'CRUD');
        Assert.isFalse(op.PermissionsViewAllRecords || op.PermissionsModifyAllRecords, 'No View/Modify All');

        Set<String> fields = new Set<String>();
        for (FieldPermissions fp : [SELECT Field, PermissionsEdit FROM FieldPermissions WHERE ParentId = :ps.Id AND SobjectType = 'Task__c']) {
            Assert.isTrue(fp.PermissionsEdit, fp.Field + ' is editable');
            fields.add(fp.Field);
        }
        Assert.areEqual(new Set<String>{ 'Task__c.Description__c', 'Task__c.Status__c' }, fields);

        Set<String> classes = new Set<String>();
        for (SetupEntityAccess sea : [
            SELECT SetupEntityId
            FROM SetupEntityAccess
            WHERE ParentId = :ps.Id AND SetupEntityType = 'ApexClass'
        ]) {
            classes.add(sea.SetupEntityId);
        }
        Set<String> expected = new Set<String>();
        for (ApexClass c : [SELECT Id FROM ApexClass WHERE Name IN ('TaskController', 'TaskRestResource') AND NamespacePrefix = null]) {
            expected.add(c.Id);
        }
        Assert.areEqual(expected, classes, 'Only the two entry-point classes');
    }
}
