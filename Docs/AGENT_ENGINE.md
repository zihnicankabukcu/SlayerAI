# Agent Engine 2 — checkpoint and receipts
- The task center resumes an open chat plan via a new, explicitly user-triggered message. Plans remain model-reported, not independent proof; running is distinct from done, blocked and pending.
- Each actual non-plan tool attempt is recorded before execution, after approvals, in Agents/<chat UUID>.receipts.json, using coordinated compare-and-write. Only the tool name, timestamps, status and (for mutations) SHA-256 of canonical arguments are retained. No raw input/result. A hash is not encryption.
- A result receipt is not proof of success. Started, unknown, pending or error mutation records block an identical request in the same conversation until explicitly acknowledged in the task center. Acknowledgement does not replay or verify it. Different arguments/conversations and cross-device races are not a universal idempotency guarantee. Check the external target before retrying, especially GitHub or Python jobs.
- Rolling 250 entries per chat, unresolved mutations retained. Refuse to execute if the journal cannot be saved. Old plans remain compatible.
- Explicit resume is not continuous background execution; iOS can suspend or terminate. No server deployment in this update.
- Files may be listed/read in the same request after creation, even when the conversation started empty.
