# On-device automation
- Settings > Otomasyonlar or scoped chat tools create, list, inspect and cancel.
- The user confirms assistant-created schedules. OS notification access is required for reminders and optional check alerts.
- Reminder triggers are handled by iOS; registration isn't evidence of delivery. Repeat dates are fixed in UTC, daily or weekly; initial repeat must be in the next period.
- Local SelfCheck runs are recorded only when actually invoked. iOS app refresh is discretionary; the foreground also checks every 30 seconds. Missed intervals are collapsed, never backfilled as fictional runs. No paid API calls, model-generated executions, external tools or private data access from schedules.
- Local atomic ledger (50 records, up to 30 runs per rule) deliberately does not sync to iCloud, avoiding double execution across devices. Chat tool scope is the current conversation; user dashboard shows all on-device rules.
- Test fixtures verify time arithmetic, rules and serialization; actual device notification delivery and background execution require device testing.
