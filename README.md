# Task Manager on Salesforce

A small task manager built as a Salesforce DX project. You can create, edit, delete and search tasks
from a Lightning Web Component, and external clients can do the same through an Apex REST API.
All reads and writes go through one Apex service layer (`TaskService`).

| Piece | What it is |
| --- | --- |
| `Task__c` | Custom object: Title (`Name`), Description, Status, Due Date |
| `TaskService` | All logic: validation, search, count, CRUD. `with sharing`, user-mode SOQL/DML |
| `TaskController` | `@AuraEnabled` thin wrapper used by the LWC |
| `TaskRestResource` | `@RestResource` at `/services/apexrest/tasks` for external clients |
| `taskManager` | LWC on the **Task Manager** Lightning app page |
| `Task_Manager_User` | Permission set that grants access to all of the above |

## How to run

These steps start from a clean machine. They use a free Developer Edition org.

1. Install [Node.js LTS](https://nodejs.org) and [Git](https://git-scm.com), then install the Salesforce CLI:

   ```
   npm install -g @salesforce/cli
   sf --version
   ```

2. Get a free Developer Edition org at <https://developer.salesforce.com/signup>, then clone the repo and log in
   (a browser opens; sign in there):

   ```
   git clone https://github.com/repetyte/Salesforce-Assessment-Build-a-Task-Manager-with-an-AI-Coding-Agent.git
   cd Salesforce-Assessment-Build-a-Task-Manager-with-an-AI-Coding-Agent
   sf org login web --alias taskmgr --set-default
   ```

3. Deploy the metadata, give yourself access and load the sample data:

   ```
   sf project deploy start --source-dir force-app --wait 10
   sf org assign permset --name Task_Manager_User
   sf data import tree --plan data/data-plan.json
   ```

4. Run the Apex tests:

   ```
   sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 10
   ```

5. Open the org, then pick the app from the App Launcher (grid icon, top left) > **Task Manager**:

   ```
   sf org open
   ```

   Don't open the page directly with `sf org open --path lightning/n/Task_Manager`. Salesforce shows the page
   inside whichever app you used last and adds it to that app's navigation bar as a temporary tab. The
   Task Manager tab belongs only to the Task Manager app.

6. Try the REST API with the CLI's authenticated request command (no connected app or token handling needed):

   ```
   sf api request rest services/apexrest/tasks/count
   sf api request rest "services/apexrest/tasks?q=invoice"
   sf api request rest services/apexrest/tasks -X POST -H Content-Type:application/json -b '{"title":"Water the plants","dueDate":"2027-01-15"}'
   sf api request rest services/apexrest/tasks/<id> -X PATCH -H Content-Type:application/json -b '{"status":"Completed"}'
   sf api request rest services/apexrest/tasks/<id> -X DELETE
   ```

   On Git Bash for Windows, run `export MSYS_NO_PATHCONV=1` first, or Git Bash rewrites paths that start with `/`.

### REST API

| Method and path | Result |
| --- | --- |
| `GET /tasks` | 200, up to 200 tasks ordered by due date. `?q=word` searches title and description |
| `GET /tasks/count` | 200, `{"count": n}` |
| `GET /tasks/{id}` | 200, or 404 |
| `POST /tasks` | 201 with the created task, or 400 |
| `PATCH /tasks/{id}` | 200 with the updated task; only the keys sent are changed. 400 or 404 |
| `DELETE /tasks/{id}` | 204 with no body, or 404 |

Task JSON: `{"id", "title", "description", "status", "dueDate"}`, with `dueDate` as `YYYY-MM-DD`.
Errors: `{"error": "message"}` with 400 (bad input), 403 (no access), 404 (not found) or 500.

## Stack

- Salesforce Platform, Developer Edition org, API version 68.0
- Apex: service layer, `@AuraEnabled` controller, `@RestResource`, Apex tests
- Lightning Web Components with Salesforce Lightning Design System (SLDS) styling
- Salesforce CLI 2.162.7 (`sf`) for deploy, tests, data import and REST calls
- Claude Code as the AI coding agent; VS Code; Git and GitHub

## AI prompt

<!-- PLACEHOLDER: paste the exact build prompt sent to the AI coding agent here, then each follow-up prompt in order. -->

_To be filled in by Hendrixon._

## Decisions and assumptions

- **Object label "Task Item".** The API name is `Task__c` as required. I gave it the label "Task Item"
  so it is not confused with Salesforce's standard Task (activities) object in the App Launcher and search.
- **All logic in `TaskService`.** The controller and the REST resource only translate inputs and errors.
  That is why the same rules apply in the UI and the API.
- **Security.** All three classes are `with sharing`. Every query uses `WITH USER_MODE` and every DML runs
  `as user`, so object permissions, field-level security and sharing are enforced for the caller.
  The permission set grants only `Task__c` CRUD (no View All or Modify All), FLS on Description and Status,
  and access to the two entry-point classes.
- **Exactly three statuses** are enforced twice. `TaskService` does an exact, case-sensitive check
  (`pending` is rejected), and the field is a restricted picklist, so the database also rejects other values.
- **Status is not a required field.** It is required by the `Status_Required` validation rule instead.
  Salesforce does not allow FLS on required fields, and the brief asks for FLS on Status in the permission set.
  A blank status on create defaults to Pending.
- **Title** is trimmed, must not be blank (service check plus the `Title_Not_Blank` validation rule)
  and is limited to 80 characters.
- **Search** is case-insensitive "contains" on title and description using a bind variable. `%`, `_` and `\`
  are escaped, so typing `%` matches a literal percent sign instead of every record.
- **Count** is `SELECT COUNT() FROM Task__c WITH USER_MODE`, the tasks the running user can see.
  During a search, or when there are more than 200 tasks, the UI shows "Showing X of Y".
- **Reads are not cacheable.** After every create, edit or delete, the LWC fetches the list and the count
  again, so the screen always matches the database without a page reload.
- **Dates do not shift by time zone.** Due dates stay `YYYY-MM-DD` strings in the LWC. "Today" (for the
  Overdue badge) is calculated in the user's Salesforce time zone, and dates are formatted as UTC.
- **Overdue** means the due date is before today and the status is not Completed. Past due dates are allowed.
- **Sharing model is Public Read/Write.** Every user with the permission set sees and edits all tasks.
  There are no owners or assignees in the UI.
- **The `Task__c` tab is "Available", not part of the app.** The app only contains the Task Manager page,
  so normal users work through the LWC. Admins can still open the standard tab from the App Launcher.
- **REST is strict.** Unknown JSON keys, wrong types and invalid dates (for example `2027-02-30`) return 400
  instead of being ignored.
- **Seed data** uses fixed dates. Two tasks are overdue as of 2026-12-18; more will become overdue as time passes.

## What I tested

All results below come from commands I ran against my Developer Edition org on 2026-12-18.

**Apex tests: 52 of 52 pass** (`sf apex run test --test-level RunLocalTests --code-coverage`).

| Class | Coverage |
| --- | --- |
| `TaskService` | 80% |
| `TaskController` | 92% |
| `TaskRestResource` | 98% |

The uncovered lines in `TaskService` are error-handling branches the tests do not trigger, mostly the
translation of database errors that the service's own checks already prevent. The "org-wide coverage" figure the CLI prints also counts other classes that
already existed in my org, so it is lower.

The tests run as a Minimum Access user who has the real `Task_Manager_User` permission set, so they prove
the permission set is enough. By requirement:

| Requirement | Tests |
| --- | --- |
| R1 Create, edit, delete | create saves all fields; partial update changes only the given fields; delete removes the record; update or delete of a missing task gives "not found" |
| R2 Four fields | all four saved and returned; blank or whitespace title rejected (service and validation rule); title over 80 characters rejected; missing due date rejected; past due date allowed |
| R3 Three statuses | `Done`, `Blocked`, `pending` and null rejected by the service; `Archived` rejected by the restricted picklist on a direct insert; picklist has exactly three values with label = API name; REST POST and PATCH with a bad status return 400 |
| R4 Search | finds by a word in the title and by a word in the description; case-insensitive; partial words; `%` and `_` match only records that contain them |
| R5 Count | equals `SELECT COUNT() FROM Task__c` for the running user; changes after create and delete |
| R7 UI only through Apex | `grep` for `uiRecordApi`, `lightning-record-form` and `lightning-record-edit-form` in `force-app`: no matches |
| R8 REST | GET list, search, count and by id; POST 201; PATCH 200; DELETE 204; 400 for bad input and malformed JSON; 404 for missing or invalid ids; error body is `{"error": ...}` |
| Bulk | creating 200 tasks uses 1 DML statement and 1 query; count is 203 while the list is capped at 200 |
| Access | a user without the permission set is denied by the service (list, search, count, create, update, delete), gets an `AuraHandledException` from the controller and a 403 from REST |

**Live REST check** with `sf api request rest` against the deployed API: count returned 200, POST returned 201,
POST with status `Done` and POST with a blank title returned 400, PATCH and GET returned 200, `?q=%` returned `[]`,
DELETE returned 204, and a repeat DELETE and GET on that id returned 404.

**Seed data** after `sf data import tree`: REST count is 8, `?q=invoice` returns 2 tasks, SOQL shows 2 overdue
tasks and 1 without a description.

**A problem the tests caught.** The first run of `TaskSecurityTest` failed: `SELECT COUNT() ... WITH USER_MODE`
throws `System.SecurityException` instead of `QueryException` when the user has no access, so the count leaked a
raw exception. `TaskService` now catches both on every query, and the test passes.

**Not yet tested by me:** the LWC in a browser, including the 375 px width check (R6), the toasts, the modal and
the delete confirmation. LWC Jest tests and ESLint were not run.

## Known issues

- **200-row limit.** The list shows at most 200 tasks (ordered by due date). The count is not capped, and the
  UI shows "Showing 200 of N". There is no paging.
- **No owners or assignees.** Every user with the permission set sees and edits every task.
- **Salesforce mobile app untested.** The app and page are enabled for phone, but I have not tried them in the
  Salesforce mobile app.
- **Last write wins.** If two people edit the same task at the same time, the later save overwrites the earlier one.
- Running the data import twice creates duplicate tasks (the seed file has no external Id).
- The LWC has no automated Jest tests.
