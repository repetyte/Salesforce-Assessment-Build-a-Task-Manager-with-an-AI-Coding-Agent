/**
 * REST API for external clients: /services/apexrest/tasks
 *
 *   GET    /tasks            list (max 200), optional ?q= search     200
 *   GET    /tasks/count      {"count": n}                            200
 *   GET    /tasks/{id}       one task                                200 / 404
 *   POST   /tasks            create from JSON body                   201 / 400
 *   PATCH  /tasks/{id}       partial update from JSON body           200 / 400 / 404
 *   DELETE /tasks/{id}       delete                                  204 / 404
 *
 * JSON keys: id, title, description, status, dueDate (YYYY-MM-DD).
 * Errors: {"error": "..."} with 400 (bad input), 403 (no access), 404 (not found) or 500.
 * Thin wrapper: parsing and status codes only; all rules live in TaskService.
 */
@RestResource(urlMapping='/tasks/*')
global with sharing class TaskRestResource {
    private static final Set<String> ALLOWED_KEYS = new Set<String>{ 'title', 'description', 'status', 'dueDate' };
    private static final Pattern ISO_DATE = Pattern.compile('^\\d{4}-\\d{2}-\\d{2}$');

    @HttpGet
    global static void handleGet() {
        try {
            String segment = pathSegment();
            if (segment == null) {
                respond(200, toJsonList(TaskService.getTasks(RestContext.request.params.get('q'))));
            } else if (segment == 'count') {
                respond(200, new Map<String, Object>{ 'count' => TaskService.countTasks() });
            } else {
                respond(200, toJson(TaskService.getTask(parseId(segment))));
            }
        } catch (Exception e) {
            respondError(e);
        }
    }

    @HttpPost
    global static void handlePost() {
        try {
            if (pathSegment() != null) {
                throw new TaskService.ValidationException('POST is only allowed on /tasks. Use PATCH to update a task.');
            }
            Task__c input = parseBody(new Task__c());
            respond(201, toJson(TaskService.createTasks(new List<Task__c>{ input })[0]));
        } catch (Exception e) {
            respondError(e);
        }
    }

    @HttpPatch
    global static void handlePatch() {
        try {
            Id taskId = requireIdInPath();
            Task__c input = parseBody(new Task__c(Id = taskId));
            if (input.getPopulatedFieldsAsMap().size() == 1) {
                throw new TaskService.ValidationException('Request body has no fields to update.');
            }
            respond(200, toJson(TaskService.updateTasks(new List<Task__c>{ input })[0]));
        } catch (Exception e) {
            respondError(e);
        }
    }

    @HttpDelete
    global static void handleDelete() {
        try {
            TaskService.deleteTasks(new List<Id>{ requireIdInPath() });
            respond(204, null);
        } catch (Exception e) {
            respondError(e);
        }
    }

    // -------------------------------------------------------------- request parsing

    /** The part of the path after /tasks/, or null for the collection itself. */
    private static String pathSegment() {
        String uri = RestContext.request.requestURI == null ? '' : RestContext.request.requestURI;
        Integer start = uri.indexOf('/tasks');
        String rest = start < 0 ? '' : uri.substring(start + '/tasks'.length());
        rest = rest.removeStart('/').removeEnd('/');
        if (String.isBlank(rest)) {
            return null;
        }
        if (rest.contains('/')) {
            throw new TaskService.NotFoundException('Resource not found.');
        }
        return EncodingUtil.urlDecode(rest, 'UTF-8');
    }

    private static Id requireIdInPath() {
        String segment = pathSegment();
        if (segment == null) {
            throw new TaskService.ValidationException('A task id is required in the URL: /tasks/{id}.');
        }
        return parseId(segment);
    }

    private static Id parseId(String value) {
        try {
            Id parsed = Id.valueOf(value);
            if (parsed.getSObjectType() == Task__c.SObjectType) {
                return parsed;
            }
        } catch (StringException e) {
            // not an Id: treated as not found below
        }
        throw new TaskService.NotFoundException('Task not found.');
    }

    /** Copies only the keys present in the JSON body onto target. */
    private static Task__c parseBody(Task__c target) {
        Blob raw = RestContext.request.requestBody;
        Object parsed;
        try {
            parsed = raw == null ? null : JSON.deserializeUntyped(raw.toString());
        } catch (JSONException e) {
            throw new TaskService.ValidationException('Request body is not valid JSON.');
        }
        if (!(parsed instanceof Map<String, Object>)) {
            throw new TaskService.ValidationException('Request body must be a JSON object.');
        }
        Map<String, Object> body = (Map<String, Object>) parsed;
        for (String key : body.keySet()) {
            if (!ALLOWED_KEYS.contains(key)) {
                throw new TaskService.ValidationException(
                    'Unknown field "' + key + '". Allowed fields: title, description, status, dueDate.'
                );
            }
        }
        if (body.containsKey('title')) {
            target.Name = readString(body, 'title');
        }
        if (body.containsKey('description')) {
            target.Description__c = readString(body, 'description');
        }
        if (body.containsKey('status')) {
            target.Status__c = readString(body, 'status');
        }
        if (body.containsKey('dueDate')) {
            target.Due_Date__c = readDate(body, 'dueDate');
        }
        return target;
    }

    private static String readString(Map<String, Object> body, String key) {
        Object value = body.get(key);
        if (value != null && !(value instanceof String)) {
            throw new TaskService.ValidationException('"' + key + '" must be a string.');
        }
        return (String) value;
    }

    private static Date readDate(Map<String, Object> body, String key) {
        String value = readString(body, key);
        if (value == null) {
            return null;
        }
        Date parsed;
        if (ISO_DATE.matcher(value).matches()) {
            try {
                parsed = Date.valueOf(value);
            } catch (TypeException e) {
                parsed = null;
            }
        }
        // Round trip rejects dates that roll over, such as 2027-02-30.
        if (parsed == null || String.valueOf(parsed) != value) {
            throw new TaskService.ValidationException('"' + key + '" must be a valid date in YYYY-MM-DD format.');
        }
        return parsed;
    }

    // -------------------------------------------------------------- responses

    private static Map<String, Object> toJson(Task__c task) {
        return new Map<String, Object>{
            'id' => task.Id,
            'title' => task.Name,
            'description' => task.Description__c,
            'status' => task.Status__c,
            'dueDate' => task.Due_Date__c == null ? null : String.valueOf(task.Due_Date__c)
        };
    }

    private static List<Map<String, Object>> toJsonList(List<Task__c> tasks) {
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        for (Task__c task : tasks) {
            rows.add(toJson(task));
        }
        return rows;
    }

    private static void respond(Integer statusCode, Object body) {
        RestResponse res = RestContext.response;
        res.statusCode = statusCode;
        if (body != null) {
            res.addHeader('Content-Type', 'application/json');
            res.responseBody = Blob.valueOf(JSON.serialize(body));
        }
    }

    private static void respondError(Exception e) {
        Integer statusCode = 500;
        String message = 'Unexpected error. Please try again later.';
        if (e instanceof TaskService.ValidationException) {
            statusCode = 400;
            message = e.getMessage();
        } else if (e instanceof TaskService.NotFoundException) {
            statusCode = 404;
            message = e.getMessage();
        } else if (e instanceof TaskService.AccessException) {
            statusCode = 403;
            message = e.getMessage();
        } else if (e instanceof TaskService.TaskException) {
            message = e.getMessage();
        }
        respond(statusCode, new Map<String, Object>{ 'error' => message });
    }
}
