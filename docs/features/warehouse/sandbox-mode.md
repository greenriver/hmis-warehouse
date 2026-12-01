---
sources:
  - app/models/sandbox_mode.rb
  - app/models/sandbox_mode/scrubber.rb
  - app/mail_interceptors/sandbox_email_interceptor.rb
  - config/initializers/sandbox_mode.rb
  - config/initializers/sandbox_email_interceptor.rb
  - lib/tasks/sandbox.rake
  - config/schedule.rb
---

# Sandbox Mode

Sandbox mode lets an environment built from a production snapshot run without contacting external partners. The application has no runtime integration checks. Partner traffic is stopped in two places: the scrub removes credentials and the rows that drive scheduled work, and the deployment's egress firewall and sandbox-only IAM role block whatever the database does not control. It has three parts: the `SANDBOX_MODE` switch (`SandboxMode`), the `sandbox:scrub` rake task (`SandboxMode::Scrubber`), and an email domain allow-list (`SandboxEmailInterceptor`). This doc does not cover the training-site email banner that `SandboxEmailInterceptor` also adds when `Rails.configuration.sandbox_email_mode` is on.

## The three switches

| Switch | What it does |
|---|---|
| `SANDBOX_MODE=true` | `SandboxMode.enabled?` is true only for the exact value `true`. Any other value, such as `1` or `TRUE`, is ignored and logged. |
| `SANDBOX_EMAIL_ALLOWED_DOMAINS` | Turns on the email domain filter when the variable is set at all. The value is a comma-separated list of domains. Set but empty means no domain is allowed, so all mail is dropped. |
| `rails sandbox:scrub` | Blanks credentials in the database and empties `delayed_jobs`. |

The switches are independent. `SANDBOX_MODE` does not turn on the email filter, and the email filter does not depend on `RAILS_ENV`. `SANDBOX_MODE` is read in three places: the scrub's precondition, the HMIS simulation schedule entry, and the boot log. On boot, `config/initializers/sandbox_mode.rb` logs a warning for each state: sandbox mode on, `SANDBOX_MODE` set to an ignored value, and the number of allowed email domains (never the domains).

## What goes dark, and what stops it

| Integration | Stopped by |
|---|---|
| ETO, HMIS import and custom import S3 reads, HMIS supplemental S3 sync, health SFTP import and MassHealth SOAP | Scrub: rows deactivated or their endpoints cleared, and credentials blanked. |
| CSG Engage, Built for Zero, Eccovia | Scrub: their callers select credentials without checking `active`, so the rows are soft-deleted (`SandboxMode::Scrubber::DISCARDED_CREDENTIAL_TYPES`) and Eccovia fetches are deleted. |
| Recurring HMIS exports, LFTP-to-S3 syncs | Scrub: rows soft-deleted, so the scheduled tasks find nothing. |
| SMS through SNS (`TextMessage::Message.send_pending!`) | Scrub: topics deactivated. Infrastructure: IAM denies `sns:Publish`, which also covers `TextMessage::Message#test!` run by hand. |
| TalentLMS and the training requirement | Scrub: the API key is blanked, the subdomain is cleared, and every course is given a past `end_date`, so no user has a required course and `ApplicationController#require_training!` makes no TalentLMS call. |
| HMIS external forms, the ClientView link, MCI, LINK, the AC data warehouse upload, app stats, `GrdaWarehouse::Tasks::GrStaffReport` | Scrub: these read an active `RemoteCredential` and find none. MCI fields are off in the HMIS frontend because `HmisExternalApis::AcHmis::Mci.enabled?` is false. |
| Public report publishing to S3 (`WarehouseReports::S3Toolset`) | Infrastructure: it reads only `S3_PUBLIC_*` or the IAM role, not `public_report_settings`. |
| Geocoding through Nominatim (`GrdaWarehouse::Place`) | Infrastructure: `NOMINATIM_HOST` and egress. |
| File storage (ActiveStorage), Slack notifications, LSA SQL Server | Infrastructure: the ENV checklist below. |

The `driver:hmis_simulation:run_all` schedule entry is also off: a staging-env sandbox would otherwise run the simulation against the cloned data, so with `SANDBOX_MODE=true` it is scheduled only when `ENABLE_HMIS_SIMULATION=true`.

## Decisions that shape behavior

- **Identity providers stay on.** The scrub sets `idp_service_configs.manage_users` to false on every row and leaves `active` and the other columns alone. Logins keep working and the sandbox stops creating or changing users in the provider.
- **Recurring HMIS exports.** The scrub soft-deletes every recurrence, which looks the same as a recurrence a user cancelled.
- **Scrub refusals.** `SandboxMode::Scrubber.authorize!` raises `Refused` when the environment is `production`, when `SANDBOX_MODE` is not on, or when `SANDBOX_SCRUB_CONFIRM` does not equal `Rails.env`. The rake task aborts with that message.

## Internal integrations that stay on

CAS (database writes and `configs.cas_url`), Superset (Doorkeeper and the Superset API), identity providers (oauth2-proxy, omniauth, `idp_service_configs`, Keycloak and Okta), and the HMIS frontend. The scrub does not touch their tables, ENV, or code paths, except for `manage_users` above. Inbound credentials (`oauth_applications`, `inbound_api_configurations`) are left as they are.

## What the scrub changes

`SandboxMode::Scrubber#run!` runs in separate transactions against the warehouse, app, and health databases and returns a hash of table name to rows written (for tables where only secrets change, rows scanned). It logs the three database names and each count at `warn`, never row contents.

- Credentials, hosts, and buckets in the warehouse integration tables are replaced with `sandbox-scrubbed`, `sandbox.invalid`, or `NULL`, and `active` is set false where the table has it. That includes the public report S3 settings and TalentLMS logins. Remote credential buckets and the TalentLMS subdomain are `NULL`, because any placeholder string there would still form a valid bucket name or host. `SandboxMode::Scrubber` is the authority on which tables and columns.
- Soft-deleted rows are scrubbed too, so restoring a deleted row cannot bring back working credentials.
- After the secrets are blanked, the rows that drive scheduled work are discarded: the credential types in `DISCARDED_CREDENTIAL_TYPES`, every recurring HMIS export, and every LFTP sync are soft-deleted, and `eccovia_fetches` is emptied. TalentLMS courses with no end date or a future one get yesterday's date. A second run leaves the same values: it reports the same counts for the scrubbed tables and 0 for the discard steps.
- Secrets are written through the `attr_encrypted` writer, so scrubbed values still decrypt and admin pages that render them do not raise.
- Data sources get `import_paused`. `delayed_jobs` is emptied. External-form settings in `AppConfigProperty` are pointed at `sandbox.invalid` or removed. `GrdaWarehouse::Config.invalidate_cache` runs afterward.
- Health tables are reported as `skipped` when no health database is configured or it has no `import_configs` table. When a health database is configured but cannot be reached, the scrub raises `Refused` before changing anything, because a health database attached later would keep its production Medicaid credentials, which scheduled jobs use.

## Email

`SandboxEmailInterceptor` is registered from an initializer when `Rails.configuration.sandbox_email_mode` is on or the domain filter is on.

- Addresses in `to`, `cc`, and `bcc` are kept only when the domain after `@` matches an allowed domain exactly, ignoring case. `example.org` does not allow `mail.example.org`. A field that fails to parse is cleared, including any valid addresses in it. Display names are preserved. When `sandbox_email_mode` is also on, `bcc` is then replaced with `SANDBOX_RECIPIENTS`. Those addresses skip the domain check and receive every mail that still has an allowed recipient, and any `bcc` address the filter kept is dropped.
- When all three fields end up empty on a real transport, delivery is cancelled. Logs carry counts, not addresses.
- The outer `Mail::DatabaseDelivery` pass is not filtered, so in-app `Message` rows are kept. Each recipient's real email goes through `ImmediateMailer`, which the interceptor filters.
- Keycloak and CAS send their own email outside this interceptor.

## Order of operations

1. The egress firewall and sandbox IAM role are in place.
2. Background workers are stopped, so no queued job runs against restored data.
3. The snapshot is restored.
4. `SANDBOX_MODE=true` and the rest of the ENV (checklist below) are set. The scrub boots the app, so production error-reporting ENV would report from the scrub run itself, and `sandbox:scrub` refuses to run without `SANDBOX_MODE`.
5. `SANDBOX_SCRUB_CONFIRM=<RAILS_ENV> rails sandbox:scrub` runs with the final database ENV, health database included. It refuses `production`, so a clone that runs as `production` has to be scrubbed under another environment name pointed at the same databases. A non-production `RAILS_ENV` for the running sandbox is safer: under `production`, every bucket name derived from the environment resolves to production's, Slack notification is on, and `sandbox_email_mode` is off, so every variable below has to be set explicitly.
6. Workers start. Starting them earlier lets queued jobs and scheduled tasks use the restored credentials.

## Infrastructure and ENV checklist

The scrub changes database rows only. These are set by the deployment, and the first two are prerequisites:

| Setting | Why it matters |
|---|---|
| Egress firewall | Blocks partner hosts the database cannot control. Allow `raw.githubusercontent.com`, or `Nickname.populate!` raises and stops the rest of `Importing::RunDailyImportsJob`. |
| Sandbox-only IAM role | No `sns:Publish`, no writes to production buckets, and no RDS start, stop, or create on production instances. SNS, public report publishing, and other AWS clients with no key of their own use this role. |
| `SANDBOX_MODE`, `SANDBOX_EMAIL_ALLOWED_DOMAINS`, `SANDBOX_RECIPIENTS` | The switches above, and the BCC list for sandbox email mode. |
| SMTP or SES endpoint and credentials | Real mail reaches this transport. Egress rules aimed at partners do not block it. |
| `ACTIVE_STORAGE_BUCKET` | Set to a sandbox copy. The default in `config/storage.yml` is derived from `RAILS_ENV`, and scheduled purges such as `PurgeSoftDeletedClientFilesJob` delete from it. |
| `S3_PUBLIC_BUCKET`; `S3_PUBLIC_ACCESS_KEY_ID`, `S3_PUBLIC_ACCESS_KEY_SECRET`, `S3_PUBLIC_URL` not copied | Public report publishing reads only these. |
| `NO_LSA_RDS=true`; `LSA_DB_HOST`, `RDS_IDENTIFIER`, and the other `RDS_*` unset | Otherwise an LSA run loads data into production's SQL Server, and `reporting:lsa_shut_down` stops it. |
| `NOMINATIM_HOST` | A sandbox server or an unreachable host. Otherwise addresses go to public OSM or production's server. |
| `EXCEPTION_WEBHOOK_URL`, `FORCE_EXCEPTION_NOTIFIER`, `WAREHOUSE_SENTRY_DSN`, `CACHE_HOST`/`CACHE_DB` | Errors otherwise report into production channels. A separate Redis matters because `ApplicationNotifier.flush_queues` posts to whatever webhook URL is queued there. |
| `S3_BUCKET_GENERAL`, `ASSETS_BUCKET_NAME`/`ASSETS_PREFIX`, `K8S_NAMESPACE` | Sandbox-specific. Deploy writes `maintenance.html` to the assets path, and the cron installer deletes cronjobs in its namespace that are not on its own list. |
| `FQDN` | Links in mail and exports otherwise point at production. |
| `DATABASE_CAS_DB`, `CAS_DATABASE_*` | CAS is an internal integration and the scrub does not touch it. These select which CAS database the sandbox writes to. |
| `KEYCLOAK_*`, `OKTA_*`, `HMIS_OKTA_*`, `ISS_URL`, `JWKS_URL` | Identity provider endpoints for the sandbox's own login. Restored `idp_service_configs` that point at the production Keycloak realm end production sessions on sandbox sign-out, so use a sandbox realm. |
| `SUPERSET_*` | Superset connection for the sandbox. |
| `ENABLE_HMIS_API` | Selects whether the sandbox serves the HMIS API. |
| `CENSUS_API_KEY`, `WEATHER_TOKEN` | Read-only public APIs with no PII. They stay on, using whatever keys the deployment sets. |
| `ENABLE_HMIS_SIMULATION` | Overrides the simulation schedule exclusion. |

## Adding an integration

Add the integration's credential columns to `SandboxMode::Scrubber` so the clone does not carry working secrets. If its caller selects rows without checking `active`, add its credential type to `DISCARDED_CREDENTIAL_TYPES` or soft-delete its rows in the scrub. If its endpoint or key comes from ENV, add it to the checklist above.

## Limits

- An admin can re-enter credentials on a scrubbed row or reactivate it. From then on the egress firewall and IAM role are the only controls.
- The scrub changes the running sandbox's database rows only. It does not cover the snapshot, any backup taken before the scrub, the `ENCRYPTION_KEY` the clone runs with, or inbound credentials (`oauth_applications`, `inbound_api_configurations`, and the bearer tokens in `report_tokens`). For each clone, operators decide whether to give it its own `ENCRYPTION_KEY`, whether to rotate or remove inbound credentials, and how to handle pre-scrub backups.
- `SANDBOX_MODE` and the email filter are separate switches. A sandbox with only one of them set can still send real mail or call partners.

## Related

- [Recurring HMIS Exports](recurring-hmis-exports.md): the scheduled runs the scrub cancels.
- [HMIS Supplemental Data](hmis-supplemental.md): the S3 sync the scrub turns off.
- [Background Jobs](background-jobs.md): the schedule and queues the runbook order refers to.
- [HMIS Simulation](hmis-simulation.md): the schedule entry sandbox mode suppresses.
