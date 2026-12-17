# Єдина команда для наявної cityair із бонусною V7 з попередньої роботи.
$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Set-Location $root
$compose = '.\pr7\docker-compose.yml'
function Check-Exit { if ($LASTEXITCODE -ne 0) { throw "Команда Docker/psql завершилася з кодом $LASTEXITCODE" } }
Write-Host '=== 1. Копіюю файли ПР8 у контейнер PostgreSQL ==='
docker compose -f $compose exec -T postgres sh -c 'rm -rf /tmp/pr8'
Check-Exit
docker compose -f $compose cp .\pr8 postgres:/tmp/pr8
Check-Exit
Write-Host '=== 2. Застосовую міграції ПР8 V8–V11 (включно з виправленнями) ==='
docker compose -f $compose exec -T postgres psql -v ON_ERROR_STOP=1 -U postgres -d cityair -f /tmp/pr8/db/migrate_kb_pr7_bonus_compatible.sql
Check-Exit
Write-Host '=== 3. Сценарні дані (повторний запуск безпечний) ==='
foreach ($file in @('10_air_test_week.sql','11_waste_scenarios.sql')) {
  docker compose -f $compose exec -T postgres psql -v ON_ERROR_STOP=1 -U postgres -d cityair -f "/tmp/pr8/db/seed/$file"
  Check-Exit
}
Write-Host '=== 4. Перевіряю тести ==='
docker compose -f $compose exec -T postgres psql -v ON_ERROR_STOP=1 -U postgres -d cityair -f /tmp/pr8/tests/run_tests.sql
Check-Exit
Write-Host '=== 5. Виконую SQL-запити ПР8 ==='
foreach ($name in @('k01_rules.sql','k02_facts.sql','k03_infer.sql','k04_actions.sql','k05_explain.sql','k06_tests.sql','k07_year.sql',
                   'v01_waste_facts.sql','v02_waste_infer.sql','v03_waste_explain.sql','v04_waste_tests.sql','v05_waste_period.sql')) {
  docker compose -f $compose exec -T postgres psql -v ON_ERROR_STOP=1 -U postgres -d cityair -f "/tmp/pr8/sql/$name"
  Check-Exit
}
Write-Host '=== 6. Завершено без SQL-помилок. Для здачі перевірте ще GitHub Actions pr8-kb ==='
