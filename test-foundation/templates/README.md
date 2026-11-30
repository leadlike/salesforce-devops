# Templates (not deployable)

These files live **outside `force-app/`** on purpose and carry a `.template` suffix, so they are never
deployed, never counted by Salesforce, and never discovered as tests. Copy one next to the component it
tests, rename it, replace every `<<PLACEHOLDER>>`, then delete the `.template` suffix.

A template is a starting point. It is **not** a test and proves nothing until it is adapted to a concrete
component and executed. Nothing here is counted as coverage by the governance report.

| Template | Use it for |
|----------|------------|
| `TriggerTest.cls.template` | Apex trigger / handler: insert, update, delete, negative case, recursion, 200-row batch |
| `CalloutTest.cls.template` | Outbound HTTP: request contract, response handling, HTTP errors, malformed body, retry, idempotency |
| `AsyncTest.cls.template` | Queueable, Batch, Schedulable |
| `SecurityTest.cls.template` | Proving that *your code* enforces CRUD, FLS and sharing |
| `FlowTest.flowtest-meta.xml.template` | Native Flow Test for a flow that supports it (see the Flow notes in the main README) |
| `lwcComponent.test.js.template` | Jest test for a Lightning Web Component |
