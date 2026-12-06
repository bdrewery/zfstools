# PostgreSQL snapshots

A dataset with `com.sun:auto-snapshot=postgresql` is snapshotted exactly like one set to `true`. zfstools does not put PostgreSQL in backup mode or run `CHECKPOINT`: a crash-consistent snapshot needs neither.

## What it protects

The database as it was at the moment of each snapshot. Starting PostgreSQL on a restored snapshot is like starting it after a crash at that moment: it replays its write-ahead log (WAL) and recovers. PostgreSQL describes this under "File System Level Backup" in its manual.

## What it does not protect

Unlogged tables: PostgreSQL empties them after a crash, so they come back empty.

## Setup

- Keep the data directory, `pg_wal` and every tablespace in one dataset, or in datasets under one dataset.
- Set `com.sun:auto-snapshot=postgresql` (or `true`) on that dataset.
- Keep every dataset under it mounted, with `true` or `postgresql` as its value for every interval (an override such as `com.sun:auto-snapshot:weekly=false` counts). Otherwise zfstools snapshots the dataset and its other children in separate commands, at different moments.

No database login, privilege or WAL archiving is needed.

## Restore

1. Stop PostgreSQL.
2. Roll back each dataset in the tree to the same snapshot with `zfs rollback`; it does not roll back child datasets, and rolling back past newer snapshots needs `-r`, which destroys them.
3. Start PostgreSQL. It recovers on its own.
