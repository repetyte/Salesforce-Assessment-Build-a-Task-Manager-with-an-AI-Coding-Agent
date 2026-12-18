/**
 * @AuraEnabled entry points for the taskManager LWC. Thin wrapper: every call
 * delegates to TaskService. Errors are rethrown as AuraHandledException so the
 * component gets a readable message; unexpected errors get a generic message
 * instead of internal details.
 *
 * Reads are not cacheable on purpose: the component calls them again after every
 * write, and a cached response would show stale data.
 */
public with sharing class TaskController {
    @AuraEnabled
    public static List<Task__c> getTasks(String searchTerm) {
        try {
            return TaskService.getTasks(searchTerm);
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static Integer getTaskCount() {
        try {
            return TaskService.countTasks();
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static Task__c createTask(String title, String description, String status, Date dueDate) {
        try {
            Task__c input = new Task__c(Name = title, Description__c = description, Status__c = status, Due_Date__c = dueDate);
            return TaskService.createTasks(new List<Task__c>{ input })[0];
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static Task__c updateTask(Id taskId, String title, String description, String status, Date dueDate) {
        try {
            Task__c input = new Task__c(
                Id = taskId,
                Name = title,
                Description__c = description,
                Status__c = status,
                Due_Date__c = dueDate
            );
            return TaskService.updateTasks(new List<Task__c>{ input })[0];
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    @AuraEnabled
    public static void deleteTask(Id taskId) {
        try {
            TaskService.deleteTasks(new List<Id>{ taskId });
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    private static AuraHandledException toAuraException(Exception e) {
        String message = e instanceof TaskService.TaskException
            ? e.getMessage()
            : 'Something went wrong. Please try again or contact your administrator.';
        AuraHandledException auraError = new AuraHandledException(message);
        auraError.setMessage(message); // so tests and logs see the same text the user sees
        return auraError;
    }
}
