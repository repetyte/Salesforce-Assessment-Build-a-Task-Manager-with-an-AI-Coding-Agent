import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import USER_TIME_ZONE from '@salesforce/i18n/timeZone';
import USER_LOCALE from '@salesforce/i18n/locale';
import getTasks from '@salesforce/apex/TaskController.getTasks';
import getTaskCount from '@salesforce/apex/TaskController.getTaskCount';
import createTask from '@salesforce/apex/TaskController.createTask';
import updateTask from '@salesforce/apex/TaskController.updateTask';
import deleteTask from '@salesforce/apex/TaskController.deleteTask';

const SEARCH_DELAY_MS = 300;
const STATUSES = ['Pending', 'In Progress', 'Completed'];
const STATUS_BADGE_CLASS = {
    Pending: 'slds-badge',
    'In Progress': 'slds-badge slds-badge_inverse',
    Completed: 'slds-badge slds-theme_success'
};

/**
 * Today's date as YYYY-MM-DD in the user's Salesforce time zone.
 * Due dates are plain dates (no time), so they are compared as strings and never
 * converted to a JavaScript Date in local time, which would shift them by a day.
 */
function todayInUserTimeZone() {
    const parts = new Intl.DateTimeFormat('en-US', {
        timeZone: USER_TIME_ZONE,
        year: 'numeric',
        month: '2-digit',
        day: '2-digit'
    }).formatToParts(new Date());
    const get = (type) => parts.find((p) => p.type === type).value;
    return `${get('year')}-${get('month')}-${get('day')}`;
}

/** Formats YYYY-MM-DD for display without any time zone shift (formatted as UTC). */
function formatDueDate(isoDate) {
    if (!isoDate) {
        return '';
    }
    const [year, month, day] = isoDate.split('-').map(Number);
    return new Intl.DateTimeFormat(USER_LOCALE, {
        timeZone: 'UTC',
        year: 'numeric',
        month: 'short',
        day: 'numeric'
    }).format(new Date(Date.UTC(year, month - 1, day)));
}

function errorMessage(error) {
    if (error?.body?.message) {
        return error.body.message;
    }
    if (Array.isArray(error?.body)) {
        return error.body.map((e) => e.message).join(', ');
    }
    return error?.message || 'Unknown error';
}

function emptyForm() {
    return { id: null, title: '', description: '', status: 'Pending', dueDate: todayInUserTimeZone() };
}

export default class TaskManager extends LightningElement {
    tasks = [];
    totalCount = 0;
    searchTerm = '';
    isLoading = false;
    loadError;

    isModalOpen = false;
    isSaving = false;
    form = emptyForm();

    statusOptions = STATUSES.map((value) => ({ label: value, value }));

    searchTimer;
    latestRequest = 0;
    modalFocused = false;

    connectedCallback() {
        this.loadTasks();
    }

    disconnectedCallback() {
        clearTimeout(this.searchTimer);
    }

    // ------------------------------------------------------------ data

    /** Reloads the list and the total count from Apex. Older, slower responses are ignored. */
    async loadTasks() {
        const requestNumber = ++this.latestRequest;
        this.isLoading = true;
        try {
            const [rows, count] = await Promise.all([getTasks({ searchTerm: this.searchTerm }), getTaskCount()]);
            if (requestNumber !== this.latestRequest) {
                return;
            }
            const today = todayInUserTimeZone();
            this.tasks = rows.map((row) => this.toViewModel(row, today));
            this.totalCount = count;
            this.loadError = undefined;
        } catch (error) {
            if (requestNumber !== this.latestRequest) {
                return;
            }
            this.tasks = [];
            this.loadError = errorMessage(error);
        } finally {
            if (requestNumber === this.latestRequest) {
                this.isLoading = false;
            }
        }
    }

    toViewModel(row, today) {
        const dueDate = row.Due_Date__c;
        return {
            id: row.Id,
            title: row.Name,
            description: row.Description__c,
            status: row.Status__c,
            dueDate,
            dueDateLabel: formatDueDate(dueDate),
            isOverdue: Boolean(dueDate) && dueDate < today && row.Status__c !== 'Completed',
            badgeClass: STATUS_BADGE_CLASS[row.Status__c] || 'slds-badge',
            editLabel: `Edit ${row.Name}`,
            deleteLabel: `Delete ${row.Name}`
        };
    }

    // ------------------------------------------------------------ getters

    get hasTasks() {
        return this.tasks.length > 0;
    }

    get showEmptyState() {
        return !this.isLoading && !this.loadError && this.tasks.length === 0;
    }

    get emptyStateMessage() {
        return this.searchTerm.trim()
            ? `No tasks match "${this.searchTerm.trim()}".`
            : 'No tasks yet. Click "New Task" to add one.';
    }

    get countLabel() {
        const isFiltered = this.searchTerm.trim().length > 0 || this.tasks.length < this.totalCount;
        if (isFiltered) {
            return `Showing ${this.tasks.length} of ${this.totalCount}`;
        }
        return `${this.totalCount} ${this.totalCount === 1 ? 'task' : 'tasks'}`;
    }

    get modalTitle() {
        return this.form.id ? 'Edit Task' : 'New Task';
    }

    // ------------------------------------------------------------ search

    handleSearchChange(event) {
        this.searchTerm = event.target.value || '';
        clearTimeout(this.searchTimer);
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.searchTimer = setTimeout(() => this.loadTasks(), SEARCH_DELAY_MS);
    }

    // ------------------------------------------------------------ modal

    handleNew() {
        this.form = emptyForm();
        this.isModalOpen = true;
    }

    handleEdit(event) {
        const task = this.tasks.find((t) => t.id === event.currentTarget.dataset.id);
        if (!task) {
            return;
        }
        this.form = {
            id: task.id,
            title: task.title,
            description: task.description || '',
            status: task.status,
            dueDate: task.dueDate
        };
        this.isModalOpen = true;
    }

    handleFieldChange(event) {
        const field = event.target.dataset.field;
        this.form = { ...this.form, [field]: event.detail.value ?? event.target.value };
    }

    handleModalKeydown(event) {
        if (event.key === 'Escape') {
            this.closeModal();
        }
    }

    closeModal() {
        if (!this.isSaving) {
            this.isModalOpen = false;
        }
    }

    renderedCallback() {
        if (this.isModalOpen && !this.modalFocused) {
            const firstInput = this.template.querySelector('[data-field="title"]');
            if (firstInput) {
                firstInput.focus();
                this.modalFocused = true;
            }
        } else if (!this.isModalOpen) {
            this.modalFocused = false;
        }
    }

    async handleSave() {
        const inputs = [...this.template.querySelectorAll('[data-field]')];
        const allValid = inputs.reduce((valid, input) => input.reportValidity() && valid, true);
        if (!allValid) {
            return;
        }
        const params = {
            title: this.form.title.trim(),
            description: this.form.description,
            status: this.form.status,
            dueDate: this.form.dueDate
        };
        this.isSaving = true;
        try {
            if (this.form.id) {
                await updateTask({ taskId: this.form.id, ...params });
                this.toast('Task updated', `"${params.title}" was saved.`, 'success');
            } else {
                await createTask(params);
                this.toast('Task created', `"${params.title}" was added.`, 'success');
            }
            this.isSaving = false;
            this.closeModal();
            await this.loadTasks();
        } catch (error) {
            this.isSaving = false;
            this.toast('Could not save the task', errorMessage(error), 'error');
        }
    }

    // ------------------------------------------------------------ delete

    async handleDelete(event) {
        const task = this.tasks.find((t) => t.id === event.currentTarget.dataset.id);
        if (!task) {
            return;
        }
        const confirmed = await LightningConfirm.open({
            label: 'Delete task?',
            message: `"${task.title}" will be permanently deleted.`,
            theme: 'warning'
        });
        if (!confirmed) {
            return;
        }
        this.isLoading = true;
        try {
            await deleteTask({ taskId: task.id });
            this.toast('Task deleted', `"${task.title}" was deleted.`, 'success');
        } catch (error) {
            this.toast('Could not delete the task', errorMessage(error), 'error');
        }
        await this.loadTasks();
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
