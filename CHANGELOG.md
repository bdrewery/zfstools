# Changelog

## Unreleased

Fixes
- `postgresql` datasets no longer run psql, whose `pg_start_backup()` call
  fails on PostgreSQL 15 and later (#55). They are snapshotted like `true`,
  so no config change is needed. See [docs/postgresql.md](docs/postgresql.md).
- A dataset such as `tank/ab` is no longer taken as a child of `tank/a`:
  excluding `tank/ab` no longer makes `tank/a` non-recursive, and a `mysql`
  `tank/ab` no longer sends `tank/a`'s snapshot through mysql.
- `-P` with a space in its value reaches zfs as one argument.

Changes
- A `mysql` dataset with a `postgresql` dataset under it is snapshotted with
  mysql's `FLUSH TABLES WITH READ LOCK`, as any `mysql` dataset is, rather
  than with psql's backup calls.

Packaging
- The gem also ships docs/ and this changelog.

## v0.3.7 - 2026-12-04

New
- `zfs-auto-snapshot`: `-s/--snapshot-prefix PREFIX` sets the snapshot name
  prefix; the default is still "zfs-auto-snap".

Fixes
- `zfs-auto-snapshot`: Fixed zero-sized snapshot deletions to check for size
   between deletions as each may change the size of another snapshot.
- Commands now show usage rather than backtrace on invalid arguments.

Packaging
- The gem now declares getoptlong as its only run-time dependency, and
  ships only bin/, lib/, README.md and LICENSE.txt.
- jeweler is replaced by a hand-written gemspec and Bundler's gem tasks;
  development dependencies are updated, clearing the Dependabot alerts.
- An RSpec test suite that runs without ZFS replaces the empty Cucumber
  features.

## v0.3.6 - 2015-09-28

Fixes
- Volumes (zvols) are snapshotted again; v0.3.3 skipped them as unmounted.

## v0.3.5 - 2015-09-15

Fixes
- `zfs-auto-snapshot`: on ZFS with bookmarks support, no longer stops
  with a division by zero, added in v0.3.3, when it has no datasets to
  snapshot non-recursively, or none to snapshot recursively.

Changes
- `zfs-auto-snapshot`: on ZFS with bookmarks support, a `mysql` or
  `postgresql` dataset is snapshotted on its own; it no longer makes the
  other datasets snapshotted the same way (recursively or not) be
  snapshotted one at a time.

## v0.3.4 - 2015-09-14

Fixes
- `zfs-auto-snapshot`: the single snapshot command added in v0.3.3 failed
  for datasets on more than one pool; it now runs once per pool.

## v0.3.3 - 2015-09-14

New
- `zfs-auto-snapshot`: on ZFS with bookmarks support, snapshots are
  taken in one `zfs snapshot` command rather than one each.

Fixes
- Unmounted filesystems are no longer snapshotted; their snapshots were
  created but never expired (#26).
- Dataset names with spaces are handled.
- `-P POOL` covers the pool's child datasets when expiring and cleaning up
  snapshots, not only the pool's top dataset.
