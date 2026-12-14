#!/bin/zsh
# Lee rutas (una por línea) por stdin e imprime las que son datos de salud reales.
# Lo comparten el hook de Claude (guard.sh) y el pre-commit de git (.githooks/pre-commit).
# El repo es público: estos archivos solo viven en ~/TrackAppData y en el iPhone.
grep -iE '(^|/)(export\.json|trackapp-export\.json|preferences\.plist|LabSeed\.json|Supabase\.json)$|\.(sqlite|sqlite-shm|sqlite-wal|store|store-shm|store-wal)$|(^|/)(TrackAppData|SkinPhotos|BodyPhotos|StoreBackups|snapshots)/' || true
