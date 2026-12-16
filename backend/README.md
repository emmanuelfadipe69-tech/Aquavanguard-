# AquaVanguard Supabase setup

The application is a static HTML/CSS/JavaScript PWA. Supabase is used only from the browser with the project URL and publishable key. Never put a service-role key or database password in browser configuration.

## Local configuration

1. Copy `backend/.env.example` to `backend/.env` and set `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`.
2. Keep `backend/.env` out of Git. The repository `.gitignore` already excludes it.
3. Run `python scripts/generate-supabase-config.py` to generate the local, gitignored `supabase-config.js`.
4. Serve the repository over HTTP; opening the HTML files as `file://` does not provide the expected browser behavior.

For Netlify, set `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` in Site configuration > Environment variables. The build command is `node scripts/generate-supabase-config.mjs`, and the publish directory is the repository root. Do not configure a service-role key.

## Fix source-directory policy helper permissions

If public source reads fail with `permission denied for function is_own_source_registration`, `is_own_report`, or `is_own_observation`, run `fix_source_registration_rls_grant.sql` in the Supabase SQL Editor as the project database owner. The `water_source_directory` view reads approved sources and counts public reports and observations; PostgreSQL evaluates the existing RLS policies on those tables too. The script revokes `EXECUTE` from `PUBLIC`, then grants it only on these three ownership-check helpers to `anon` and `authenticated`, which need to evaluate those policies. Anonymous calls to the checks return false because `auth.uid()` is null. The script does not change any RLS policy or expose private row data. The complete `schema.sql` and `aquavanguard_migration.sql` also include these restricted permissions for future project setup.

After applying it, confirm the explicit function ACLs:

```sql
select
  has_function_privilege('anon', 'public.is_own_source_registration(uuid)', 'EXECUTE') as anon_can_execute,
  has_function_privilege('authenticated', 'public.is_own_source_registration(uuid)', 'EXECUTE') as authenticated_can_execute,
  has_function_privilege('anon', 'public.is_own_report(uuid)', 'EXECUTE') as anon_can_check_reports,
  has_function_privilege('anon', 'public.is_own_observation(uuid)', 'EXECUTE') as anon_can_check_observations;
```

All four results should be `true`. To exercise the protected directory query under each API role from the SQL Editor:

```sql
begin;
set local role anon;
select count(*) from public.water_source_directory;
rollback;

begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000000', true);
select count(*) from public.water_source_directory;
rollback;
```

These are role/permission smoke tests, not a substitute for checking the Map page with an actual signed-in user and the project’s real public source records.

## Migration contents and compatibility

`schema.sql` is the complete, rerunnable SQL migration for the AquaVanguard public schema and Supabase Storage. It creates the source-centric tables, RPCs, RLS policies, indexes, four private evidence buckets, and Storage policies.

**Target compatibility:** the migration is designed for both a fresh Supabase project and existing AquaVanguard projects created from the known source-centric schema iterations. A different/custom schema is not guaranteed compatible; the migration stops on conflicting indexes, duplicate idempotency/subscription/quota data, public or incorrectly configured evidence buckets, or an incompatible existing directory view rather than guessing or deleting records.

It is designed for both a fresh Supabase project and a prior AquaVanguard schema. On an existing project it:

- Adds missing columns and indexes, assigns missing permanent `WS-`/`AV-` IDs, and retains existing rows.
- Keeps legacy anonymous-submission columns/data if present, but forces their defaults off and no longer exposes or writes them.
- Replaces all existing RLS policies on the listed AquaVanguard tables. PostgreSQL permissive policies combine with OR, so unknown old policies could otherwise bypass the new rules.
- Normalizes ownership and removes API execution from legacy `SECURITY DEFINER` functions that reference AquaVanguard tables, then grants only the audited RPCs and policy helpers.
- Replaces legacy Auth profile-creation hooks and removes old source-risk/history triggers that could reintroduce self-assigned privileges, alter risk outside moderation, or duplicate timeline events.
- Revokes API access to legacy views/materialized views that directly depend on AquaVanguard tables; only the current restricted `water_source_directory` view is explicitly granted.
- Removes legacy column-level SELECT grants on private identifiers and evidence paths as well as table-level grants.
- Replaces a former globally unique report idempotency key with uniqueness scoped to the reporter. This removes only the old constraint/index; it does not delete reports.
- Adds the four Storage buckets if absent. Existing buckets with these names must already be private; the migration stops if it finds one marked public.
- Rebuilds the read-only `water_source_directory` view without `CASCADE`, so stale private columns cannot remain in an older view. If another view depends on it, PostgreSQL stops and the dependency must be reviewed manually.

The migration intentionally fails rather than guessing when existing reporter-scoped idempotency keys, notification event keys, source subscriptions, or quota rows have duplicates that conflict with new uniqueness requirements. Resolve those duplicates manually after backup, then rerun. Legacy reports without a source remain private/unlisted; associate them only after a human verifies the correct source.

The SQL has not been executed against your Supabase project. Static review is not equivalent to PostgreSQL execution or live RLS testing.

## Apply safely

1. Take a Supabase backup/snapshot and inspect the target project's existing tables, policies, Storage buckets, and views.
2. Review all of `schema.sql`, especially the policy replacement and the old idempotency-constraint replacement described above.
3. Open Supabase SQL Editor and execute the whole file in one run. Do not run only selected sections.
4. If it stops, do not retry blindly: read the reported error. Existing-data duplicate checks or incompatible prior views may require investigation and a tailored additive migration.
5. Confirm the tables, functions, indexes, policies, and private Storage buckets in the Supabase dashboard.
6. Create an account through Supabase Auth and confirm it. Copy that exact `auth.users.id`; in SQL Editor run the bootstrap statement below as the project database owner:

   ```sql
   update public.user_profiles
   set role = 'administrator', onboarding_status = 'approved'
   where id = '<confirmed-auth-user-uuid>';
   ```

   Verify that exactly one row changed and that the ID belongs to the intended account. Never accept a role or administrator ID supplied by an untrusted user. The migration does not invent or create an administrator account.
7. Configure Supabase Authentication > URL Configuration with the production Netlify site URL and redirect URLs for the exact production and local origins used by the app. Avoid broad wildcard redirects where Supabase permits exact URLs.
8. Test the access matrix below on a disposable project before enabling shared submissions for real users.

## Access and moderation model

- Shared report, observation, follow-up, source-registration, and professional-verification submissions require authentication. There is no anonymous shared-submission path.
- A new water source remains pending moderation. A report can be submitted to a pending source, but remains private until both source and report moderation allow public discovery.
- Public queries require an approved, active, non-demonstration source and approved/public content. Pending, rejected, archived, private, and unmoderated timeline information stays private.
- Preliminary risk values are `Low` (Green), `Medium` (Orange), and `High` (Red). They are observation-based screening classifications, never proof that water is safe.
- Source risk is recalculated only from eligible public reports. Verification status is derived from the latest eligible assessment; the 365-day freshness window is an application default, not a laboratory or regulatory standard.
- Ordinary users cannot update roles, moderation state, visibility, or verification approval directly. Moderation and verification decisions use guarded RPCs. A moderator cannot review their own source/report content, and an administrator cannot approve their own verifier credentials or verification submission.
- Notifications are generated for source/report moderation, observation/follow-up decisions, verifier credential review, and verification review. Notification bodies are generic and idempotent.

## Private Storage

The migration provisions these non-public buckets (10 MiB per object, image/PDF MIME allowlist). If a bucket with one of these names already exists, it must already be private and use these limits; the migration stops instead of silently changing existing bucket behavior.

- `community-observation-evidence`
- `follow-up-evidence`
- `verification-documents`
- `verifier-credential-documents`

Object names must begin with the authenticated user's UUID folder, for example `<auth-user-uuid>/<opaque-file-name>`. Uploads are immutable through the browser API. Owners can read their own files; moderators can read community-observation and follow-up evidence; administrators can read professional and credential documents. Restrictive policies guard these buckets even if an older permissive Storage policy exists.

The current report form keeps photos on the device; it does not upload them to these buckets or create signed URLs. Storage rules are prepared, but the client upload/download workflow remains to be implemented before evidence paths can be used by the UI.

## Offline behavior and local data

Local drafts and the retry queue remain browser-local. The UI does not report a shared submission as successful until the RPC succeeds. Retried report submissions use reporter-scoped idempotency keys. Existing localStorage data is not automatically uploaded; users must explicitly submit a new shared report after signing in.

## Manual checks after applying

Run these checks using real test accounts in a disposable Supabase project:

| Actor | Expected checks |
|---|---|
| Unauthenticated / `anon` | Read only approved public sources/reports and permitted public history; cannot call submission, moderation, or verification RPCs; cannot read private Storage objects. |
| Ordinary authenticated user | Submit against active/pending eligible sources; read own private submissions and public content; cannot change role, visibility, moderation, or verification state; cannot subscribe to pending, rejected, archived, or demonstration sources; cannot read another user's private evidence. |
| Moderator | Approve/reject eligible sources, reports, observations, and follow-ups; cannot moderate their own submissions or registered source; cannot approve professional verification. |
| Professional verifier | Submit a verification only with their own currently approved credential and approved organisation; cannot directly approve or modify verification records. |
| Administrator | Review verifier credentials and verification records; self-approval is rejected; can manage approved organisation records; can mark old assessments outdated without erasing history. |

Also test: report ID generation and reporter-scoped retry behavior, source/report mismatch rejection, exact-source verification, notifications without duplicates, public-versus-private timeline filtering, subscription policy behavior, Storage path ownership, and source risk recalculation after approval/correction/rejection/archive.

## Known limitations

- No live database execution, authentication test, cross-account RLS test, Storage test, or Netlify deployment test has been performed.
- Supabase account-based submission quotas are atomic, but are not IP-based rate limiting or complete bot protection.
- Storage buckets and policies exist in SQL; file upload, signed-URL delivery, malware scanning, and photo metadata removal are not implemented in the browser yet.
- Existing project-specific policies on the listed AquaVanguard tables are replaced. Preserve any needed custom policy by reviewing and incorporating it before running the migration.
- Review any pre-existing `water_source_directory` view or dependent objects before execution; PostgreSQL may reject replacing an incompatible view definition.
