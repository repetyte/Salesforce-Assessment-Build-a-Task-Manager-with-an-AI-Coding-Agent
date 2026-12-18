/**
 * TaskService tests, one group per requirement. Every test runs as a user with
 * Task__c access so user-mode CRUD/FLS is enforced exactly as in production.
 */
@IsTest
private class TaskServiceTest {
    @TestSetup
    static void setup() {
        User u = TaskTestData.createUser(TaskTestData.TASK_USER_EMAIL, true);
        System.runAs(u) {
            insert TaskTestData.buildTasks();
        }
    }

    private static Task__c newTask(String title, String status, Date dueDate) {
        return new Task__c(Name = title, Status__c = status, Due_Date__c = dueDate);
    }

    private static void assertValidationError(Task__c input, Boolean isUpdate, String expectedFragment) {
        try {
            if (isUpdate) {
                TaskService.updateTasks(new List<Task__c>{ input });
            } else {
                TaskService.createTasks(new List<Task__c>{ input });
            }
            Assert.fail('Expected a ValidationException containing "' + expectedFragment + '"');
        } catch (TaskService.ValidationException e) {
            Assert.isTrue(e.getMessage().contains(expectedFragment), 'Unexpected message: ' + e.getMessage());
        }
    }

    // ------------------------------------------------------------ R1, R2: create / update / delete

    @IsTest
    static void createTask_savesAllFourFields_trimsTitle_defaultsStatus() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c input = new Task__c(
                Name = '  Renew parking permit  ',
                Description__c = 'Lot B, second floor',
                Due_Date__c = Date.newInstance(2027, 1, 15)
            );
            Task__c created = TaskService.createTasks(new List<Task__c>{ input })[0];

            Task__c saved = [
                SELECT Name, Description__c, Status__c, Due_Date__c
                FROM Task__c
                WHERE Id = :created.Id
            ];
            Assert.areEqual('Renew parking permit', saved.Name, 'Title is trimmed');
            Assert.areEqual('Lot B, second floor', saved.Description__c);
            Assert.areEqual('Pending', saved.Status__c, 'Blank status defaults to Pending');
            Assert.areEqual(Date.newInstance(2027, 1, 15), saved.Due_Date__c);
        }
    }

    @IsTest
    static void createTask_allowsPastDueDate() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c created = TaskService.createTasks(
                new List<Task__c>{ newTask('File last year receipts', 'Pending', Date.today().addDays(-30)) }
            )[0];
            Assert.areEqual(Date.today().addDays(-30), created.Due_Date__c);
        }
    }

    @IsTest
    static void updateTask_changesOnlyTheGivenFields() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c original = [SELECT Id, Name, Description__c, Due_Date__c FROM Task__c WHERE Name = 'Plan quarterly budget review'];

            Task__c updated = TaskService.updateTasks(
                new List<Task__c>{ new Task__c(Id = original.Id, Status__c = 'In Progress') }
            )[0];

            Assert.areEqual('In Progress', updated.Status__c);
            Assert.areEqual(original.Name, updated.Name, 'Title untouched');
            Assert.areEqual(original.Description__c, updated.Description__c, 'Description untouched');
            Assert.areEqual(original.Due_Date__c, updated.Due_Date__c, 'Due date untouched');
        }
    }

    @IsTest
    static void updateTask_canClearDescription() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c original = [SELECT Id FROM Task__c WHERE Name = 'Plan quarterly budget review'];
            TaskService.updateTasks(new List<Task__c>{ new Task__c(Id = original.Id, Description__c = '') });
            Assert.isNull([SELECT Description__c FROM Task__c WHERE Id = :original.Id].Description__c);
        }
    }

    @IsTest
    static void updateTask_unknownId_throwsNotFound() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c doomed = [SELECT Id FROM Task__c WHERE Name = 'Write onboarding guide'];
            delete doomed;
            try {
                TaskService.updateTasks(new List<Task__c>{ new Task__c(Id = doomed.Id, Name = 'Ghost') });
                Assert.fail('Expected NotFoundException');
            } catch (TaskService.NotFoundException e) {
                Assert.areEqual('Task not found.', e.getMessage());
            }
        }
    }

    @IsTest
    static void updateTask_rejectsFieldsOutsideTheFour() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c original = [SELECT Id FROM Task__c WHERE Name = 'Write onboarding guide'];
            Task__c input = new Task__c(Id = original.Id);
            input.put('OwnerId', UserInfo.getUserId());
            assertValidationError(input, true, 'cannot be changed');
        }
    }

    @IsTest
    static void deleteTask_removesTheRecord() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c target = [SELECT Id FROM Task__c WHERE Name = 'Book venue for team offsite'];
            TaskService.deleteTasks(new List<Id>{ target.Id });
            Assert.areEqual(0, [SELECT COUNT() FROM Task__c WHERE Id = :target.Id]);
            Assert.areEqual(2, TaskService.countTasks());
        }
    }

    @IsTest
    static void deleteTask_alreadyDeleted_throwsNotFound() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c target = [SELECT Id FROM Task__c WHERE Name = 'Book venue for team offsite'];
            TaskService.deleteTasks(new List<Id>{ target.Id });
            try {
                TaskService.deleteTasks(new List<Id>{ target.Id });
                Assert.fail('Expected NotFoundException');
            } catch (TaskService.NotFoundException e) {
                Assert.areEqual('Task not found.', e.getMessage());
            }
        }
    }

    @IsTest
    static void getTask_returnsRecord_orThrowsNotFound() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c existing = [SELECT Id FROM Task__c WHERE Name = 'Write onboarding guide'];
            Assert.areEqual('Write onboarding guide', TaskService.getTask(existing.Id).Name);

            delete existing;
            try {
                TaskService.getTask(existing.Id);
                Assert.fail('Expected NotFoundException for a deleted task');
            } catch (TaskService.NotFoundException e) {
                Assert.areEqual('Task not found.', e.getMessage());
            }
            try {
                TaskService.getTask(UserInfo.getUserId());
                Assert.fail('Expected NotFoundException for an Id of another object');
            } catch (TaskService.NotFoundException e) {
                Assert.areEqual('Task not found.', e.getMessage());
            }
        }
    }

    @IsTest
    static void emptyOrMalformedRequests_areRejected() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c existing = [SELECT Id FROM Task__c WHERE Name = 'Write onboarding guide'];
            List<String> messages = new List<String>();
            try {
                TaskService.createTasks(new List<Task__c>());
            } catch (TaskService.ValidationException e) {
                messages.add(e.getMessage());
            }
            try {
                TaskService.createTasks(new List<Task__c>{ new Task__c(Id = existing.Id, Name = 'x', Due_Date__c = Date.today()) });
            } catch (TaskService.ValidationException e) {
                messages.add(e.getMessage());
            }
            try {
                TaskService.updateTasks(new List<Task__c>{ new Task__c(Name = 'No Id') });
            } catch (TaskService.ValidationException e) {
                messages.add(e.getMessage());
            }
            try {
                TaskService.updateTasks(
                    new List<Task__c>{ new Task__c(Id = existing.Id, Name = 'A'), new Task__c(Id = existing.Id, Name = 'B') }
                );
            } catch (TaskService.ValidationException e) {
                messages.add(e.getMessage());
            }
            try {
                TaskService.deleteTasks(new List<Id>());
            } catch (TaskService.ValidationException e) {
                messages.add(e.getMessage());
            }
            try {
                TaskService.getTasks('x'.repeat(101));
            } catch (TaskService.ValidationException e) {
                messages.add(e.getMessage());
            }
            Assert.areEqual(
                new List<String>{
                    'No tasks to create.',
                    'A new task must not have an Id.',
                    'A task Id is required to update a task.',
                    'The same task cannot be updated twice in one request.',
                    'No tasks to delete.',
                    'Search text must be 100 characters or fewer.'
                },
                messages
            );
            Assert.areEqual('Write onboarding guide', [SELECT Name FROM Task__c WHERE Id = :existing.Id].Name);
        }
    }

    // ------------------------------------------------------------ R2: title and due date rules

    @IsTest
    static void createTask_blankTitle_rejected() {
        System.runAs(TaskTestData.getTaskUser()) {
            assertValidationError(newTask('   ', 'Pending', Date.today()), false, 'Title is required');
            assertValidationError(newTask(null, 'Pending', Date.today()), false, 'Title is required');
            Assert.areEqual(3, TaskService.countTasks(), 'Nothing was inserted');
        }
    }

    @IsTest
    static void updateTask_blankTitle_rejected() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c original = [SELECT Id FROM Task__c WHERE Name = 'Write onboarding guide'];
            assertValidationError(new Task__c(Id = original.Id, Name = '  '), true, 'Title is required');
        }
    }

    @IsTest
    static void createTask_titleOver80Chars_rejected() {
        System.runAs(TaskTestData.getTaskUser()) {
            assertValidationError(newTask('x'.repeat(81), 'Pending', Date.today()), false, '80 characters');
        }
    }

    @IsTest
    static void createTask_missingDueDate_rejected() {
        System.runAs(TaskTestData.getTaskUser()) {
            assertValidationError(newTask('No date', 'Pending', null), false, 'Due date is required');
        }
    }

    @IsTest
    static void titleValidationRule_blocksWhitespaceTitle_atDatabaseLevel() {
        System.runAs(TaskTestData.getTaskUser()) {
            try {
                insert newTask('   ', 'Pending', Date.today());
                Assert.fail('Expected the Title_Not_Blank rule (or required Name) to block the insert');
            } catch (DmlException e) {
                Assert.areEqual(0, [SELECT COUNT() FROM Task__c WHERE Name = '   ']);
            }
        }
    }

    // ------------------------------------------------------------ R3: exactly three statuses

    @IsTest
    static void createTask_unknownStatus_rejected() {
        System.runAs(TaskTestData.getTaskUser()) {
            assertValidationError(newTask('Bad status', 'Done', Date.today()), false, 'Status must be one of');
            assertValidationError(newTask('Wrong case', 'pending', Date.today()), false, 'Status must be one of');
            Assert.areEqual(3, TaskService.countTasks(), 'Nothing was inserted');
        }
    }

    @IsTest
    static void updateTask_unknownStatus_rejected() {
        System.runAs(TaskTestData.getTaskUser()) {
            Task__c original = [SELECT Id FROM Task__c WHERE Name = 'Write onboarding guide'];
            assertValidationError(new Task__c(Id = original.Id, Status__c = 'Blocked'), true, 'Status must be one of');
            assertValidationError(new Task__c(Id = original.Id, Status__c = null), true, 'Status must be one of');
            Assert.areEqual('Completed', [SELECT Status__c FROM Task__c WHERE Id = :original.Id].Status__c);
        }
    }

    @IsTest
    static void restrictedPicklist_blocksUnknownStatus_atDatabaseLevel() {
        System.runAs(TaskTestData.getTaskUser()) {
            try {
                insert newTask('Bypass the service', 'Archived', Date.today());
                Assert.fail('Restricted picklist should reject Archived');
            } catch (DmlException e) {
                Assert.areEqual(StatusCode.INVALID_OR_NULL_FOR_RESTRICTED_PICKLIST, e.getDmlType(0));
            }
        }
    }

    @IsTest
    static void statusPicklist_hasExactlyThreeValues_labelEqualsApiName() {
        List<String> values = new List<String>();
        for (Schema.PicklistEntry entry : Task__c.Status__c.getDescribe().getPicklistValues()) {
            Assert.areEqual(entry.getValue(), entry.getLabel(), 'Label must equal API name');
            values.add(entry.getValue());
        }
        Assert.areEqual(TaskService.STATUSES, values);
        Assert.isTrue(Task__c.Status__c.getDescribe().isRestrictedPicklist());
    }

    // ------------------------------------------------------------ R4: search

    @IsTest
    static void search_findsByWordInTitle() {
        System.runAs(TaskTestData.getTaskUser()) {
            List<Task__c> results = TaskService.getTasks('venue');
            Assert.areEqual(1, results.size());
            Assert.areEqual('Book venue for team offsite', results[0].Name);
        }
    }

    @IsTest
    static void search_findsByWordInDescription_caseInsensitive() {
        System.runAs(TaskTestData.getTaskUser()) {
            List<Task__c> results = TaskService.getTasks('ZEPHYR');
            Assert.areEqual(1, results.size());
            Assert.areEqual('Write onboarding guide', results[0].Name);

            Assert.areEqual(1, TaskService.getTasks('alpha').size(), 'Lower-case search matches "Alpha"');
        }
    }

    @IsTest
    static void search_matchesPartialWords() {
        System.runAs(TaskTestData.getTaskUser()) {
            Assert.areEqual(1, TaskService.getTasks('board').size(), '"board" is inside "onboarding"');
        }
    }

    @IsTest
    static void search_noMatch_returnsEmptyList() {
        System.runAs(TaskTestData.getTaskUser()) {
            Assert.areEqual(0, TaskService.getTasks('nonexistentword').size());
        }
    }

    @IsTest
    static void search_wildcardCharacters_matchLiterally() {
        System.runAs(TaskTestData.getTaskUser()) {
            Assert.areEqual(0, TaskService.getTasks('%').size(), '% must not match everything');
            Assert.areEqual(0, TaskService.getTasks('_').size(), '_ must not match everything');

            TaskService.createTasks(
                new List<Task__c>{
                    newTask('Reach 100% inbox zero', 'Pending', Date.today()),
                    newTask('Rename file_backup', 'Pending', Date.today())
                }
            );
            List<Task__c> percent = TaskService.getTasks('%');
            Assert.areEqual(1, percent.size());
            Assert.areEqual('Reach 100% inbox zero', percent[0].Name);
            List<Task__c> underscore = TaskService.getTasks('_');
            Assert.areEqual(1, underscore.size());
            Assert.areEqual('Rename file_backup', underscore[0].Name);
        }
    }

    @IsTest
    static void escapeLike_escapesBackslashPercentUnderscore() {
        Assert.areEqual('a\\%b\\_c\\\\d', TaskService.escapeLike('a%b_c\\d'));
    }

    @IsTest
    static void blankSearch_returnsAllOrderedByDueDate() {
        System.runAs(TaskTestData.getTaskUser()) {
            List<Task__c> results = TaskService.getTasks('   ');
            Assert.areEqual(3, results.size());
            Assert.areEqual('Book venue for team offsite', results[0].Name, 'Earliest due date first');
            Assert.areEqual('Write onboarding guide', results[2].Name, 'Latest due date last');
        }
    }

    // ------------------------------------------------------------ R5: count

    @IsTest
    static void count_equalsSoqlCountForRunningUser() {
        System.runAs(TaskTestData.getTaskUser()) {
            Assert.areEqual([SELECT COUNT() FROM Task__c], TaskService.countTasks());
            Assert.areEqual(3, TaskService.countTasks());
            TaskService.createTasks(new List<Task__c>{ newTask('One more', 'Pending', Date.today()) });
            Assert.areEqual(4, TaskService.countTasks());
        }
    }

    // ------------------------------------------------------------ bulk and limits

    @IsTest
    static void bulkCreate200_usesOneDmlStatement_andListCapsAt200() {
        List<Task__c> batch = new List<Task__c>();
        for (Integer i = 0; i < 200; i++) {
            batch.add(newTask('Bulk task ' + i, 'Pending', Date.today().addDays(i)));
        }
        System.runAs(TaskTestData.getTaskUser()) {
            Test.startTest();
            List<Task__c> created = TaskService.createTasks(batch);
            Integer dmlUsed = Limits.getDmlStatements();
            Integer queriesUsed = Limits.getQueries();
            Test.stopTest();

            Assert.areEqual(200, created.size());
            Assert.areEqual(1, dmlUsed, 'One insert for 200 rows');
            Assert.areEqual(1, queriesUsed, 'One re-query for 200 rows');
            Assert.areEqual(203, TaskService.countTasks(), 'Count is not capped');
            Assert.areEqual(TaskService.MAX_RESULTS, TaskService.getTasks('').size(), 'List is capped at 200');
        }
    }
}
