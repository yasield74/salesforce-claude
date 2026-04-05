public with sharing class AccountSearchController {

    /**
     * Returns up to 5 Industry picklist values that contain the given query string.
     * @param query Partial string to match against picklist labels
     * @return List of matching industry values, capped at 5
     */
    @AuraEnabled(cacheable=true)
    public static List<String> getIndustrySuggestions(String query) {
        List<String> results = new List<String>();
        if (String.isBlank(query)) return results;
        Schema.DescribeFieldResult dfr = Account.Industry.getDescribe();
        String qLower = query.toLowerCase();
        for (Schema.PicklistEntry pe : dfr.getPicklistValues()) {
            if (pe.getValue() != null && pe.getValue().toLowerCase().contains(qLower)) {
                results.add(pe.getValue());
                if (results.size() >= 5) break;
            }
        }
        return results;
    }

    public class SearchResult {
        @AuraEnabled public List<Account> records;
        @AuraEnabled public Integer totalSize;
        public SearchResult(List<Account> r, Integer t) {
            records = r;
            totalSize = t;
        }
    }

    /**
     * Searches Accounts by name, industry, created date range, and active status with pagination.
     * @param nameFilter     LIKE filter on Account Name
     * @param industry       Exact match on Account Industry picklist
     * @param createdFromStr ISO date string (yyyy-MM-dd) for CreatedDate lower bound
     * @param createdToStr   ISO date string (yyyy-MM-dd) for CreatedDate upper bound (inclusive, end of day)
     * @param isActive       Filter by Active__c: true = active, false = inactive, null = no filter
     * @param page           1-based page number
     * @param pageSize       Records per page (default 25)
     * @return SearchResult with matching records and total count
     */
    @AuraEnabled
    public static SearchResult searchAccounts(
        String nameFilter,
        String industry,
        String createdFromStr,
        String createdToStr,
        Boolean isActive,
        Integer page,
        Integer pageSize
    ) {
        Integer p  = (page == null || page < 1) ? 1 : page;
        Integer ps = (pageSize == null || pageSize < 1) ? 25 : pageSize;
        Integer offset = (p - 1) * ps;

        List<String> clauses = new List<String>();

        if (!String.isBlank(nameFilter)) {
            String escaped = '%' + String.escapeSingleQuotes(nameFilter) + '%';
            clauses.add('Name LIKE \'' + escaped + '\'');
        }
        if (!String.isBlank(industry)) {
            clauses.add('Industry = \'' + String.escapeSingleQuotes(industry) + '\'');
        }
        if (!String.isBlank(createdFromStr)) {
            Date df = Date.valueOf(createdFromStr);
            Datetime fromDt = Datetime.newInstance(df.year(), df.month(), df.day());
            clauses.add('CreatedDate >= ' + fromDt.formatGMT('yyyy-MM-dd\'T\'HH:mm:ss\'Z\''));
        }
        if (!String.isBlank(createdToStr)) {
            Date dt = Date.valueOf(createdToStr);
            Datetime toDt = Datetime.newInstance(dt.year(), dt.month(), dt.day()).addSeconds(86399);
            clauses.add('CreatedDate <= ' + toDt.formatGMT('yyyy-MM-dd\'T\'HH:mm:ss\'Z\''));
        }
        if (isActive != null) {
            clauses.add('Active__c = \'' + String.valueOf(isActive) + '\'');
        }

        String whereClause = clauses.isEmpty() ? 'Id != null' : String.join(clauses, ' AND ');

        String dataQuery = 'SELECT Id, Name, Industry, Active__c, CreatedDate FROM Account'
            + ' WHERE ' + whereClause
            + ' WITH USER_MODE'
            + ' ORDER BY CreatedDate DESC, Id ASC'
            + ' LIMIT ' + ps
            + ' OFFSET ' + offset;

        List<Account> records = Database.query(dataQuery);

        Integer total = Database.countQuery(
            'SELECT COUNT() FROM Account WHERE ' + whereClause + ' WITH USER_MODE'
        );

        return new SearchResult(records, total);
    }
}
