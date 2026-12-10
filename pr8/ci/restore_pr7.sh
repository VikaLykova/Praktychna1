#!/usr/bin/env bash
# Відтворює у CI базу ПР7 V1–V6, оминаючи лише додаткову V7 ПР7.
# Історичний pr7/db/migrate.sql НЕ змінюється в репозиторії.
set -euo pipefail
export PGDATABASE="${PGDATABASE:-cityair}"
base='pr7/db/.pr8_migrate_base.sql'
trap 'rm -f "$base"' EXIT
python3 - <<'PY'
from pathlib import Path
src=Path('pr7/db/migrate.sql').read_text(encoding='utf-8')
anchor='-- ---------- V7: періодичність вивезення ----------'
if anchor not in src:
    raise RuntimeError('Не знайдено блок V7 у міграціях ПР7; перевірте актуальний файл pr7/db/migrate.sql')
Path('pr7/db/.pr8_migrate_base.sql').write_text(
    src.split(anchor,1)[0] + '\nSELECT version, script FROM schema_history ORDER BY version;\n',
    encoding='utf-8')
PY
psql -v ON_ERROR_STOP=1 -c 'ALTER DATABASE cityair SET search_path = airq, public'
psql -v ON_ERROR_STOP=1 -f "$base"
for f in pr7/db/seed/*.sql; do
 echo "seed: $f"
 psql -v ON_ERROR_STOP=1 -q -f "$f"
done
