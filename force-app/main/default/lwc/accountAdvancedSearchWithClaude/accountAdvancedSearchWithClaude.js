import { LightningElement, track } from 'lwc';
import getIndustrySuggestions from '@salesforce/apex/AccountSearchController.getIndustrySuggestions';
import searchAccounts from '@salesforce/apex/AccountSearchController.searchAccounts';

export default class AccountAdvancedSearchWithClaude extends LightningElement {
    @track name = '';
    @track industry = '';
    @track createdFrom = '';
    @track createdTo = '';
    @track activeStatus = '';
    @track suggestions = [];
    @track showSuggestions = false;
    @track page = 1;
    @track totalSize = 0;
    @track records = [];
    @track searched = false;

    pageSize = 25;
    timer;

    columns = [
        { label: 'Name', fieldName: 'Name', type: 'text' },
        { label: 'Industry', fieldName: 'Industry', type: 'text' },
        { label: 'Active', fieldName: 'Active__c', type: 'boolean' },
        { label: 'Created Date', fieldName: 'CreatedDate', type: 'date', typeAttributes: { year: 'numeric', month: 'short', day: '2-digit' } }
    ];

    activeOptions = [
        { label: '-- Any --', value: '' },
        { label: 'Active', value: 'true' },
        { label: 'Inactive', value: 'false' }
    ];

    handleNameInput(e) {
        this.name = e.target.value;
        this.debouncedSearch();
    }

    handleIndustryInput(e) {
        const q = e.target.value;
        this.industry = q;
        if (!q) {
            this.suggestions = [];
            this.showSuggestions = false;
            return;
        }
        getIndustrySuggestions({ query: q })
            .then(res => {
                this.suggestions = res || [];
                this.showSuggestions = this.suggestions.length > 0;
            })
            .catch(() => {
                this.suggestions = [];
                this.showSuggestions = false;
            });
    }

    selectIndustry(e) {
        const val = e.currentTarget.dataset.value;
        if (val) {
            this.industry = val;
            this.showSuggestions = false;
            this.page = 1;
            this.doSearch();
        }
    }

    handleDateFrom(e) {
        this.createdFrom = e.target.value;
    }

    handleDateTo(e) {
        this.createdTo = e.target.value;
    }

    handleActiveChange(e) {
        this.activeStatus = e.detail.value;
        this.page = 1;
        this.doSearch();
    }

    debouncedSearch() {
        window.clearTimeout(this.timer);
        this.timer = window.setTimeout(() => {
            this.page = 1;
            this.doSearch();
        }, 300);
    }

    doSearch() {
        let isActive = null;
        if (this.activeStatus === 'true') isActive = true;
        else if (this.activeStatus === 'false') isActive = false;

        searchAccounts({
            nameFilter: this.name,
            industry: this.industry,
            createdFromStr: this.createdFrom || null,
            createdToStr: this.createdTo || null,
            isActive: isActive,
            page: this.page,
            pageSize: this.pageSize
        })
        .then(res => {
            this.records = res.records || [];
            this.totalSize = res.totalSize || 0;
            this.searched = true;
        })
        .catch(err => {
            // eslint-disable-next-line no-console
            console.error(err);
        });
    }

    nextPage() {
        if (!this.isNextDisabled) {
            this.page += 1;
            this.doSearch();
        }
    }

    prevPage() {
        if (!this.isPrevDisabled) {
            this.page -= 1;
            this.doSearch();
        }
    }

    get totalPages() {
        return Math.max(1, Math.ceil(this.totalSize / this.pageSize));
    }

    get isPrevDisabled() {
        return this.page <= 1;
    }

    get isNextDisabled() {
        return (this.page * this.pageSize) >= this.totalSize;
    }

    get hasRecords() {
        return this.records.length > 0;
    }

    get showNoResults() {
        return this.searched && this.records.length === 0;
    }

    clearFilters() {
        this.name = '';
        this.industry = '';
        this.createdFrom = '';
        this.createdTo = '';
        this.activeStatus = '';
        this.suggestions = [];
        this.showSuggestions = false;
        this.page = 1;
        this.searched = false;
        this.records = [];
        this.totalSize = 0;
    }
}
