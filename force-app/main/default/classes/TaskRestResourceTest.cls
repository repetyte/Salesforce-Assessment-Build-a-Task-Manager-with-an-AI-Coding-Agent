/**
 * TaskRestResource tests: every verb, every documented status code, the JSON
 * shape and the error body. Runs as a user with Task__c access.
 */
@IsTest
private class TaskRestResourceTest {
    @TestSetup
    static void setup() {
        User u = TaskTestData.createUser(TaskTestData.TASK_USER_EMAIL, true);
        System.runAs(u) {
            insert TaskTestData.buildTasks();
        }
    }

    private static RestResponse call(String method, String path, String body, Map<String, String> params) {
        RestRequest req = new RestRequest();
        req.httpMethod = method;
        req.requestURI = path;
        req.requestBody = body == null ? null : Blob.valueOf(body);
        if (params != null) {
            req.params.putAll(params);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        switch on method {
            when 'GET' {
                TaskRestResource.handleGet();
            }
            when 'POST' {
                TaskRestResource.handlePost();
            }
            when 'PATCH' {
                TaskRestResource.handlePatch();
            }
            when 'DELETE' {
                TaskRestResource.handleDelete();
            }
        }
        return RestContext.response;
    }

    private static RestResponse call(String method, String path, String body) {
        return call(method, path, body, null);
    }

    private static Object parse(RestResponse res) {
        return JSON.deserializeUntyped(res.responseBody.toString());
    }

    private static Map<String, Object> parseObject(RestResponse res) {
        return (Map<String, Object>) parse(res);
    }

    private static void assertError(RestResponse res, Integer expectedStatus, String expectedFragment) {
        Assert.areEqual(expectedStatus, res.statusCode, 'Body: ' + res.responseBody?.toString());
        Map<String, Object> body = parseObject(res);
        Assert.areEqual(new Set<String>{ 'error' }, body.keySet(), 'Error body has only "error"');
        String message = (String) body.get('error');
        Assert.isTrue(message.contains(expectedFragment), 'Unexpected error: ' + message);
    }

    private static Id idOf(String title) {
        return [SELECT Id FROM Task__c WHERE Name = :title].Id;
    }

    // ------------------------------------------------------------ GET

    @IsTest
    static void getList_returns200_withExpectedJsonShape() {
        System.runAs(TaskTestData.getTaskUser()) {
            RestResponse res = call('GET', '/tasks', null);
            Assert.areEqual(200, res.statusCode);
            Assert.areEqual('application/json', res.headers.get('Content-Type'));
            List<Object> rows = (List<Object>) parse(res);
            Assert.areEqual(3, rows.size());
            Map<String, Object> first = (Map<String, Object>) rows[0];
            Assert.areEqual(new Set<String>{ 'id', 'title', 'description', 'status', 'dueDate' }, first.keySet());
            Assert.areEqual('Book venue for team offsite', first.get('title'), 'Ordered by due date');
            Assert.isNull(first.get('description'), 'Missing description is null');
            Assert.areEqual(String.valueOf(Date.today().addDays(-2)), first.get('dueDate'));
            Assert.isTrue(Pattern.matches('\\d{4}-\\d{2}-\\d{2}', (String) first.get('dueDate')), 'YYYY-MM-DD');
        }
    }

    @IsTest
    static void getWithQuery_searchesTitleAndDescription() {
        System.runAs(TaskTestData.getTaskUser()) {
            List<Object> byDescription = (List<Object>) parse(call('GET', '/tasks', null, new Map<String, String>{ 'q' => 'Zephyr' }));
            Assert.areEqual(1, byDescription.size());
            List<Object> byTitle = (List<Object>) parse(call('GET', '/tasks', null, new Map<String, String>{ 'q' => 'VENUE' }));
            Assert.areEqual(1, byTitle.size());
            List<Object> wildcard = (List<Object>) parse(call('GET', '/tasks', null, new Map<String, String>{ 'q' => '%' }));
            Assert.areEqual(0, wildcard.size(), '% is literal');
        }
    }

    @IsTest
    static void getCount_returnsCountObject() {
        System.runAs(TaskTestData.getTaskUser()) {
            RestResponse res = call('GET', '/tasks/count', null);
            Assert.areEqual(200, res.statusCode);
            Assert.areEqual(new Map<String, Object>{ 'count' => 3 }, parseObject(res));
        }
    }

    @IsTest
    static void getById_returns200_or404() {
        System.runAs(TaskTestData.getTaskUser()) {
            Id taskId = idOf('Write onboarding guide');
            RestResponse ok = call('GET', '/tasks/' + taskId, null);
            Assert.areEqual(200, ok.statusCode);
            Assert.areEqual('Completed', parseObject(ok).get('status'));
            Assert.areEqual(String.valueOf(taskId), parseObject(ok).get('id'));

            delete new Task__c(Id = taskId);
            assertError(call('GET', '/tasks/' + taskId, null), 404, 'Task not found');
            assertError(call('GET', '/tasks/not-an-id', null), 404, 'Task not found');
            assertError(call('GET', '/tasks/' + UserInfo.getUserId(), null), 404, 'Task not found');
            assertError(call('GET', '/tasks/a/b', null), 404, 'not found');
        }
    }

    // ------------------------------------------------------------ POST

    @IsTest
    static void post_valid_returns201_andPersists() {
        System.runAs(TaskTestData.getTaskUser()) {
            RestResponse res = call('POST', '/tasks', '{"title":"Archive old invoices","description":"2025 folder","dueDate":"2027-03-31"}');
            Assert.areEqual(201, res.statusCode);
            Map<String, Object> body = parseObject(res);
            Assert.areEqual('Pending', body.get('status'), 'Status defaults to Pending');
            Assert.areEqual('2027-03-31', body.get('dueDate'));

            Task__c saved = [SELECT Name, Description__c, Status__c, Due_Date__c FROM Task__c WHERE Id = :Id.valueOf((String) body.get('id'))];
            Assert.areEqual('Archive old invoices', saved.Name);
            Assert.areEqual('2025 folder', saved.Description__c);
            Assert.areEqual(Date.newInstance(2027, 3, 31), saved.Due_Date__c);
        }
    }

    @IsTest
    static void post_invalidStatus_returns400_andCreatesNothing() {
        System.runAs(TaskTestData.getTaskUser()) {
            assertError(call('POST', '/tasks', '{"title":"X","status":"Done","dueDate":"2027-01-01"}'), 400, 'Status must be one of');
            assertError(call('POST', '/tasks', '{"title":"X","status":"completed","dueDate":"2027-01-01"}'), 400, 'Status must be one of');
            Assert.areEqual(3, [SELECT COUNT() FROM Task__c]);
        }
    }

    @IsTest
    static void post_badInput_returns400() {
        System.runAs(TaskTestData.getTaskUser()) {
            assertError(call('POST', '/tasks', '{"title":"   ","dueDate":"2027-01-01"}'), 400, 'Title is required');
            assertError(call('POST', '/tasks', '{"title":"No date"}'), 400, 'Due date is required');
            assertError(call('POST', '/tasks', '{"title":"Bad date","dueDate":"2027-02-30"}'), 400, 'valid date');
            assertError(call('POST', '/tasks', '{"title":"Bad date","dueDate":"31/01/2027"}'), 400, 'valid date');
            assertError(call('POST', '/tasks', '{"title":42,"dueDate":"2027-01-01"}'), 400, 'must be a string');
            assertError(call('POST', '/tasks', '{"title":"X","dueDate":"2027-01-01","owner":"me"}'), 400, 'Unknown field "owner"');
            assertError(call('POST', '/tasks', '{not json'), 400, 'not valid JSON');
            assertError(call('POST', '/tasks', '["a"]'), 400, 'JSON object');
            assertError(call('POST', '/tasks', null), 400, 'JSON object');
            assertError(call('POST', '/tasks/' + idOf('Write onboarding guide'), '{"title":"X"}'), 400, 'Use PATCH');
            Assert.areEqual(3, [SELECT COUNT() FROM Task__c]);
        }
    }

    // ------------------------------------------------------------ PATCH

    @IsTest
    static void patch_updatesOnlyGivenFields_returns200() {
        System.runAs(TaskTestData.getTaskUser()) {
            Id taskId = idOf('Plan quarterly budget review');
            RestResponse res = call('PATCH', '/tasks/' + taskId, '{"status":"Completed"}');
            Assert.areEqual(200, res.statusCode);
            Map<String, Object> body = parseObject(res);
            Assert.areEqual('Completed', body.get('status'));
            Assert.areEqual('Plan quarterly budget review', body.get('title'), 'Title untouched');
            Assert.areEqual('Gather Alpha figures from the finance team', body.get('description'), 'Description untouched');
        }
    }

    @IsTest
    static void patch_errors_return400_or404() {
        System.runAs(TaskTestData.getTaskUser()) {
            Id taskId = idOf('Plan quarterly budget review');
            assertError(call('PATCH', '/tasks/' + taskId, '{"status":"Blocked"}'), 400, 'Status must be one of');
            assertError(call('PATCH', '/tasks/' + taskId, '{"title":""}'), 400, 'Title is required');
            assertError(call('PATCH', '/tasks/' + taskId, '{"dueDate":null}'), 400, 'Due date is required');
            assertError(call('PATCH', '/tasks/' + taskId, '{}'), 400, 'no fields');
            assertError(call('PATCH', '/tasks', '{"status":"Pending"}'), 400, 'id is required');
            Assert.areEqual('Pending', [SELECT Status__c FROM Task__c WHERE Id = :taskId].Status__c, 'Unchanged');

            delete new Task__c(Id = taskId);
            assertError(call('PATCH', '/tasks/' + taskId, '{"status":"Pending"}'), 404, 'Task not found');
        }
    }

    // ------------------------------------------------------------ DELETE

    @IsTest
    static void delete_returns204_thenRepeatReturns404() {
        System.runAs(TaskTestData.getTaskUser()) {
            Id taskId = idOf('Book venue for team offsite');
            RestResponse res = call('DELETE', '/tasks/' + taskId, null);
            Assert.areEqual(204, res.statusCode);
            Assert.isNull(res.responseBody, '204 has no body');
            Assert.areEqual(0, [SELECT COUNT() FROM Task__c WHERE Id = :taskId]);

            assertError(call('DELETE', '/tasks/' + taskId, null), 404, 'Task not found');
            assertError(call('DELETE', '/tasks', null), 400, 'id is required');
        }
    }
}
