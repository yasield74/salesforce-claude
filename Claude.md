# [PROJECT_NAME] — Salesforce DX Project
# Claude Code Instructions | API Version 66.0 (Spring '26)

---

## Project Context

- **Org type**: [e.g., Enterprise Edition / Unlimited Edition / Developer Edition]
- **API version**: 66.0
- **Namespace**: [your_namespace__c OR "none — default namespace c"]
- **Primary objects**: [e.g., Account, Opportunity, Case, Invoice__c, Project__c]
- **Key custom objects**: [list your most-used custom objects]
- **Package namespace (managed)**: [namespace prefix OR "not a managed package"]

---

## Org Aliases (Salesforce CLI)

| Alias | Purpose | Deploy allowed? |
|---|---|---|
test | Active development sandbox | ✅ Yes |


**Default target org for all operations**: `test`

> Never deploy to production. All changes flow: Dev Sandbox → UAT → Production via [DevOps Center / GitHub Actions / Change Sets — pick one].

---

## Common CLI Commands

```bash
# Retrieve metadata from sandbox
sf project retrieve start --manifest manifest/package.xml --target-org test

# Deploy — always validate first
sf project deploy validate --manifest manifest/package.xml --target-org test
sf project deploy start   --manifest manifest/package.xml --target-org test

# Deploy a single file (faster for single-class changes)
sf project deploy start --source-dir force-app/main/default/classes/[ClassName].cls --target-org [MySandbox]

# Run Apex tests
sf apex run test --target-org test --test-level RunLocalTests --result-format human --wait 10

# Run specific test class
sf apex run test --target-org test --class-names [TestClassName] --result-format human

# Run Code Analyzer (PMD)
sf scanner run --target force-app --format table --severity-threshold 2

# Open org in browser
sf org open --target-org [MySandbox]

# Check deploy status
sf project deploy report
```

---

## Git Workflow

- **Always create a feature branch before touching any file — no exceptions**
- **Never commit directly to `main` or `QA`**

```bash
# Branch naming
feature/USAC/US-[User-Story-Number]     # new features
feature/USAC/BUG-[Bug-Number]     # new bug fix
        # non-functional changes
```

**Commit message format**: `[TICKET-123] verb: short description`
Examples:
- `[SF-42] fix: bulkify AccountTrigger to avoid SOQL limit`
- `[SF-99] feat: add OpportunityLineItemHandler with FLS enforcement`
- `[SF-7] test: add bulk test coverage for InvoiceService`

**PR checklist before merge**:
- [ ] Tests pass (`RunLocalTests`)
- [ ] Code Analyzer shows no critical/high violations
- [ ] Deployed and validated in sandbox
- [ ] No hardcoded IDs or credentials

---

## Standards Files — Read Before Coding

Before writing or modifying any code, read the relevant standards file:

- **Apex** (`.cls`, `.trigger`) → read `@agent_docs/apex-standards.md`
- **LWC / JavaScript** (`.html`, `.js` in `lwc/`) → read `@agent_docs/lwc-standards.md`
- **SOQL / SOSL** (any query) → read `@agent_docs/soql-standards.md`

When working on a feature that spans multiple layers (e.g., Apex + LWC + SOQL), read all relevant files before starting.

---

## Project Structure

```
force-app/main/default/
  classes/          ← Apex classes and test classes
  triggers/         ← One trigger per object, logic in handler
  lwc/              ← Lightning Web Components
  flows/            ← Salesforce Flows (XML)
  objects/          ← Custom object definitions
  permissionsets/   ← Permission sets
  staticresources/  ← Static files
manifest/
  package.xml       ← Deployment manifest
agent_docs/
  apex-standards.md
  lwc-standards.md
  soql-standards.md
```

**Key architectural patterns in this project**:
- Trigger framework: [e.g., one trigger per object → handler class → service class]
- Async pattern: [e.g., Queueable preferred over @future]
- Error logging: [e.g., custom Logger__c object / platform events / System.debug only]
- Custom settings / metadata: [e.g., Configuration stored in App_Config__mdt]

---

## Salesforce-Specific Rules (Never Violate)

- **Never deploy to production directly** — all changes through [DevOps Center / pipeline]
- **Never modify managed package code** — breaks silently on package upgrade
- **Never hardcode record IDs, org URLs, or credentials** — use Custom Metadata or Custom Labels
- **Never use `System.debug` with sensitive data** — debug logs visible to all admins
- **Never commit `.sfdx/` or `package-lock.json` auth files** — check `.gitignore`
- **All record-triggered Flows must include a bypass Custom Permission check** — field: `Bypass_Flows__c`
- **Flow XML must include `<status>Active</status>`** — otherwise deployment fails silently
- **Always deploy dependencies first** (fields, objects, permission sets before classes that reference them)

---

## Testing Requirements

- Minimum **90% code coverage** — target 95%+ on all new classes
- Every trigger must have a test class with a name matching `[TriggerHandlerName]Test`
- All tests must include **bulk test** (200 records) and **negative/error path**
- Use `@TestSetup` for shared data — never `seeAllData=true`
- Wrap code under test in `Test.startTest()` / `Test.stopTest()`

---

## Code Quality Gates

Before considering any task complete:
1. `sf project deploy validate` passes with 0 errors
2. `sf apex run test --test-level RunLocalTests` — all tests green, coverage ≥ 90%
3. No hardcoded IDs, credentials, or org-specific values in code
4. ApexDoc on all new public/global methods

---

## Context Management

- Use `/clear` when switching between unrelated tasks
- Use `/compact` proactively when context reaches ~70% — focus on current task context
- Start a fresh session for each distinct feature/fix
- Reference specific files with `@path/to/file` rather than asking Claude to find them