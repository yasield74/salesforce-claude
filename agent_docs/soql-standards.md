# SOQL/SOSL Standards — Spring '26

## SOQL vs SOSL
- **SOQL**: known object/field; filter/sort/count; number/date/checkbox fields; related records
- **SOSL**: unknown object/field; full-text across multiple objects; CJKT languages; faster for CONTAINS terms (uses search index)

---

## Security (ALWAYS enforce — Apex runs in system context by default)

```apex
// #1 RECOMMENDED — enforces FLS + object perms + sharing
[SELECT Id, Name FROM Account WITH USER_MODE]
insert as user rec; update as user recList; delete as user rec;

// #2 stripInaccessible — strip before return or before DML
SObjectAccessDecision d = Security.stripInaccessible(AccessType.READABLE,
    [SELECT Id, Name, AnnualRevenue__c FROM Account]);
List<Account> safe = d.getRecords();

// #3 WITH SECURITY_ENFORCED — older, more limitations than USER_MODE
[SELECT Id FROM Account WITH SECURITY_ENFORCED]
```

> `WITH USER_MODE` > `WITH SECURITY_ENFORCED` (Salesforce official recommendation)
> `with sharing` enforces **record-level only** — does NOT enforce FLS/CRUD

**Sharing keywords — always declare explicitly:**
- `with sharing` → respects user record access (default for LWC controllers / @AuraEnabled)
- `without sharing` → bypasses sharing (use sparingly, document why)
- `inherited sharing` → inherits caller's context (flexible service classes)

---

## Injection Prevention (CRITICAL)

```apex
// NEVER concatenate user input into SOQL/SOSL strings
Database.query('SELECT Id FROM Account WHERE Name = \'' + userInput + '\''); // BAD

// Bind variable — works in inline SOQL and Database.query()
[SELECT Id FROM Account WHERE Name = :userInput WITH USER_MODE] // GOOD
Database.query('SELECT Id FROM Account WHERE Name = :userInput WITH USER_MODE'); // GOOD

// Dynamic field names — whitelist + escapeSingleQuotes
Set<String> allowed = new Set<String>{'Name','Industry','AnnualRevenue'};
if (!allowed.contains(fieldName)) throw new AuraHandledException('Invalid field');
Database.query('SELECT Id FROM Account WHERE '
    + String.escapeSingleQuotes(fieldName) + ' = :userInput WITH USER_MODE');

// SOSL — always use bind variable
[FIND :term IN NAME FIELDS RETURNING Account(Id, Name), Contact(Id, Name)]
```

---

## Bulkification (Governor Limits)

```apex
// SOQL in loop — NEVER (hits 100 SOQL limit)
for (Account a : Trigger.new) { [SELECT Id FROM Contact WHERE AccountId = :a.Id]; }

// One query with collection (ALWAYS)
Map<Id,List<Contact>> map = new Map<Id,List<Contact>>();
for (Contact c : [SELECT Id, AccountId FROM Contact
        WHERE AccountId IN :Trigger.newMap.keySet() WITH USER_MODE]) {
    if (!map.containsKey(c.AccountId)) map.put(c.AccountId, new List<Contact>());
    map.get(c.AccountId).add(c);
}

// Subquery instead of multiple queries
[SELECT Id, Name, (SELECT Id, LastName FROM Contacts WITH USER_MODE)
 FROM Account WHERE Industry = 'Tech' WITH USER_MODE]

// SOQL for loop — avoids 6 MB heap limit on large result sets
for (List<Account> batch : [SELECT Id, Name FROM Account WITH USER_MODE]) { }
```

---

## SELECT Rules

- Never use `FIELDS(ALL)` in production — explicit field lists always outperform it
- Result order not guaranteed without `ORDER BY`
- Always add `Id` as tiebreaker in `ORDER BY` for stable pagination

**`FIELDS()` gotchas:**
- `FIELDS(ALL)` requires `LIMIT` (max 200 in Apex without it)
- `SELECT Id, FIELDS(ALL)` → `INVALID_FIELD` (duplicate Id)
- `FIELDS(CUSTOM)` → `MALFORMED_QUERY` if object has no custom fields
- Cannot use with `GROUP BY` + aggregate functions

---

## WHERE Rules

**Indexed fields (use for selectivity):** `Id`, `Name`, `OwnerId`, `CreatedDate`, `SystemModstamp`, `RecordTypeId`, all lookup/FK fields, External ID fields, Unique fields

```apex
// Always narrow with WHERE + LIMIT — avoid open-ended queries on large objects
[SELECT Id, LastName FROM Lead
 WHERE CreatedDate = LAST_N_DAYS:30 AND IsConverted = false
 WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 200]
```

**Date literals (always prefer over hardcoded dates):**
```
TODAY  YESTERDAY  TOMORROW
THIS_WEEK / LAST_WEEK / NEXT_WEEK
THIS_MONTH / LAST_MONTH / NEXT_MONTH
THIS_QUARTER / LAST_QUARTER / NEXT_QUARTER
THIS_YEAR / LAST_YEAR / NEXT_YEAR
THIS_FISCAL_QUARTER / LAST_FISCAL_QUARTER
LAST_N_DAYS:n  NEXT_N_DAYS:n  N_DAYS_AGO:n
LAST_N_WEEKS:n / LAST_N_MONTHS:n / LAST_N_QUARTERS:n / LAST_N_YEARS:n
```

**Date gotchas:**
- `WHERE CALENDAR_YEAR(x) = THIS_YEAR` → INVALID — cannot compare date function to date literal; use `= 2026`
- `WHERE Test__c = null` ≡ `WHERE Test__c = false` (boolean null = false)
- `convertTimezone()` only works inside a date function, not standalone
- `FISCAL_*` functions not supported when custom fiscal years are enabled

**null in WHERE:**
```apex
WHERE ActivityDate != null  // has value
WHERE ActivityDate = null   // no value
// Relationship WHERE: returns record even if parent doesn't exist
```

**Semi-joins / Anti-joins:**
```apex
WHERE Id IN (SELECT OpportunityId FROM OpportunityLineItem WHERE TotalPrice > 10000)
WHERE AccountId NOT IN (SELECT Id FROM Account WHERE Industry = 'Media')
```

**Hard limits:**
- Max **2** `IN`/`NOT IN` per `WHERE`
- Left operand: single Id/FK field only — no dot notation (`Account.Id` is invalid)
- Cannot query same object in outer + subquery
- Cannot nest semi-joins; no `OR`; no `HAVING`
- No `COUNT`/`FOR UPDATE`/`ORDER BY`/`LIMIT` inside subquery
- Not supported in subqueries: `ActivityHistory`, `Attachments`, `Event`, `Note`, `OpenActivity`, `Task`, tag objects

---

## Aggregate Functions

```apex
// COUNT() — only element in SELECT, includes nulls
Integer n = [SELECT COUNT() FROM Account WHERE Industry = 'Tech'];

// Aliased aggregates — access by alias key
AggregateResult[] r = [
    SELECT COUNT(Id) cnt, SUM(Amount) rev, AVG(Amount) avg,
           MAX(Amount) top, MIN(CloseDate) earliest, COUNT_DISTINCT(OwnerId) owners
    FROM Opportunity WHERE IsClosed = false GROUP BY StageName WITH USER_MODE];
Decimal revenue = (Decimal) r[0].get('rev');

// HAVING — filter aggregated results (WHERE cannot use aggregate functions)
[SELECT Name, COUNT(Id) cnt FROM Account GROUP BY Name HAVING COUNT(Id) > 1]
```

**Rules:**
- All non-aggregated `SELECT` fields must be in `GROUP BY`
- `LIMIT` without `GROUP BY` on aggregate → `MALFORMED_QUERY`
- Formula fields cannot be in `GROUP BY`
- `GROUP BY` queries cannot use `queryMore()` or REST query locator
- `HAVING` cannot contain semi-join/anti-join subqueries
- Currency aggregate results default to corporate currency
- `MIN()`/`MAX()` on picklist uses picklist sort order (not alphabetical)

**Aggregate support by field type (CD = COUNT_DISTINCT):**

| Type | AVG | COUNT | CD | MIN | MAX | SUM |
|---|---|---|---|---|---|---|
| int/double/percent | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| currency | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| date/dateTime | ❌ | ✅ | ✅ | ✅ | ✅ | ❌ |
| string/email/phone/url/picklist | ❌ | ✅ | ✅ | ✅ | ✅ | ❌ |
| boolean/multipicklist/textarea(long/rich)/encrypted | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ |

---

## Relationship Queries

```apex
// Child-to-parent (dot notation, max 5 levels)
[SELECT Id, Account.Name, Account.Owner.Name FROM Contact WITH USER_MODE]
// Custom: use __r for traversal (not __c)
[SELECT Id, Mother_of_Child__r.FirstName__c FROM Daughter__c WITH USER_MODE]

// Parent-to-child (subquery, max 4 child levels = 5 total from root)
[SELECT Id, Name,
    (SELECT Id, LastName FROM Contacts WITH USER_MODE),
    (SELECT Id, Amount FROM Opportunities WITH USER_MODE)
 FROM Account WHERE Industry = 'Tech' WITH USER_MODE]
// Custom: plural __r
[SELECT Name, (SELECT Name FROM Line_Items__r) FROM Merchandise__c WITH USER_MODE]

// Polymorphic — TYPEOF
[SELECT Id, TYPEOF What
    WHEN Account THEN Phone, NumberOfEmployees
    WHEN Opportunity THEN Amount, CloseDate
    ELSE Name, Email
 END FROM Event WHERE What.Type IN ('Account','Opportunity') WITH USER_MODE]
```

**Relationship limits:**
- Max 55 child-to-parent; max 20 parent-to-child per query
- Max 5 levels child-to-parent traversal
- Max 5 levels parent-to-child nesting (API v58+; REST/SOAP/Apex only — not Bulk API)
- External object subqueries: max 1,000 rows, max 4 joins
- Cannot filter on `Note.Body` or `Attachment.Body`

**TYPEOF limits:** no `GROUP BY`/`HAVING`/`ROLLUP`/`CUBE`; no nesting; no functions in SELECT with TYPEOF; not in semi-join subqueries; not in Bulk API or Streaming API

---

## ORDER BY / LIMIT / OFFSET

```apex
ORDER BY Industry ASC NULLS LAST, Id  // always add Id tiebreaker for stable pagination

[SELECT Id FROM Account WHERE Industry='Media' LIMIT 200]
// Cannot LIMIT aggregate without GROUP BY:
// BAD:  SELECT MAX(CreatedDate) FROM Account LIMIT 1
// GOOD: SELECT Name, MAX(CreatedDate) FROM Account GROUP BY Name LIMIT 5

// OFFSET — pagination (max 2,000)
[SELECT Id, Name FROM Account ORDER BY Name LIMIT 100 OFFSET 0]   // page 1
[SELECT Id, Name FROM Account ORDER BY Name LIMIT 100 OFFSET 100] // page 2
```

**OFFSET rules:**
- Max offset: 2,000 → `NUMBER_OUTSIDE_VALID_RANGE` beyond
- Always pair with `ORDER BY` — without it ordering is unstable
- Do NOT increment OFFSET by LIMIT — check actual returned count and adjust
- No server-side cursor — data changes between pages affect results
- Not in Bulk API or Streaming API
- For large datasets: prefer `queryMore()` (SOAP) / `nextRecordsUrl` (REST) — stable cursor, no 2,000 limit

**ORDER BY unsupported types:** multi-select picklist, rich text area, long text area, encrypted, data category group reference

---

## FOR UPDATE — Record Locking

```apex
// Sort IDs before locking multiple same-type records to avoid deadlocks
List<Id> sorted = new List<Id>(idSet); sorted.sort();
Account[] locked = [SELECT Id FROM Account WHERE Id IN :sorted FOR UPDATE];
// Cannot use ORDER BY with FOR UPDATE
// Lock timeout: 10 seconds → handle QueryException / DmlException
// Locks release on: transaction end OR callout (never assume lock survives a callout)
```

---

## Query Limits Reference

| Resource | Sync | Async |
|---|---|---|
| SOQL queries | 100 | 200 |
| Max rows per query | 50,000 | 50,000 |
| Heap size | 6 MB | 12 MB |
| CPU time | 10,000 ms | 60,000 ms |
| DML statements | 150 | 150 |
| Max statement length | 100,000 chars | 100,000 chars |
| Max OFFSET | 2,000 | 2,000 |
| Max child-to-parent rels | 55 | 55 |
| Max parent-to-child rels | 20 | 20 |
| Max semi-joins per WHERE | 2 | 2 |

**Errors:**
- `MALFORMED_QUERY` → >100,000 chars or invalid syntax
- `QUERY_TOO_COMPLICATED` → too many formula fields; page layouts >250 fields; many currency fields
- Character limit does not apply to dynamic SOQL in Apex

---

## Special Object Restrictions

| Object | Restriction |
|---|---|
| `ContentDocumentLink` | Must filter on `Id`, `ContentDocumentId`, or `LinkedEntityId` |
| `ContentHubItem` | Must filter on `Id`, `ExternalId`, or `ContentHubRepositoryId` |
| Big objects | Filter on indexed fields only, in index order, no gaps; last field: `=<><=>=IN`; prior: `=` only; no `!=LIKE NOT IN EXCLUDES INCLUDES` |
| External objects | Max 1,000 rows/subquery; max 4 joins; no `AVG COUNT(field) HAVING GROUP BY MAX MIN SUM LIKE TYPEOF WITH` |
| Formula fields | Cannot use in `GROUP BY` |
| `Note.Body` / `Attachment.Body` | Cannot filter in `WHERE` |

---

## SOSL Standards

```apex
// Apex: FIND uses single quotes; RETURNING is REQUIRED in Apex (optional in API)
List<List<SObject>> r = [
    FIND :term IN NAME FIELDS
    RETURNING
        Account(Id, Name WHERE Industry='Tech' LIMIT 50),
        Contact(Id, LastName, Email LIMIT 50)
    LIMIT 200
];
List<Account> accts = (List<Account>) r[0];
List<Contact> cons  = (List<Contact>) r[1];
```

**Result limits (2,000 record analysis cap):**
- 1 object → max 250 returned (add `WHERE`/`ORDER BY` to reach 2,000)
- n objects → max `min(2000/n, 250)` per object (10 objects → 200 each)
- Search crowding: >2,000 matches → valid results may be excluded — use narrow terms

**SearchQuery limits:**
- >10,000 chars → no results
- >4,000 chars → `AND` degrades to `OR` — unexpected extra results

**Performance — narrow scope with:**
`IN [field type]` · `RETURNING [specific objects]` · `WHERE` inside RETURNING · per-object `LIMIT`

**Wildcards:** `*` (zero or more, middle/end) · `?` (exactly one, middle/end — not in lookup searches)
More focused = faster. Avoid `a*`, `te*`.

**Operators:** `AND` · `OR` · `AND NOT` · `"exact phrase"` · `()` grouping
Evaluation: `()` → `AND`/`AND NOT` (right-to-left) → `OR`

**Reserved chars (must escape with `\`):** `? & | ! { } [ ] ( ) ^ ~ * : \ " ' + -`

**IN SearchGroup:**
- `ALL FIELDS` (default, broadest, slowest)
- `NAME FIELDS`, `EMAIL FIELDS`, `PHONE FIELDS` — faster, narrower
- `SIDEBAR FIELDS` — recent items scope
- Does NOT apply to: articles, documents, feed items/comments, files, products, solutions

**RETURNING rules:**
- `WHERE`, `ORDER BY`, `LIMIT` inside RETURNING each require ≥1 field in fieldList
- External objects, `KnowledgeArticleVersion`, `ContentVersion`, `Product2`, `Solution`, `FeedItem`/`FeedComment` must be **explicit** in RETURNING or won't appear
- OFFSET in SOSL: single object only, must be last clause, max 2,000

**External objects — not supported in SOSL:** `INCLUDES`, `LIKE`, `EXCLUDES`, `toLabel()`, `UPDATE TRACKING/VIEWSTAT`, `WITH DATA CATEGORY`, `WITH` clauses, `convertCurrency()` (custom adapters)

---

## Formatting Conventions

```apex
// Keywords UPPERCASE; indent clauses; one field per line for 5+ fields
SELECT Id, Name, Industry, AnnualRevenue, OwnerId
FROM Account
WHERE Industry = 'Technology'
    AND AnnualRevenue > 1000000
WITH USER_MODE
ORDER BY AnnualRevenue DESC NULLS LAST, Id
LIMIT 200

// Add comment above complex queries explaining the business reason
```

---

## Pre-Commit Checklist

- [ ] No string concatenation of user input — bind variable or `escapeSingleQuotes()`
- [ ] `WITH USER_MODE` or `WITH SECURITY_ENFORCED` on every query
- [ ] Class declared `with sharing` or `inherited sharing`
- [ ] No SOQL inside loops — `IN :collection` pattern
- [ ] WHERE filters on indexed fields
- [ ] `LIMIT` on all unbounded queries
- [ ] `ORDER BY` has unique tiebreaker (Id)
- [ ] Only necessary fields in SELECT — no `FIELDS(ALL)` in production
- [ ] Large result sets use SOQL for loops (not `List<SObject>`)
- [ ] All non-aggregated SELECT fields in GROUP BY
- [ ] Date literals used (not hardcoded dates)
- [ ] Semi-join: max 2 per WHERE; no dot notation on left; no unsupported objects
