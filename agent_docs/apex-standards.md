# Apex Coding Standards — Spring '26

## Naming Conventions
- Classes: `PascalCase` · Methods: `camelCase` verb-first · Variables: `camelCase` meaningful · Constants: `UPPER_SNAKE_CASE`
- Test classes: suffix `Test` · Trigger handlers: suffix `Handler`
- Never use standard object names (Account, Contact…) as class names — causes unexpected results
- Never define a class and interface with the same name in the same file

---

## Governor Limits Reference

| Resource | Sync | Async |
|---|---|---|
| SOQL queries | 100 | 200 |
| DML statements | 150 | 150 |
| DML rows | 10,000 | 10,000 |
| Heap size | 6 MB | 12 MB |
| CPU time | 10,000 ms | 60,000 ms |
| SOQL rows returned | 50,000 | 50,000 |
| @future per invocation | 50 | 0 in batch |

---

## Bulkification (CRITICAL)

```apex
// NEVER — SOQL/DML in loop
for (Mileage__c m : Trigger.new) { [SELECT Id FROM User WHERE mileageid__c = :m.Id]; }
for (Contact c : conList) { update c; }

// ALWAYS — collections outside loop, single DML
Set<Id> ids = Trigger.newMap.keySet();
List<User> users = [SELECT Id FROM User WHERE mileageid__c IN :ids WITH USER_MODE];

List<Contact> toUpdate = new List<Contact>();
for (Contact c : conList) {
    if (c.Department == 'Finance') { c.Description = 'Updated'; toUpdate.add(c); }
}
update as user toUpdate;

// Large result sets — SOQL for loop (avoids 6 MB heap limit, batches 200)
for (List<Account> batch : [SELECT Id, Name FROM Account WITH USER_MODE]) { }

// Replace multiple queries — use subquery
[SELECT Id, (SELECT Id, Units_Sold__c FROM Line_Items__r)
 FROM Invoice_Statement__c WHERE Id IN :Trigger.newMap.keySet() WITH USER_MODE]
```

---

## Trigger Architecture
- One trigger per object — no logic in the trigger body
- All logic in a dedicated handler class (e.g., `AccountTriggerHandler`)
- Never assume single record — `Trigger.new` can hold up to 200 records

```apex
trigger AccountTrigger on Account (before insert, before update, after insert) {
    AccountTriggerHandler h = new AccountTriggerHandler();
    if (Trigger.isBefore) {
        if (Trigger.isInsert) h.onBeforeInsert(Trigger.new);
        if (Trigger.isUpdate) h.onBeforeUpdate(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter && Trigger.isInsert) h.onAfterInsert(Trigger.new);
}
```

**Fields NOT settable in before insert** (set during system save, after trigger fires):
`Task.isClosed` · `Opportunity.isWon/isClosed/ForecastCategory` · `Contract.activatedDate/activatedById` · `Case.isClosed` · `Id` · `CreatedDate`

**Fields NOT updatable in after triggers:** `Event.WhoId` · `Task.WhoId` (Shared Activities enabled)

**Event date rules:** use `ActivityDateTime` (timed events) · `ActivityDate` (all-day) · `DurationInMinutes` (all updates/creates)

---

## Sharing and Security

```apex
public with sharing class AccountService { }       // record-level sharing — DEFAULT for LWC/@AuraEnabled
public without sharing class SystemUtil { }        // bypasses sharing — document why
public inherited sharing class FlexService { }     // inherits caller's context — service classes
```

> `with sharing` enforces **record-level access only** — does NOT enforce FLS or CRUD

**Enforce FLS/CRUD (pick one):**
```apex
// Option 1 — RECOMMENDED (fewest limitations)
[SELECT Id, Name FROM Account WITH USER_MODE]
insert as user rec; update as user recList;

// Option 2 — strip inaccessible fields before return or DML
SObjectAccessDecision d = Security.stripInaccessible(AccessType.READABLE,
    [SELECT Id, Name, AnnualRevenue__c FROM Account]);
List<Account> safe = d.getRecords();

// Option 3 — manual check
if (Schema.sObjectType.Contact.fields.Email.isUpdateable()) { update contact; }
if (Schema.sObjectType.Contact.isDeletable()) { delete contact; }
```

Async Apex with `inherited sharing` always runs as `with sharing`.

---

## DML Best Practices

```apex
// Only update fields you intend to change — avoid querying extra fields (risks reverting concurrent changes)
Account a = new Account(Id = acctId, Name = 'New Name'); // construct minimal object
update as user a;

// Partial success handling
Database.SaveResult[] results = Database.insert(accountList, false);
for (Database.SaveResult sr : results) {
    if (!sr.isSuccess()) {
        for (Database.Error err : sr.getErrors()) {
            System.debug(err.getStatusCode() + ': ' + err.getMessage());
        }
    }
}

// Savepoints — each counts against DML limit
Savepoint sp = Database.setSavepoint();
try {
    insert parentRecord; insert childRecords;
} catch (Exception e) {
    Database.rollback(sp);
    throw new AuraHandledException('Transaction failed: ' + e.getMessage());
}
```

**DML + Callout rule:** cannot mix uncommitted DML and callouts in the same transaction — use `@future(callout=true)` or Queueable.

---

## Exception Handling

```apex
try {
    insert accountList;
} catch (DmlException e) {
    // getDmlIndex(i) = row index, getDmlMessage(i) = error text
    for (Integer i = 0; i < e.getNumDml(); i++) {
        System.debug('Row ' + e.getDmlIndex(i) + ': ' + e.getDmlMessage(i));
    }
    throw new AuraHandledException('Save failed: ' + e.getDmlMessage(0));
} catch (Exception e) {
    System.debug(e.getMessage() + '\n' + e.getStackTraceString());
    throw e;
}
```

- Catch most specific type first (`DmlException` before `Exception`)
- Never use empty catch blocks — always log or rethrow
- Use `AuraHandledException` for all `@AuraEnabled` user-facing errors
- Never use `System.debug` as sole error handling — use a proper logger

---

## Asynchronous Apex

| Feature | Use When |
|---|---|
| **Queueable** ✅ preferred | Long-running ops; chaining; complex types; need job ID |
| **Batch** | Large data volumes; needs larger SOQL row limits |
| **Scheduled** | Recurring jobs (daily/weekly) |
| **@future** | Legacy callouts; mixed DML workaround — prefer Queueable |

```apex
// Queueable — preferred pattern
public with sharing class AccountUpdateJob implements Queueable {
    private List<Account> accounts;
    public AccountUpdateJob(List<Account> accts) { this.accounts = accts; }
    public void execute(QueueableContext ctx) { update as user accounts; }
}
ID jobId = System.enqueueJob(new AccountUpdateJob(acctList));

// @future — callouts or mixed DML only
@future(callout=true)
public static void callExternal(String payload) { /* Http... */ }
```

**@future rules:**
- Parameters must be primitive types, arrays/collections of primitives — no sObjects
- Cannot call @future from another @future or from batch
- Max 50 per invocation (0 in batch context)
- Cannot call from Visualforce getters/setters or constructors
- Salesforce recommends Queueable over @future

**Queueable chain delay:** never set delay to 0 without a stop condition — risks exhausting daily async limits.

---

## Batch Apex

```apex
public with sharing class AccountCleanupBatch
    implements Database.Batchable<SObject>, Database.AllowsCallouts, Database.Stateful {

    private Integer totalProcessed = 0; // only with Database.Stateful

    public Database.QueryLocator start(Database.BatchableContext bc) {
        // QueryLocator bypasses 50,000 SOQL row governor
        // AVOID subqueries here — forces slower non-chunked execution
        return Database.getQueryLocator(
            [SELECT Id, Name FROM Account WHERE IsActive__c = false WITH USER_MODE]);
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        List<Account> toUpdate = new List<Account>();
        for (Account a : scope) { a.Description = 'Cleaned'; toUpdate.add(a); }
        update as user toUpdate;
        totalProcessed += toUpdate.size();
    }

    public void finish(Database.BatchableContext bc) {
        // Chain next job here (finish only — never from execute)
        // Database.executeBatch(new NextBatch());
    }
}
```

**Batch rules:**
- Scope size: use factors of 2000 (100, 200, 400); default 200; max 2000 (QueryLocator)
- `Database.Stateful` only when accumulating across batches — has serialization overhead
- Avoid subqueries in QueryLocator — forces slower non-chunked execution path
- `execute()` must be idempotent — jobs restart after downtime; callouts may retry
- `@future` not allowed inside or called from batch
- >2,000 unprocessed jobs in org queue → new jobs delayed
- Chain only from `finish()` — protect with a scheduled monitor to restart broken chains
- NEVER invoke a batch from a trigger without guaranteeing a single enqueue

```apex
// Test batch — wrap in startTest/stopTest; only one execute() fires
@IsTest static void testBatch() {
    insert new List<Account>{ new Account(Name='A1'), new Account(Name='A2') };
    Test.startTest();
    Database.executeBatch(new AccountCleanupBatch(), 200);
    Test.stopTest();
    System.assertEquals(2, [SELECT COUNT() FROM Account WHERE Description = 'Cleaned']);
}
```

---

## Callouts and External Services

```apex
// NEVER hardcode endpoints or credentials
req.setEndpoint('https://api.example.com'); // BAD
req.setHeader('Authorization', 'Bearer secret'); // NEVER

// ALWAYS use Named Credentials
HttpRequest req = new HttpRequest();
req.setEndpoint('callout:MyNamedCredential/endpoint');
req.setMethod('GET');
req.setTimeout(10000); // always set — no timeout = hanging transaction (max 120s)
HttpResponse res;
try {
    res = new Http().send(req);
} catch (System.CalloutException e) {
    throw new MyException('Callout failed: ' + e.getMessage());
}
if (res.getStatusCode() != 200) {
    throw new MyException('Unexpected status: ' + res.getStatusCode());
}
```

**Callout rules:**
- Never mix uncommitted DML + callouts — use `@future(callout=true)` or Queueable
- `FOR UPDATE` locks release on callout — never assume lock survives
- Always check HTTP status code — non-exception ≠ success
- Never log response bodies that may contain PII or credentials
- Test with `HttpCalloutMock` — never make real callouts in tests

```apex
// Mock pattern
@IsTest static void testCallout() {
    Test.setMock(HttpCalloutMock.class, new MyMock());
    Test.startTest(); MyService.call(); Test.stopTest();
}
public class MyMock implements HttpCalloutMock {
    public HttpResponse respond(HttpRequest r) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(200); res.setBody('{"ok":true}'); return res;
    }
}
```

---

## @AuraEnabled Methods

```apex
public with sharing class AccountController {
    @AuraEnabled(cacheable=true) // READ only — never use on methods that modify data
    public static List<Account> getAccounts(String industry) {
        return [SELECT Id, Name FROM Account WHERE Industry = :industry WITH USER_MODE];
    }

    @AuraEnabled // WRITE — no cacheable
    public static Account saveAccount(Account acct) {
        try {
            upsert as user acct; return acct;
        } catch (DmlException e) {
            throw new AuraHandledException('Save failed: ' + e.getDmlMessage(0));
        }
    }
}
```

**Rules:**
- `cacheable=true` → read-only only; no side effects
- No overloads on `@AuraEnabled` methods (API v55+)
- Always `with sharing` on controller classes — LWC defaults to `with sharing`
- Always `AuraHandledException` for user-facing errors — raw exceptions expose stack traces

---

## @InvocableMethod (Flow / Agentforce)

```apex
public with sharing class CaseEscalationAction {
    @InvocableMethod(label='Escalate Case' description='Escalates to next tier' category='Case')
    public static List<Result> escalate(List<Request> requests) {
        List<Result> results = new List<Result>();
        for (Request req : requests) {
            Result res = new Result();
            try {
                Case c = [SELECT Id, Status FROM Case WHERE Id = :req.caseId WITH USER_MODE];
                c.Status = 'Escalated'; update as user c; res.success = true;
            } catch (Exception e) { res.success = false; res.errorMessage = e.getMessage(); }
            results.add(res);
        }
        return results;
    }
    public class Request  { @InvocableVariable(label='Case ID' required=true) public Id caseId; }
    public class Result   { @InvocableVariable(label='Success') public Boolean success;
                            @InvocableVariable(label='Error') public String errorMessage; }
}
```

**Rules:**
- Always return **same count of results as inputs** — Flows expect 1-to-1 mapping; never skip on error
- Always `with sharing` — flows run in user context
- Use inner Request/Result classes for multiple input/output variables
- Always provide `label` and `description` — appear in Flow Builder and Agentforce
- Running user must have explicit Apex class access (profile or permission set)

---

## JSON Handling

```apex
// Typed deserialization — ALWAYS preferred
WeatherResponse w = (WeatherResponse) JSON.deserialize(res.getBody(), WeatherResponse.class);

// Strict — rejects unknown fields (use for controlled APIs)
WeatherResponse w = (WeatherResponse) JSON.deserializeStrict(res.getBody(), WeatherResponse.class);

// Untyped — only when structure is truly unknown
Map<String,Object> raw = (Map<String,Object>) JSON.deserializeUntyped(res.getBody());
String city = (String) raw.get('city');

// Serialization — only queried SOQL fields are included
String json = JSON.serialize(account);
```

**Rules:**
- Prefer typed over `deserializeUntyped` — catches type errors early
- Use `deserializeStrict` for predictable APIs — prevents silent data loss from unknown fields
- Always wrap in `try/catch (JSONException e)` — malformed input throws at runtime
- Never log full response bodies if they may contain PII or credentials

---

## Deadlock Prevention

```apex
// Sort IDs before locking multiple records of same type
List<Id> sorted = new List<Id>(idSet); sorted.sort();
List<Account> locked = [SELECT Id FROM Account WHERE Id IN :sorted FOR UPDATE];
// Cannot use ORDER BY with FOR UPDATE
// Lock timeout: 10 seconds → handle QueryException / DmlException
// Locks release on: transaction end OR callout
```

- Apex automatically locks parent records before children during DML
- Explicitly sort IDs when using `FOR UPDATE` on multiple same-type records
- Each `FOR UPDATE` query counts against SOQL governor limit

---

## Testing Standards

```apex
@IsTest
private class AccountServiceTest {

    @TestSetup
    static void setup() {
        List<Account> accts = new List<Account>();
        for (Integer i = 0; i < 200; i++) accts.add(new Account(Name = 'Test ' + i));
        insert accts;
    }

    @IsTest static void testBulk_positive() {
        List<Account> accts = [SELECT Id FROM Account LIMIT 200];
        Test.startTest(); AccountService.updateNames(accts); Test.stopTest();
        System.assertEquals(200, [SELECT COUNT() FROM Account WHERE Name LIKE 'Updated%']);
    }

    @IsTest static void testBulk_empty() {
        Test.startTest(); AccountService.updateNames(new List<Account>()); Test.stopTest();
        System.assert(true, 'Empty list handled gracefully');
    }
}
```

**Rules:**
- Min 85% coverage — target 95%+; every trigger must have some coverage
- Use `@IsTest` — NOT deprecated `testMethod` keyword
- Use `@TestSetup` for shared data across test methods in same class
- Never use `seeAllData=true` — always create your own test data
- Wrap code under test in `Test.startTest()` / `Test.stopTest()` — resets governor limits and flushes async
- Test: positive · negative · bulk (200 records)

---

## ApexDoc Standards

All public/global methods must have ApexDoc comments:

```apex
/**
 * Short description of the class.
 * @author Name @since 1.0.0 @see RelatedClass @group GroupName
 */
public with sharing class AccountService {

    /**
     * Creates a new Account.
     * @param accountName Cannot be null or blank.
     * @param industry Industry classification.
     * @return Newly created Account with Id populated.
     * @throws AccountService.AccountException if name is blank or DML fails.
     */
    public static Account createAccount(String accountName, String industry) {
        if (String.isBlank(accountName)) throw new AccountException('Name cannot be blank.');
        Account acc = new Account(Name = accountName, Industry = industry);
        try { insert acc; }
        catch (DmlException e) { throw new AccountException('Failed: ' + e.getMessage()); }
        return acc;
    }

    public class AccountException extends Exception {}
}
```

**Annotation-specific doc guidance:**

| Annotation | Document |
|---|---|
| `@AuraEnabled` | Whether `cacheable=true` and implications |
| `@InvocableMethod` | Flow/Agentforce function; input/output structure |
| `@future` | Async behavior; callout; governor limit notes |
| `@TestVisible` | "Visibility modified for testing purposes." |
| `@Deprecated` | Reason + recommended replacement |
| `@IsTest(seeAllData=true)` | Why real data access is necessary |
| `@SuppressWarnings` | Which warning and why |

---

## Code Quality Rules
- Never hardcode Ids, org-specific values, or credentials — use Custom Metadata or Custom Settings
- Never use `System.debug` as sole error handling — use a proper logger
- Declare variables at most restrictive scope; use `final` for constants
- Avoid standard object names as class names (e.g., class named `Account`)

---

## Pre-Commit Checklist

- [ ] No SOQL or DML inside loops — uses `IN :collection` pattern
- [ ] No hardcoded Ids, endpoints, or credentials
- [ ] All classes have explicit sharing keyword (`with sharing` / `without sharing` / `inherited sharing`)
- [ ] FLS enforced — `WITH USER_MODE`, `stripInaccessible`, or manual `isUpdateable()`/`isCreateable()` checks
- [ ] DML uses collections — single `insert`/`update`/`delete` per operation, not one per record
- [ ] Large SOQL results use for loops (not `List<SObject>`) to avoid heap limit
- [ ] Every trigger delegates to a handler class — zero logic in trigger body
- [ ] try/catch on all DML — catches `DmlException` before `Exception`; no empty catch blocks
- [ ] `@AuraEnabled` write methods use `AuraHandledException`; read methods use `cacheable=true`
- [ ] `@InvocableMethod` returns same count of results as inputs — even on error
- [ ] Callouts use Named Credentials; `setTimeout()` always set; never mixed with uncommitted DML
- [ ] Batch: `@future` not called from batch; chaining only from `finish()`; scope size is factor of 2000
- [ ] Tests: `@IsTest`, `@TestSetup`, no `seeAllData=true`, bulk test (200 records), `startTest`/`stopTest`
- [ ] JSON deserialization wrapped in `try/catch (JSONException e)`; typed class used (not `deserializeUntyped`)
- [ ] ApexDoc on all public/global methods
