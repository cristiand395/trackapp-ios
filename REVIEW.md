# Review instructions

Failure here means health data ends up in this public repo, or the iPhone store is lost
or moved aside after a migration. Either is always Important.

- A claim about behavior needs a file and a line as evidence.
- Changes in `Models/` need a matching migration check; changes in `Domain/SyncPlan.swift` or
  `Services/CloudSync.swift` must keep the delete brake that stops Supabase from being emptied.
- If a bug is part of a pattern, say so, so every case gets fixed.
- Skip `project.pbxproj`, `Package.resolved`, `previews/` and anything `check.sh` already checks.
- Style and naming are a Nit. Report five of those at most.
