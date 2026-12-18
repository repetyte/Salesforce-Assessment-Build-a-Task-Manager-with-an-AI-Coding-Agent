/**
 * All business logic for Task__c records.
 *
 * - Runs "with sharing" and every SOQL query and DML statement runs in user mode,
 *   so the calling user's object permissions, field-level security and sharing apply.
 * - Methods are bulkified: no SOQL or DML inside loops.
 * - Search uses bind variables only, with % and _ escaped so they match literally.
 * - TaskController (LWC) and TaskRestResource (REST) are thin wrappers around this class.
 */
public with sharing class TaskService {
    public static final Integer MAX_RESULTS = 200;
    public static final String STATUS_PENDING = 'Pending';
    public static final List<String> STATUSES = new List<String>{ 'Pending', 'In Progress', 'Completed' };

    private static final Set<String> VALID_STATUSES = new Set<String>(STATUSES);
    private static final Integer TITLE_MAX_LENGTH = 80;
    private static final Integer DESCRIPTION_MAX_LENGTH = 255;
    private static final Integer SEARCH_MAX_LENGTH = 100;

    /** Base type for every error this service raises. */
    public virtual class TaskException extends Exception {
    }
    /** Input is invalid (blank title, unknown status, missing due date, ...). */
    public class ValidationException extends TaskException {
    }
    /** The task does not exist or the user cannot see it. */
    public class NotFoundException extends TaskException {
    }
    /** The user lacks the object or field permissions needed. */
    public class AccessException extends TaskException {
    }

    private enum DmlOperation {
        DO_INSERT,
        DO_UPDATE,
        DO_DELETE
    }

    // ---------------------------------------------------------------- reads

    /**
     * Returns up to MAX_RESULTS tasks ordered by due date, then creation date.
     * A non-blank searchTerm filters case-insensitively on title or description (contains).
     */
    public static List<Task__c> getTasks(String searchTerm) {
        String term = searchTerm == null ? '' : searchTerm.trim();
        if (term.length() > SEARCH_MAX_LENGTH) {
            throw new ValidationException('Search text must be ' + SEARCH_MAX_LENGTH + ' characters or fewer.');
        }
        try {
            if (String.isEmpty(term)) {
                return [
                    SELECT Id, Name, Description__c, Status__c, Due_Date__c, CreatedDate
                    FROM Task__c
                    WITH USER_MODE
                    ORDER BY Due_Date__c ASC, CreatedDate ASC
                    LIMIT :MAX_RESULTS
                ];
            }
            String pattern = '%' + escapeLike(term) + '%';
            return [
                SELECT Id, Name, Description__c, Status__c, Due_Date__c, CreatedDate
                FROM Task__c
                WHERE Name LIKE :pattern OR Description__c LIKE :pattern
                WITH USER_MODE
                ORDER BY Due_Date__c ASC, CreatedDate ASC
                LIMIT :MAX_RESULTS
            ];
        } catch (QueryException e) {
            throw new AccessException('You do not have permission to read tasks.', e);
        } catch (SecurityException e) {
            // COUNT() in user mode throws SecurityException instead of QueryException
            throw new AccessException('You do not have permission to read tasks.', e);
        }
    }

    /** Total number of tasks the running user can see. */
    public static Integer countTasks() {
        try {
            return [SELECT COUNT() FROM Task__c WITH USER_MODE];
        } catch (QueryException e) {
            throw new AccessException('You do not have permission to read tasks.', e);
        } catch (SecurityException e) {
            // COUNT() in user mode throws SecurityException instead of QueryException
            throw new AccessException('You do not have permission to read tasks.', e);
        }
    }

    /** One task by Id; NotFoundException when it does not exist or is not visible. */
    public static Task__c getTask(Id taskId) {
        if (taskId == null || taskId.getSObjectType() != Task__c.SObjectType) {
            throw new NotFoundException('Task not found.');
        }
        List<Task__c> rows = queryByIds(new Set<Id>{ taskId });
        if (rows.isEmpty()) {
            throw new NotFoundException('Task not found.');
        }
        return rows[0];
    }

    // --------------------------------------------------------------- writes

    /**
     * Inserts new tasks. Title is trimmed, a blank status defaults to Pending.
     * Only Title, Description, Status and Due Date are copied from the input.
     */
    public static List<Task__c> createTasks(List<Task__c> tasks) {
        if (tasks == null || tasks.isEmpty()) {
            throw new ValidationException('No tasks to create.');
        }
        List<Task__c> toInsert = new List<Task__c>();
        for (Task__c input : tasks) {
            if (input == null) {
                throw new ValidationException('A task cannot be empty.');
            }
            if (input.Id != null) {
                throw new ValidationException('A new task must not have an Id.');
            }
            toInsert.add(
                new Task__c(
                    Name = cleanTitle(input.Name),
                    Description__c = cleanDescription(input.Description__c),
                    Status__c = String.isBlank(input.Status__c) ? STATUS_PENDING : cleanStatus(input.Status__c),
                    Due_Date__c = cleanDueDate(input.Due_Date__c)
                )
            );
        }
        runDml(DmlOperation.DO_INSERT, toInsert);
        return queryByIds(new Map<Id, Task__c>(toInsert).keySet());
    }

    /**
     * Partial update: only the fields set on each input record are changed
     * (so REST PATCH can send one field). Fields other than Title, Description,
     * Status and Due Date are rejected.
     */
    public static List<Task__c> updateTasks(List<Task__c> tasks) {
        if (tasks == null || tasks.isEmpty()) {
            throw new ValidationException('No tasks to update.');
        }
        Set<Id> ids = new Set<Id>();
        List<Task__c> toUpdate = new List<Task__c>();
        for (Task__c input : tasks) {
            if (input == null || input.Id == null) {
                throw new ValidationException('A task Id is required to update a task.');
            }
            if (input.Id.getSObjectType() != Task__c.SObjectType) {
                throw new NotFoundException('Task not found.');
            }
            if (!ids.add(input.Id)) {
                throw new ValidationException('The same task cannot be updated twice in one request.');
            }
            toUpdate.add(copyChangedFields(input));
        }
        assertAllExist(ids);
        runDml(DmlOperation.DO_UPDATE, toUpdate);
        return queryByIds(ids);
    }

    /** Deletes tasks; NotFoundException if any Id does not exist or is not visible. */
    public static void deleteTasks(List<Id> taskIds) {
        if (taskIds == null || taskIds.isEmpty()) {
            throw new ValidationException('No tasks to delete.');
        }
        Set<Id> ids = new Set<Id>(taskIds);
        if (ids.contains(null)) {
            throw new ValidationException('A task Id is required to delete a task.');
        }
        List<Task__c> existing = queryByIds(ids);
        if (existing.size() != ids.size()) {
            throw new NotFoundException('Task not found.');
        }
        runDml(DmlOperation.DO_DELETE, existing);
    }

    // -------------------------------------------------------------- helpers

    /** Escapes backslash, % and _ so user input matches literally inside LIKE. */
    @TestVisible
    private static String escapeLike(String value) {
        return value.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_');
    }

    private static Task__c copyChangedFields(Task__c input) {
        Task__c target = new Task__c(Id = input.Id);
        for (String field : input.getPopulatedFieldsAsMap().keySet()) {
            switch on field.toLowerCase() {
                when 'id' {
                    continue;
                }
                when 'name' {
                    target.Name = cleanTitle(input.Name);
                }
                when 'description__c' {
                    target.Description__c = cleanDescription(input.Description__c);
                }
                when 'status__c' {
                    target.Status__c = cleanStatus(input.Status__c);
                }
                when 'due_date__c' {
                    target.Due_Date__c = cleanDueDate(input.Due_Date__c);
                }
                when else {
                    throw new ValidationException('Field ' + field + ' cannot be changed.');
                }
            }
        }
        return target;
    }

    private static String cleanTitle(String title) {
        String value = title == null ? '' : title.trim();
        if (value.length() == 0) {
            throw new ValidationException('Title is required.');
        }
        if (value.length() > TITLE_MAX_LENGTH) {
            throw new ValidationException('Title must be ' + TITLE_MAX_LENGTH + ' characters or fewer.');
        }
        return value;
    }

    private static String cleanDescription(String description) {
        if (String.isBlank(description)) {
            return null;
        }
        String value = description.trim();
        if (value.length() > DESCRIPTION_MAX_LENGTH) {
            throw new ValidationException('Description must be ' + DESCRIPTION_MAX_LENGTH + ' characters or fewer.');
        }
        return value;
    }

    /** Exact, case-sensitive match against the three allowed values. */
    private static String cleanStatus(String status) {
        if (status == null || !VALID_STATUSES.contains(status)) {
            throw new ValidationException('Status must be one of: ' + String.join(STATUSES, ', ') + '.');
        }
        return status;
    }

    private static Date cleanDueDate(Date dueDate) {
        if (dueDate == null) {
            throw new ValidationException('Due date is required.');
        }
        return dueDate;
    }

    private static void assertAllExist(Set<Id> ids) {
        if (queryByIds(ids).size() != ids.size()) {
            throw new NotFoundException('Task not found.');
        }
    }

    private static List<Task__c> queryByIds(Set<Id> ids) {
        try {
            return [
                SELECT Id, Name, Description__c, Status__c, Due_Date__c, CreatedDate
                FROM Task__c
                WHERE Id IN :ids
                WITH USER_MODE
                ORDER BY Due_Date__c ASC, CreatedDate ASC
            ];
        } catch (QueryException e) {
            throw new AccessException('You do not have permission to read tasks.', e);
        } catch (SecurityException e) {
            // COUNT() in user mode throws SecurityException instead of QueryException
            throw new AccessException('You do not have permission to read tasks.', e);
        }
    }

    private static void runDml(DmlOperation operation, List<Task__c> rows) {
        try {
            switch on operation {
                when DO_INSERT {
                    insert as user rows;
                }
                when DO_UPDATE {
                    update as user rows;
                }
                when DO_DELETE {
                    delete as user rows;
                }
            }
        } catch (DmlException e) {
            throw translate(e);
        } catch (SecurityException e) {
            throw new AccessException('You do not have permission to change tasks.', e);
        } catch (NoAccessException e) {
            throw new AccessException('You do not have permission to change tasks.', e);
        }
    }

    private static TaskException translate(DmlException e) {
        StatusCode code = e.getDmlType(0);
        String message = e.getDmlMessage(0);
        if (
            code == StatusCode.INSUFFICIENT_ACCESS_OR_READONLY ||
            code == StatusCode.INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY
        ) {
            return new AccessException('You do not have permission to change this task.', e);
        }
        if (code == StatusCode.ENTITY_IS_DELETED) {
            return new NotFoundException('Task not found.', e);
        }
        if (
            code == StatusCode.FIELD_CUSTOM_VALIDATION_EXCEPTION ||
            code == StatusCode.INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST ||
            code == StatusCode.REQUIRED_FIELD_MISSING ||
            code == StatusCode.STRING_TOO_LONG ||
            code == StatusCode.FIELD_INTEGRITY_EXCEPTION
        ) {
            return new ValidationException(message, e);
        }
        return new TaskException(message, e);
    }
}
