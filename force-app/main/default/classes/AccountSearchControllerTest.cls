@IsTest
private class AccountSearchControllerTest {
    @TestSetup
    static void setup() {
        List<Account> accts = new List<Account>();

        Account a1 = new Account(Name = 'TestAcct 1', Industry = 'Technology');
        accts.add(a1);

        Account a2 = new Account(Name = 'TestAcct 2', Industry = 'Finance');
        accts.add(a2);

        Account a3 = new Account(Name = 'SampleCo', Industry = 'Technology');
        accts.add(a3);

        insert accts;
    }

    @IsTest
    static void testIndustrySuggestionsMatch() {
        List<String> res = AccountSearchController.getIndustrySuggestions('Tech');
        System.assertNotEquals(null, res, 'Expected non-null suggestions list');
        System.assert(res.size() <= 5, 'Should return at most 5 suggestions');
    }

    @IsTest
    static void testIndustrySuggestionsBlankQuery() {
        List<String> res = AccountSearchController.getIndustrySuggestions('');
        System.assertNotEquals(null, res, 'Expected empty list, not null');
        System.assertEquals(0, res.size(), 'Blank query should return no suggestions');
    }

    @IsTest
    static void testSearchNoFilters() {
        AccountSearchController.SearchResult r = AccountSearchController.searchAccounts(
            null, null, null, null, null, 1, 25
        );
        System.assertNotEquals(null, r, 'Result should not be null');
        System.assert(r.records != null, 'records should not be null');
        System.assert(r.totalSize >= 3, 'Expected at least 3 accounts');
    }

    @IsTest
    static void testSearchByName() {
        AccountSearchController.SearchResult r = AccountSearchController.searchAccounts(
            'TestAcct', null, null, null, null, 1, 25
        );
        System.assertNotEquals(null, r);
        System.assertEquals(2, r.records.size(), 'Expected 2 accounts matching TestAcct');
    }

    @IsTest
    static void testSearchByIndustry() {
        AccountSearchController.SearchResult r = AccountSearchController.searchAccounts(
            null, 'Technology', null, null, null, 1, 25
        );
        System.assertNotEquals(null, r);
        System.assertEquals(2, r.records.size(), 'Expected 2 Technology accounts');
    }

    @IsTest
    static void testSearchByDateRange() {
        String today = String.valueOf(Date.today());
        String yesterday = String.valueOf(Date.today().addDays(-1));
        AccountSearchController.SearchResult r = AccountSearchController.searchAccounts(
            null, null, yesterday, today, null, 1, 25
        );
        System.assertNotEquals(null, r);
        System.assert(r.records != null);
    }

    @IsTest
    static void testSearchWithIsActive() {
        AccountSearchController.SearchResult r = AccountSearchController.searchAccounts(
            null, null, null, null, true, 1, 25
        );
        System.assertNotEquals(null, r);
        System.assert(r.records != null);
    }

    @IsTest
    static void testSearchPagination() {
        AccountSearchController.SearchResult r = AccountSearchController.searchAccounts(
            null, null, null, null, null, 2, 2
        );
        System.assertNotEquals(null, r);
        System.assert(r.totalSize >= 3, 'Total should include all accounts');
    }

    @IsTest
    static void testSearchInvalidPageParams() {
        AccountSearchController.SearchResult r = AccountSearchController.searchAccounts(
            null, null, null, null, null, null, null
        );
        System.assertNotEquals(null, r, 'Null page/pageSize should default gracefully');
    }

    @IsTest
    static void testSearchNoMatch() {
        AccountSearchController.SearchResult r = AccountSearchController.searchAccounts(
            'ZZZNOMATCH', null, null, null, null, 1, 25
        );
        System.assertNotEquals(null, r);
        System.assertEquals(0, r.records.size(), 'Expected no matching records');
        System.assertEquals(0, r.totalSize);
    }
}
