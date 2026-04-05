# LWC Standards — Spring '26

## File Structure and Naming
```
force-app/main/default/lwc/
  accountDashboard/           ← camelCase folder name (= component tag c-account-dashboard)
    accountDashboard.html     ← same name as folder
    accountDashboard.js       ← same name as folder; class name PascalCase: AccountDashboard
    accountDashboard.css      ← same name as folder
    accountDashboard.js-meta.xml  ← required; must specify apiVersion (Spring '25+)
    __tests__/
      accountDashboard.test.js
```

**Naming rules:**
- Folder, HTML, JS, CSS must share the **exact same name** including capitalization
- camelCase folder → kebab-case HTML tag: `myComponent` → `<c-my-component>`
- Utility files may differ (e.g., `utils.js`) — only utility files, not UI component files
- JS class must be `PascalCase` and the `export default` of the module
- Cannot nest a component folder inside another component folder

---

## Component Files

### Minimum js-meta.xml (required — must include apiVersion since Spring '25)
```xml
<?xml version="1.0" encoding="UTF-8"?>
<LightningComponentBundle xmlns="http://soap.sforce.com/2006/04/metadata">
    <apiVersion>66.0</apiVersion>
    <isExposed>true</isExposed>
    <masterLabel>Account Dashboard</masterLabel>  <!-- shown in App Builder -->
    <description>Shows open opportunities by region.</description>
    <targets>
        <target>lightning__RecordPage</target>
        <target>lightning__AppPage</target>
        <target>lightning__HomePage</target>
    </targets>
</LightningComponentBundle>
```

- `isExposed: false` → hidden from builders (use for child/utility components)
- Must declare at least one `<target>` for the component to appear in App Builder
- `apiVersion` required to save changes in Spring '25+

---

## Decorators

```js
import { LightningElement, api, track, wire } from 'lwc';

export default class MyComponent extends LightningElement {
    // @api — public property; parent sets it; NEVER mutate directly inside the component
    @api recordId;
    @api get label() { return this._label; }  // getter/setter pattern for side effects
    set label(val)  { this._label = val; this.handleLabelChange(); }

    // @api public method — callable by parent via template ref
    @api refresh() { this.loadData(); }

    // Primitive fields (boolean, number, string) are reactive without @track (Spring '20+)
    isLoading = false;
    errorMessage = '';

    // @track — only needed for deep mutation detection on objects/arrays
    // Without @track: reassign the whole object/array to trigger rerender
    @track filters = { region: '', status: '' };  // mutations to nested props detected
    // Without @track alternative:
    // this.filters = { ...this.filters, region: 'West' };  // spread = new object = detected
}
```

**Reactivity rules:**
- All fields reactive since Spring '20 — `@track` only needed for **deep object/array mutations**
- `@api` properties: **parent-controlled only** — never reassign `this.myApiProp = x` inside the component
- Use getter/setter on `@api` for validation or side-effect logic
- Prefix private backing fields with `_` (e.g., `_label` for a `label` getter/setter)

---

## Lifecycle Hooks

```
constructor() → connectedCallback() → render() → renderedCallback()
                                                        ↕ (rerenders on state change)
                disconnectedCallback() ← removed from DOM
```

```js
connectedCallback() {
    // Use for: init tasks, fetch data, subscribe to message channels,
    //          add event listeners on non-LWC elements (window, document)
    // If state derives from @api props, use a setter instead of connectedCallback
    this.loadData();
    window.addEventListener('resize', this.handleResize);  // must remove in disconnected!
}

disconnectedCallback() {
    // ALWAYS remove listeners added in connectedCallback to prevent memory leaks
    window.removeEventListener('resize', this.handleResize);
    this.unsubscribeFromMessageChannel();
}

renderedCallback() {
    // Fires after every render (including rerenders) — use an isRendered guard
    if (this.isRendered) return;
    this.isRendered = true;
    // Use for: 3rd-party lib init requiring DOM access (e.g., Chart.js)
    // Flows child → parent
}
```

**Lifecycle rules:**
- `renderedCallback()` fires on **every** rerender — always guard with a flag
- `connectedCallback()` is invoked with initial `@api` props — don't rely on full prop hydration
- Do NOT manually manipulate DOM with `querySelector` / `appendChild` — use LWC directives instead
- `render()` is rare — use only to conditionally return different HTML template files

---

## HTML Template Directives

```html
<template>
    <!-- Conditional rendering -->
    <template lwc:if={isLoading}><lightning-spinner></lightning-spinner></template>
    <template lwc:elseif={hasError}><p class="slds-text-color_error">{errorMessage}</p></template>
    <template lwc:else><div class="content">{record.Name}</div></template>

    <!-- List rendering — always use key on outermost element of for:each -->
    <template for:each={contacts} for:item="contact">
        <c-contact-card key={contact.Id} contact={contact}></c-contact-card>
    </template>

    <!-- Iterator — when you need index/first/last -->
    <template iterator:it={contacts}>
        <li key={it.value.Id} class={it.first ? 'first' : ''}>
            {it.value.Name}
        </li>
    </template>

    <!-- Dynamic event listeners (Spring '26) -->
    <c-child lwc:on={eventHandlers}></c-child>

    <!-- Slot -->
    <slot name="header"></slot>  <!-- named slot -->
    <slot></slot>                <!-- default slot -->
</template>
```

**Template rules:**
- `key` is **required** on the outermost element inside `for:each` — use a unique stable Id
- Use `lwc:if` / `lwc:elseif` / `lwc:else` (not deprecated `if:true` / `if:false`)
- Avoid complex expressions in templates — move logic to JS getters
- Never use `innerHTML` directly — LWS sanitizes it but it bypasses the reactive system

---

## Data Access Strategy

**Decision order:**
1. Base components (`lightning-record-form`, `lightning-record-view-form`, `lightning-record-edit-form`) — fastest, no code needed
2. `@wire` with LDS wire adapters (`getRecord`, `getListUi`, `createRecord`) — reactive, cached, FLS-safe
3. `@wire` with Apex (`@AuraEnabled(cacheable=true)`) — when LDS doesn't cover your use case
4. Imperative Apex — when you need explicit control (user action, DML, Task/Event)

```js
import { LightningElement, wire, api } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import NAME_FIELD from '@salesforce/schema/Account.Name';  // always import schema refs
import INDUSTRY_FIELD from '@salesforce/schema/Account.Industry';
import getContacts from '@salesforce/apex/AccountController.getContacts';

export default class AccountDetail extends LightningElement {
    @api recordId;

    // @wire LDS — reactive, FLS enforced, auto-cached
    @wire(getRecord, { recordId: '$recordId', fields: [NAME_FIELD, INDUSTRY_FIELD] })
    wiredRecord({ data, error }) {
        if (data) {
            this.name = getFieldValue(data, NAME_FIELD);
        } else if (error) {
            this.errorMessage = error.body?.message;
        }
    }

    // @wire Apex — requires cacheable=true on Apex method
    @wire(getContacts, { accountId: '$recordId' })
    contacts;  // contacts.data / contacts.error

    // Imperative Apex — for user-triggered actions or DML
    async handleSave(event) {
        try {
            await saveRecord({ record: this.record });
            this.dispatchEvent(new ShowToastEvent({ title: 'Saved', variant: 'success' }));
        } catch (error) {
            this.errorMessage = error.body?.message ?? 'Unknown error';
        }
    }
}
```

**Wire service rules:**
- Prefix reactive wire params with `$` — wire re-provisions when value changes: `'$recordId'`
- Wire adapters in `lightning/ui*Api` enforce CRUD/FLS automatically
- Wire is async and may emit multiple times — never depend on order or timing
- Use `@wire` for READ; imperative for CREATE/UPDATE/DELETE
- To refresh stale Apex-wired data: call `refreshApex(this.wiredProperty)`
- Call `notifyRecordUpdateAvailable(recordIds)` after imperative DML to update LDS cache
- **Do NOT pass JavaScript Map values to Apex** — Maps aren't serialized; use plain objects

---

## Event Communication

```
Parent → Child : @api property or @api method
Child → Parent : CustomEvent (dispatchEvent)
Unrelated      : Lightning Message Service (LMS)
```

```js
// Child fires event upward
handleClick() {
    this.dispatchEvent(new CustomEvent('contactselect', {
        detail: { contactId: this.contact.Id },
        // bubbles: false, composed: false (DEFAULT — least disruptive, preferred)
    }));
}

// Parent listens in template
// <c-child oncontactselect={handleContactSelect}></c-child>
handleContactSelect(event) {
    const { contactId } = event.detail;
}

// Parent calls child method (child must expose via @api)
handleRefresh() {
    this.template.querySelector('c-child').refresh();
}
```

**Event rules (official guide):**
- Default `bubbles: false, composed: false` — preferred; doesn't cross shadow boundary
- `bubbles: true, composed: true` — makes event type part of public API; forces all ancestors into the contract — **avoid unless necessary**
- Don't pass non-primitives from `@api` or `@wire` in `event.detail` — they're read-only membranes
- Prefer declarative `onEventName` in HTML over `addEventListener` in JS
- Use `lwc:on` directive for dynamically computed event types (Spring '26)

**Lightning Message Service (LMS) — unrelated components / cross-page tabs:**
```js
import { publish, subscribe, unsubscribe, MessageContext, APPLICATION_SCOPE }
    from 'lightning/messageService';
import RECORD_SELECTED from '@salesforce/messageChannel/Record_Selected__c';

export default class Publisher extends LightningElement {
    @wire(MessageContext) messageContext;

    handleSelect(event) {
        publish(this.messageContext, RECORD_SELECTED, { recordId: event.detail.id });
    }
}

// Subscriber — unsubscribe in disconnectedCallback
export default class Subscriber extends LightningElement {
    @wire(MessageContext) messageContext;
    subscription = null;

    connectedCallback() {
        this.subscription = subscribe(
            this.messageContext, RECORD_SELECTED,
            (msg) => { this.recordId = msg.recordId; },
            { scope: APPLICATION_SCOPE }
        );
    }
    disconnectedCallback() { unsubscribe(this.subscription); }
}
```

---

## Security

**Lightning Web Security (LWS) — enabled by default in new orgs (Spring '22+):**
- LWS sanitizes `innerHTML`/`outerHTML` to strip malicious code
- Components run in isolated JS sandboxes per namespace
- Blocks reading `shadowRoot.mode` and other unsafe property access
- LWS has fewer restrictions than Lightning Locker — prefer LWS

**Rules:**
- Never use `innerHTML` to inject dynamic content — use LWC binding (`{variable}`) instead
- Never use `eval()` or `Function()` constructors
- Never access `document.cookie` or `sessionStorage` for sensitive data
- `@api` properties exposed to parents — keep public API minimal
- Don't pass sensitive data through `event.detail` — it's accessible to all listeners

---

## Performance

```js
// Event delegation — one listener on parent, not one per list item
handleListClick(event) {
    const item = event.target.closest('[data-id]');
    if (item) this.handleItemClick(item.dataset.id);
}

// Lock image dimensions to avoid reflow
// <img src={imgUrl} width="100" height="100" alt="Account logo" />

// Use base components (lightning-datatable etc.) — SLDS updates applied automatically
// vs custom HTML — you manage updates yourself
```

**Performance rules (official guide):**
- Always remove event listeners on `window`/`document` in `disconnectedCallback` — memory leaks degrade whole Lightning app
- Use event delegation for lists — one parent listener, not one per item
- Lock image dimensions to prevent layout reflow
- Prefer `@wire` over imperative Apex — enables LDS caching, fewer network calls
- Use `lightning-record-form` family first — fastest path to record UI
- Prefer base components (`lightning-datatable`, `lightning-input`, etc.) — get SLDS updates automatically
- LWC is faster than Aura — migration shows 2–60% decrease in page load time (EPT)

---

## Apex Integration Patterns

```js
// Wire — for reactive read data (cacheable=true required on Apex)
@wire(getContacts, { accountId: '$recordId' })
contacts;

// Imperative — for DML, user actions, non-cacheable methods
async handleDelete() {
    this.isLoading = true;
    try {
        await deleteContact({ contactId: this.selectedId });
        // Notify LDS cache after imperative DML
        const { notifyRecordUpdateAvailable } = await import('lightning/uiRecordApi');
        notifyRecordUpdateAvailable([{ recordId: this.selectedId }]);
        this.dispatchEvent(new ShowToastEvent({ title: 'Deleted', variant: 'success' }));
    } catch (e) {
        this.errorMessage = reduceErrors(e).join(', ');
    } finally {
        this.isLoading = false;
    }
}
```

**Apex rules:**
- Treat all data from Apex as **immutable** — shallow copy before mutating: `[...this.contacts]`
- Never pass JS `Map` to Apex — use plain objects `{ key: value }`
- `@wire` Apex requires `@AuraEnabled(cacheable=true)` on the method
- Imperative Apex returns a Promise — use `async/await` with `try/catch`
- Prefer `@wire` for performance — LDS caches Apex results client-side

---

## Testing (Jest)

```js
// __tests__/accountDashboard.test.js
import { createElement } from 'lwc';
import AccountDashboard from 'c/accountDashboard';
import { getRecord } from 'lightning/uiRecordApi';

describe('c-account-dashboard', () => {
    afterEach(() => {
        while (document.body.firstChild) document.body.removeChild(document.body.firstChild);
    });

    it('renders account name when data returns', async () => {
        const el = createElement('c-account-dashboard', { is: AccountDashboard });
        el.recordId = '001000000000001';
        document.body.appendChild(el);

        // Emit mock wire data
        getRecord.emit({ fields: { Name: { value: 'Acme Corp' } } });
        await Promise.resolve();  // wait for DOM update

        const nameEl = el.shadowRoot.querySelector('[data-id="account-name"]');
        expect(nameEl.textContent).toBe('Acme Corp');
    });

    it('displays error when wire fails', async () => {
        const el = createElement('c-account-dashboard', { is: AccountDashboard });
        document.body.appendChild(el);
        getRecord.error();
        await Promise.resolve();
        expect(el.shadowRoot.querySelector('.error')).not.toBeNull();
    });
});
```

**Testing rules:**
- Clean up DOM after each test — `afterEach` removes appended elements
- DOM updates are async — `await Promise.resolve()` (or `flushPromises()`) before asserting
- Use `@salesforce/sfdx-lwc-jest` wire mocks: `.emit()` for data, `.error()` for errors
- Mock navigation: `jest.mock('lightning/navigation')` — sfdx-lwc-jest includes it
- Each test file shares jsdom instance — clean state between tests with `afterEach`
- Test: happy path · error state · empty/null data · user interactions

---

## Form Components (data entry best practices)

```html
<!-- Priority order: -->

<!-- 1. lightning-record-form — fastest, no JS needed for simple CRUD -->
<lightning-record-form record-id={recordId} object-api-name="Account"
    fields={fields} mode="edit" onsubmit={handleSubmit} onerror={handleError}>
</lightning-record-form>

<!-- 2. lightning-record-edit-form — more control, custom layout -->
<lightning-record-edit-form record-id={recordId} object-api-name="Account"
    onsubmit={handleSubmit} onerror={handleError}>
    <lightning-input-field field-name="Name"></lightning-input-field>
    <lightning-input-field field-name="Industry"></lightning-input-field>
    <lightning-button type="submit" label="Save"></lightning-button>
</lightning-record-edit-form>

<!-- 3. lightning-record-view-form — read-only display -->
<lightning-record-view-form record-id={recordId} object-api-name="Account">
    <lightning-output-field field-name="Name"></lightning-output-field>
</lightning-record-view-form>

<!-- 4. Custom form with lightning-input — most control, most code -->
```

---

## Component Architecture Rules
- **One concern per component** — keep components small and focused
- **Container/presenter pattern** — container handles data, presenter handles display
- Never put complex business logic in templates — use JS getters
- Prefer `const` over `let`; never use `var`
- Use `async/await` over raw Promise chains
- Never hardcode record IDs, org URLs, or environment-specific values — use Custom Labels or Custom Metadata
- Always use `@salesforce/schema` imports for object/field API names — prevents typos, enables rename tracking

---

## Pre-Commit Checklist

- [ ] Folder, HTML, JS, CSS filenames all match exactly (including capitalization)
- [ ] `js-meta.xml` has `apiVersion` (Spring '25+ requirement) and correct `<targets>`
- [ ] No `@api` property mutated inside the component — only parents set `@api` values
- [ ] `@track` only used where deep object/array mutation detection is needed
- [ ] All event listeners on `window`/`document` removed in `disconnectedCallback`
- [ ] `renderedCallback` has an `isRendered` guard to prevent infinite loop
- [ ] `for:each` has `key` on outermost element using a stable unique Id (not index)
- [ ] Wire params prefixed with `$` for reactivity; error and data both handled
- [ ] No JS `Map` passed to Apex — plain objects only
- [ ] Apex data treated as immutable — shallow copy before mutating
- [ ] Events use `bubbles: false, composed: false` unless cross-shadow needed (document why)
- [ ] LMS subscriber calls `unsubscribe` in `disconnectedCallback`
- [ ] `lightning-record-form` family considered before custom Apex form
- [ ] No `innerHTML` injection — use LWC binding or base components
- [ ] Jest tests cover: happy path, error state, empty data, user interactions
- [ ] Images have explicit `width`/`height` attributes to prevent layout reflow
