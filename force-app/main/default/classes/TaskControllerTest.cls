/**
 * TaskController is a thin wrapper, so these tests check the wiring (each method
 * reaches TaskService) and that errors arrive as AuraHandledException with the
 * service's readable message.
 */
@IsTest
private class TaskControllerTest {
    @TestSetup
    static void setup() {
        User u = TaskTestData.createUser(TaskTestData.TASK_USER_EMAIL, true);
        System.runAs(u) {
            insert TaskTestData.buildTasks();
        }
    }

    @IsTest
    static void createUpdateDelete_roundTrip_updatesListAndCount() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c created = TaskController.createTask('Order printer toner', 'Two black cartridges', null, Date.newInstance(2027, 2, 1));
            Assert.areEqual('Pending', created.Status__c);
            Assert.areEqual(4, TaskController.getTaskCount());

            Task__c updated = TaskController.updateTask(created.Id, 'Order printer toner', '', 'Completed', Date.newInstance(2027, 2, 3));
            Assert.areEqual('Completed', updated.Status__c);
            Assert.isNull(updated.Description__c);
            Assert.areEqual(Date.newInstance(2027, 2, 3), updated.Due_Date__c);

            Assert.areEqual(1, TaskController.getTasks('toner').size());
            TaskController.deleteTask(created.Id);
            Assert.areEqual(0, TaskController.getTasks('toner').size());
            Assert.areEqual(3, TaskController.getTaskCount());
        }
    }

    @IsTest
    static void invalidStatus_surfacesAsAuraHandledException() {
        System.runAs(TaskTestData.getTaskUser()) {
            try {
                TaskController.createTask('Bad', null, 'Done', Date.today());
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual('Status must be one of: Pending, In Progress, Completed.', e.getMessage());
            }
        }
    }

    @IsTest
    static void blankTitleOnUpdate_surfacesAsAuraHandledException() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c existing = [SELECT Id FROM Task__c WHERE Name = 'Write onboarding guide'];
            try {
                TaskController.updateTask(existing.Id, '  ', null, 'Pending', Date.today());
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual('Title is required.', e.getMessage());
            }
        }
    }

    @IsTest
    static void deleteMissingTask_surfacesNotFound() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c existing = [SELECT Id FROM Task__c WHERE Name = 'Write onboarding guide'];
            TaskController.deleteTask(existing.Id);
            try {
                TaskController.deleteTask(existing.Id);
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual('Task not found.', e.getMessage());
            }
        }
    }

    @IsTest
    static void searchTooLong_surfacesValidationMessage() {
        System.runAs(TaskTestData.getTaskUser()) {
            try {
                TaskController.getTasks('x'.repeat(101));
                Assert.fail('Expected AuraHandledException');
            } catch (AuraHandledException e) {
                Assert.areEqual('Search text must be 100 characters or fewer.', e.getMessage());
            }
        }
    }
}
