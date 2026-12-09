#requires -Version 5.1
<#
.SYNOPSIS
Runs the INFOMAN1 Week 16 verification suite against the disposable database.

.DESCRIPTION
This is the runner; verification.sql and report_checks.sql are the readable
case definitions. The runner:

  1. stops anything on port 8082 and rebuilds webdev2_week16_test from the real
     schema (docs/week13/schema.sql), the fictional seed and the rollback
     trigger;
  2. runs verification.sql as webdev2_test (the restricted runtime account);
  3. reads the committed result as webdev2_report (view only);
  4. proves the runtime and report privilege boundaries with expected denials;
  5. re-reads the REAL development database with hr_app / hr_report (read-only);
  6. measures EXPLAIN before and after the additive composite-index migration;
  7. starts the application, reproduces the cross-layer 500 on a trigger
     failure, and proves the row was rolled back;
  8. writes numbered evidence files and a PASS/FAIL summary.

It refuses to touch anything whose name is not webdev2_week16_test. Passwords
come from environment variables only; nothing is written to this repository.
#>

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# 0. Configuration and safety rails
# ---------------------------------------------------------------------------
$repo    = 'C:\Users\User\webdev2'
$mysql   = 'C:\Program Files\MySQL\MySQL Server 9.7\bin\mysql.exe'
$testDb  = 'webdev2_week16_test'
$runtime = 'webdev2_test'
$report  = 'webdev2_report'
$liveDb  = 'infoman1_week8'
$base    = 'http://127.0.0.1:8082'
$root    = 'C:\Users\User\infoman1\week16'
$ev      = Join-Path $root 'evidence'
$jar     = Join-Path $repo 'target\taskmanager-0.0.1-SNAPSHOT.jar'

if ($testDb -ne 'webdev2_week16_test') { throw "Refusing: unexpected database '$testDb'." }
if (-not (Test-Path $mysql))           { throw "mysql.exe not found: $mysql" }
if (-not (Test-Path $jar))             { throw "Build first: $jar is missing." }
if (-not (Test-Path (Join-Path $root 'verification.sql'))) { throw 'verification.sql missing.' }

# Local-only secrets. Never committed.
. "$env:TEMP\opencode\week16-secrets.ps1"     # MYSQL_ROOT_PASSWORD, TEST_DB_*, TEST_*_PASSWORD
. "$env:TEMP\opencode\week15-secrets.ps1"     # runtimePw, reportPw, rootPw (real dev DB accounts)

foreach ($name in 'MYSQL_ROOT_PASSWORD','TEST_DB_PASSWORD','TEST_REPORT_PASSWORD',
                  'TEST_MANAGER_PASSWORD','TEST_READER_PASSWORD') {
    if (-not (Get-Item "env:$name" -ErrorAction SilentlyContinue)) {
        throw "Environment variable $name is not set. See week16-secrets.ps1."
    }
}

New-Item -ItemType Directory -Force $ev | Out-Null
New-Item -ItemType Directory -Force (Join-Path $ev 'logs') | Out-Null
# Keep re-runs deterministic: numbered evidence is rewritten, never appended to.
Get-ChildItem $ev -File -Filter '*.txt' -ErrorAction SilentlyContinue | Remove-Item -Force

$results = New-Object System.Collections.Generic.List[object]

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Save-Text {
    param([string]$Name, [string]$Text)
    $path = Join-Path $ev $Name
    $normalised = $Text -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($path, $normalised,
        (New-Object System.Text.UTF8Encoding($false)))
}

function Add-Result {
    param(
        [string]$Id,
        [string]$Name,
        [string]$Expected,
        [string]$Actual
    )
    $pass = ($Actual -eq $Expected)
    $results.Add([pscustomobject]@{
        Id = $Id; Case = $Name; Expected = $Expected; Actual = $Actual; Pass = $pass
    })
    if (-not $pass) {
        throw "FAILED $Id - $Name`n  expected: $Expected`n  actual  : $Actual"
    }
    Write-Output ("PASS  {0,-4} {1} :: {2}" -f $Id, $Name, $Actual)
}

function Assert-Matches {
    param([string]$Id, [string]$Name, [string]$Text, [string]$Pattern)
    $ok = [bool]($Text -match $Pattern)
    $results.Add([pscustomobject]@{
        Id = $Id; Case = $Name; Expected = "/$Pattern/ present"; Actual = $(if ($ok) { 'present' } else { 'MISSING' }); Pass = $ok
    })
    if (-not $ok) { throw "FAILED $Id - $Name`n  pattern: $Pattern`n  text   : $Text" }
    Write-Output ("PASS  {0,-4} {1} :: /{2}/ present" -f $Id, $Name, $Pattern)
}

function Invoke-Sql {
    param(
        [Parameter(Mandatory)][string]$User,
        [Parameter(Mandatory)][string]$Password,
        [string]$Database,
        [Parameter(Mandatory)][string]$Sql,
        [switch]$Force,
        [switch]$Batch
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $mysql
    $arguments = @('--default-character-set=utf8mb4', '-h', '127.0.0.1', '-P', '3307', '-u', $User)
    if ($Force) { $arguments += '--force' }
    if ($Batch) { $arguments += @('-N', '-B') } else { $arguments += '--table' }
    if ($Database) { $arguments += $Database }
    $psi.Arguments = ($arguments -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.EnvironmentVariables['MYSQL_PWD'] = $Password

    $process = [System.Diagnostics.Process]::Start($psi)
    $process.StandardInput.Write($Sql)
    $process.StandardInput.Close()
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $out = $stdout.Result.TrimEnd()
    $err = $stderr.Result.TrimEnd()
    return [pscustomobject]@{
        Out  = $out
        Err  = $err
        All  = (($out + "`n" + $err).Trim())
        Code = $process.ExitCode
    }
}

function Get-Scalar {
    param([string]$User, [string]$Password, [string]$Sql, [string]$Database = $testDb)
    $r = Invoke-Sql -User $User -Password $Password -Database $Database -Sql $Sql -Batch
    $line = ($r.Out -split "`n" | Where-Object { $_.Trim() -ne '' } | Select-Object -First 1)
    if ($null -eq $line) { return '' }
    return $line.Trim()
}

function Get-QueryTable {
    param([string]$User, [string]$Password, [string]$Sql, [string]$Database = $testDb)
    return (Invoke-Sql -User $User -Password $Password -Database $Database -Sql $Sql).All
}

function Stop-App {
    Get-NetTCPConnection -LocalPort 8082 -State Listen -ErrorAction SilentlyContinue |
        ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 2
}

function Start-App {
    $env:DB_URL      = $env:TEST_DB_URL
    $env:DB_USER     = $env:TEST_DB_USER
    $env:DB_PASSWORD = $env:TEST_DB_PASSWORD
    $env:SESSION_COOKIE_SECURE = 'false'

    $log = "$env:TEMP\opencode\w16-infoman1-app.log"
    $err = "$env:TEMP\opencode\w16-infoman1-app.err.log"
    Remove-Item $log, $err -ErrorAction SilentlyContinue

    $proc = Start-Process -FilePath 'java' `
        -ArgumentList '-jar', 'target\taskmanager-0.0.1-SNAPSHOT.jar',
                      '--server.port=8082', '--spring.jpa.hibernate.ddl-auto=validate' `
        -WorkingDirectory $repo `
        -RedirectStandardOutput $log -RedirectStandardError $err -PassThru

    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 1
        if ($proc.HasExited) { throw "Application exited while starting. See $err" }
        try {
            $r = Invoke-WebRequest -Uri "$base/api/auth/csrf" -UseBasicParsing -TimeoutSec 2
            if ($r.StatusCode -eq 200) { return $proc }
        } catch { }
    }
    throw "Application did not become ready on $base."
}

function Call-Api {
    param(
        [string]$Method,
        [string]$Path,
        [string]$Body,
        $Session,
        $Csrf
    )
    $params = @{
        Uri             = "$base$Path"
        Method          = $Method
        UseBasicParsing = $true
        Headers         = @{ Accept = 'application/json' }
    }
    if ($Session) { $params.WebSession = $Session }
    if ($Csrf)    { $params.Headers[$Csrf.headerName] = $Csrf.token }
    if ($null -ne $Body) {
        $params.ContentType = 'application/json'
        $params.Body = $Body
    }
    try {
        $r = Invoke-WebRequest @params
        return [pscustomobject]@{ Code = [int]$r.StatusCode; Body = $r.Content }
    } catch {
        $resp = $_.Exception.Response
        if ($resp) {
            $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
            return [pscustomobject]@{ Code = [int]$resp.StatusCode; Body = $reader.ReadToEnd() }
        }
        return [pscustomobject]@{ Code = 0; Body = $_.Exception.Message }
    }
}

# ===========================================================================
# 1. Rebuild the disposable database
# ===========================================================================
Write-Output 'Stopping any application on 8082 ...'
Stop-App

Write-Output 'Rebuilding the disposable test database ...'
$setupOut = (& (Join-Path $repo 'docs\week16\test_db_setup.ps1') *>&1 | Out-String)
Save-Text 'logs/test-db-setup.txt' $setupOut
if ($setupOut -notmatch 'is ready') {
    throw "test_db_setup.ps1 did not finish cleanly:`n$setupOut"
}

$baseline = Get-Scalar $runtime $env:TEST_DB_PASSWORD @'
SELECT CONCAT((SELECT COUNT(*) FROM department), '|',
              (SELECT COUNT(*) FROM employee), '|',
              (SELECT COUNT(*) FROM salary_changes), '|',
              (SELECT ROUND(SUM(salary),2) FROM employee));
'@
Add-Result 'B0' 'seed baseline: departments|employees|ledger|payroll' '6|8|11|50900.00' $baseline

# Provision the two application logins (BCrypt hashes are generated, not stored).
Write-Output 'Provisioning reader and manager ...'
$env:DB_URL      = $env:TEST_DB_URL
$env:DB_USER     = 'root'
$env:DB_PASSWORD = $env:MYSQL_ROOT_PASSWORD
$env:PROVISION_READER_PASSWORD  = $env:TEST_READER_PASSWORD
$env:PROVISION_MANAGER_PASSWORD = $env:TEST_MANAGER_PASSWORD
$provLog = Join-Path $ev 'logs/provision.log'
$prov = Start-Process -FilePath 'java' `
    -ArgumentList '-jar', 'target\taskmanager-0.0.1-SNAPSHOT.jar', '--spring.profiles.active=provision' `
    -WorkingDirectory $repo -Wait -PassThru `
    -RedirectStandardOutput $provLog -RedirectStandardError "$provLog.err"
if ($prov.ExitCode -ne 0) { throw "Provisioning failed (exit $($prov.ExitCode)). See $provLog" }

# ===========================================================================
# 2. Runtime cases (verification.sql) as webdev2_test
# ===========================================================================
Write-Output 'Running verification.sql as webdev2_test ...'
$caseSql = Get-Content (Join-Path $root 'verification.sql') -Raw
$cases = Invoke-Sql -User $runtime -Password $env:TEST_DB_PASSWORD `
    -Database $testDb -Sql $caseSql -Force

$header = @"
========================================================================
INFOMAN1 Week 16 - Evidence 01: runtime-account verification cases
========================================================================
Session : $runtime@localhost on $testDb (the application's restricted account)
Command : mysql -h 127.0.0.1 -P 3307 -u $runtime --force --table $testDb
Input   : week16/verification.sql
Note    : the cases marked "expected: ERROR" MUST fail; the statement after
          each one shows that the rejected write changed nothing.
========================================================================

"@
Save-Text '01-runtime-cases.txt' ($header + $cases.All)

# Assertions on the committed state (independent of the transcript text).
Add-Result 'C1' 'valid create committed the employee and its HIRE row' `
    '4250.00|2|4250.00|0.00' `
    (Get-Scalar $runtime $env:TEST_DB_PASSWORD @'
SELECT CONCAT(e.salary, '|', COUNT(s.id), '|', COALESCE(SUM(s.amount_change),0), '|',
              ROUND(e.salary - COALESCE(SUM(s.amount_change),0), 2))
  FROM employee e LEFT JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.emp_code = 'C16A1' GROUP BY e.id, e.salary;
'@)

Add-Result 'C3' 'the raise moved the cached salary and appended exactly one row' `
    '4250.00|2' `
    (Get-Scalar $runtime $env:TEST_DB_PASSWORD @'
SELECT CONCAT(e.salary, '|', COUNT(s.id))
  FROM employee e JOIN salary_changes s ON s.employee_id = e.id
 WHERE e.emp_code = 'C16A1' GROUP BY e.id, e.salary;
'@)

Add-Result 'C4' 'the deleted candidate has no rows left' '0' `
    (Get-Scalar $runtime $env:TEST_DB_PASSWORD "SELECT COUNT(*) FROM employee WHERE emp_code = 'C16A2';")

Add-Result 'C7' 'the duplicate code left exactly the seed row' '1' `
    (Get-Scalar $runtime $env:TEST_DB_PASSWORD "SELECT COUNT(*) FROM employee WHERE emp_code = 'E1001';")

Add-Result 'C9' 'the FK protected employee 1 from deletion' '1' `
    (Get-Scalar $runtime $env:TEST_DB_PASSWORD 'SELECT COUNT(*) FROM employee WHERE id = 1;')

Add-Result 'C12' 'after rollback neither table kept the failed employee' '0|0|0' `
    (Get-Scalar $runtime $env:TEST_DB_PASSWORD @'
SELECT CONCAT((SELECT COUNT(*) FROM employee WHERE emp_code = 'FAIL2'),
              '|',
              (SELECT COUNT(*) FROM salary_changes s
                JOIN employee e ON e.id = s.employee_id
               WHERE e.emp_code = 'FAIL2'),
              '|',
              (SELECT COUNT(*) FROM employee WHERE salary = 999999.99));
'@)

foreach ($expectedError in @(
    @{ Id = 'C5';  Pattern = 'ERROR 1364'; Name = 'missing required salary is rejected' },
    @{ Id = 'C6a'; Pattern = 'ERROR 3819'; Name = 'invalid status is rejected by the CHECK' },
    @{ Id = 'C6b'; Pattern = 'ERROR 3819'; Name = 'invalid ledger reason is rejected by the CHECK' },
    @{ Id = 'C7e'; Pattern = 'ERROR 1062'; Name = 'duplicate emp_code is rejected by the unique key' },
    @{ Id = 'C8';  Pattern = 'ERROR 1452'; Name = 'missing department is rejected by the FK' },
    @{ Id = 'C9e'; Pattern = 'ERROR 1451'; Name = 'parent delete is rejected by the FK' },
    @{ Id = 'C12e'; Pattern = 'ERROR 1644'; Name = 'the trigger rejects the forced ledger row' }
)) {
    Assert-Matches $expectedError.Id $expectedError.Name $cases.All $expectedError.Pattern
}
Assert-Matches 'C12t' 'the trigger saw the employee row before failing' $cases.All 'employee_rows=1'

Add-Result 'C-state' 'state after the runtime cases' '6|9|13' `
    (Get-Scalar $runtime $env:TEST_DB_PASSWORD @'
SELECT CONCAT((SELECT COUNT(*) FROM department), '|',
              (SELECT COUNT(*) FROM employee), '|',
              (SELECT COUNT(*) FROM salary_changes));
'@)

# ===========================================================================
# 3. Report account: committed rows are visible through the view
# ===========================================================================
Write-Output 'Reading the committed result as webdev2_report ...'
$reportSql = Get-Content (Join-Path $root 'report_checks.sql') -Raw
$reportRun = Invoke-Sql -User $report -Password $env:TEST_REPORT_PASSWORD `
    -Database $testDb -Sql $reportSql

$reportHeader = @"
========================================================================
INFOMAN1 Week 16 - Evidence 02: report account sees the committed create
========================================================================
Session : $report@localhost on $testDb (SELECT on v_employee_salary only)
Command : mysql -h 127.0.0.1 -P 3307 -u $report --table $testDb
Input   : week16/report_checks.sql
Note    : this is a different connection and a different identity from the
          writer, so the rows prove a durable COMMIT.
========================================================================

"@
Save-Text '02-report-view-after-commit.txt' ($reportHeader + $reportRun.All)

Add-Result 'C2' 'whole-view totals after the commit' '9|55150.00|55150.00|0.00|0' `
    (Get-Scalar $report $env:TEST_REPORT_PASSWORD @'
SELECT CONCAT(COUNT(*), '|', ROUND(SUM(current_salary),2), '|', ROUND(SUM(ledger_total),2),
              '|', ROUND(SUM(drift),2), '|', SUM(drift <> 0))
  FROM v_employee_salary;
'@)

Add-Result 'C2b' 'the new employee reads back correctly through the join' '4250.00|2|4250.00|0.00' `
    (Get-Scalar $report $env:TEST_REPORT_PASSWORD @'
SELECT CONCAT(current_salary, '|', change_count, '|', ledger_total, '|', drift)
  FROM v_employee_salary WHERE employee = 'Vera Valid';
'@)

Add-Result 'C2c' 'the empty department returns zero view rows' '0' `
    (Get-Scalar $report $env:TEST_REPORT_PASSWORD "SELECT COUNT(*) FROM v_employee_salary WHERE department = 'Marketing';")

# ===========================================================================
# 4. Runtime privilege boundary
# ===========================================================================
Write-Output 'Checking the runtime privilege boundary ...'
$runtimeDenials = New-Object System.Text.StringBuilder
[void]$runtimeDenials.AppendLine('========================================================================')
[void]$runtimeDenials.AppendLine('INFOMAN1 Week 16 - Evidence 03: runtime account is denied')
[void]$runtimeDenials.AppendLine('========================================================================')
[void]$runtimeDenials.AppendLine("Session : $runtime@localhost on $testDb (a fresh connection)")
[void]$runtimeDenials.AppendLine('')
[void]$runtimeDenials.AppendLine('The session first proves it is valid, then attempts operations outside its')
[void]$runtimeDenials.AppendLine('grants. Each must fail; the valid read after each attempt shows the')
[void]$runtimeDenials.AppendLine('connection itself is healthy, so the refusals are about privileges.')
[void]$runtimeDenials.AppendLine('')

$runtimeChecks = @(
    @{ Label = 'valid read (control)'; Sql = 'SELECT COUNT(*) AS employees FROM employee;'; Denied = $false },
    @{ Label = 'SELECT on the report view'; Sql = 'SELECT COUNT(*) FROM v_employee_salary;'; Denied = $true },
    @{ Label = 'CREATE TABLE'; Sql = 'CREATE TABLE should_not_exist (id INT);'; Denied = $true },
    @{ Label = 'ALTER TABLE'; Sql = 'ALTER TABLE employee ADD COLUMN probe_flag INT;'; Denied = $true },
    @{ Label = 'UPDATE the append-only ledger'; Sql = 'UPDATE salary_changes SET amount_change = amount_change WHERE id = 1;'; Denied = $true },
    @{ Label = 'valid read (still healthy)'; Sql = 'SELECT COUNT(*) AS employees FROM employee;'; Denied = $false }
)
foreach ($check in $runtimeChecks) {
    $r = Invoke-Sql -User $runtime -Password $env:TEST_DB_PASSWORD -Database $testDb -Sql $check.Sql -Force
    $text = if ($r.All) { $r.All } else { '(no output)' }
    [void]$runtimeDenials.AppendLine("--- $($check.Label) ---")
    [void]$runtimeDenials.AppendLine("  SQL    : $($check.Sql)")
    [void]$runtimeDenials.AppendLine("  result : $($text -replace "`n", "`n           ")")
    [void]$runtimeDenials.AppendLine('')
    if ($check.Denied) {
        Assert-Matches ('P-' + $check.Label) "runtime denied: $($check.Label)" $r.All 'ERROR 1142|ERROR 1044'
    } else {
        if ($r.All -notmatch 'employees') { throw "Control query failed: $check.Label`n$($r.All)" }
    }
}
Save-Text '03-runtime-privilege-denials.txt' $runtimeDenials.ToString()

# ===========================================================================
# 5. Report privilege boundary
# ===========================================================================
Write-Output 'Checking the report privilege boundary ...'
$reportDenials = New-Object System.Text.StringBuilder
[void]$reportDenials.AppendLine('========================================================================')
[void]$reportDenials.AppendLine('INFOMAN1 Week 16 - Evidence 04: report account is denied')
[void]$reportDenials.AppendLine('========================================================================')
[void]$reportDenials.AppendLine("Session : $report@localhost on $testDb (SELECT on the view only)")
[void]$reportDenials.AppendLine('')

$reportChecks = @(
    @{ Label = 'valid read of the view (control)'; Sql = 'SELECT COUNT(*) AS view_rows FROM v_employee_salary;'; Denied = $false },
    @{ Label = 'SELECT on employee'; Sql = 'SELECT COUNT(*) FROM employee;'; Denied = $true },
    @{ Label = 'SELECT on salary_changes'; Sql = 'SELECT COUNT(*) FROM salary_changes;'; Denied = $true },
    @{ Label = 'INSERT into department'; Sql = "INSERT INTO department (name) VALUES ('Report write');"; Denied = $true },
    @{ Label = 'valid read of the view (still healthy)'; Sql = 'SELECT COUNT(*) AS view_rows FROM v_employee_salary;'; Denied = $false }
)
foreach ($check in $reportChecks) {
    $r = Invoke-Sql -User $report -Password $env:TEST_REPORT_PASSWORD -Database $testDb -Sql $check.Sql -Force
    $text = if ($r.All) { $r.All } else { '(no output)' }
    [void]$reportDenials.AppendLine("--- $($check.Label) ---")
    [void]$reportDenials.AppendLine("  SQL    : $($check.Sql)")
    [void]$reportDenials.AppendLine("  result : $($text -replace "`n", "`n           ")")
    [void]$reportDenials.AppendLine('')
    if ($check.Denied) {
        Assert-Matches ('R-' + $check.Label) "report denied: $($check.Label)" $r.All 'ERROR 1142|ERROR 1044'
    } else {
        if ($r.All -notmatch 'view_rows') { throw "Control query failed: $check.Label`n$($r.All)" }
    }
}
Save-Text '04-report-privilege-denials.txt' $reportDenials.ToString()

# ===========================================================================
# 6. The real development database, read-only, as the Week 15 accounts
# ===========================================================================
Write-Output 'Re-reading the real development database (read-only) ...'
$liveHeader = @"
========================================================================
INFOMAN1 Week 16 - Evidence 05: the REAL development database
========================================================================
Database : $liveDb (the Week 8 lineage database, not the disposable copy)
Accounts : hr_report@localhost (view only) and hr_app@localhost (DML)
Note     : read-only. No write below targets $liveDb. This proves the
           verification is not an isolated toy schema: the same view and the
           same restricted identities are used here.
========================================================================

"@
$liveReport = Get-QueryTable 'hr_report' $reportPw @'
SELECT COUNT(*)                            AS view_rows,
       ROUND(SUM(current_salary), 2)       AS total_current_salary,
       ROUND(SUM(ledger_total), 2)         AS total_ledger,
       ROUND(SUM(drift), 2)                AS total_drift,
       SUM(drift <> 0)                     AS drift_rows
  FROM v_employee_salary;

SELECT department, employee_id, employee, current_salary, change_count, ledger_total, drift
  FROM v_employee_salary
 WHERE employee_id = 2;

SELECT department, employee_id, employee, current_salary
  FROM v_employee_salary
 WHERE department = 'Marketing';
'@ $liveDb
$liveBase = Get-QueryTable 'hr_app' $runtimePw @'
SELECT (SELECT COUNT(*) FROM department)     AS departments,
       (SELECT COUNT(*) FROM employee)       AS employees,
       (SELECT COUNT(*) FROM salary_changes) AS ledger_rows;

SELECT id, employee_id, amount_change, reason, changed_at
  FROM salary_changes
 WHERE employee_id = 2
 ORDER BY id;
'@ $liveDb
Save-Text '05-real-database-report.txt' ($liveHeader + $liveReport + "`n" + $liveBase)

Add-Result 'C15' 'real database: view totals reconcile' '15|1131000.00|1131000.00|0.00|0' `
    (Get-Scalar 'hr_report' $reportPw @'
SELECT CONCAT(COUNT(*), '|', ROUND(SUM(current_salary),2), '|', ROUND(SUM(ledger_total),2),
              '|', ROUND(SUM(drift),2), '|', SUM(drift <> 0))
  FROM v_employee_salary;
'@ $liveDb)

Add-Result 'C15b' 'real database: employee 2 hand-checked (126050 + 5000)' '131050.00|2|131050.00|0.00' `
    (Get-Scalar 'hr_report' $reportPw @'
SELECT CONCAT(current_salary, '|', change_count, '|', ledger_total, '|', drift)
  FROM v_employee_salary WHERE employee_id = 2;
'@ $liveDb)

Add-Result 'C15c' 'real database: base counts' '7|15|20' `
    (Get-Scalar 'hr_app' $runtimePw @'
SELECT CONCAT((SELECT COUNT(*) FROM department), '|',
              (SELECT COUNT(*) FROM employee), '|',
              (SELECT COUNT(*) FROM salary_changes));
'@ $liveDb)

# ===========================================================================
# 7. EXPLAIN before/after the additive index migration
# ===========================================================================
Write-Output 'Building a realistic ledger history for the index measurement ...'
$volumeSql = @'
INSERT INTO employee
  (id, emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  (9001, 'IDX01', 'Index', 'Demo', 'Load Test', 0.00, '2020-01-01', 'ACTIVE', 1);

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
VALUES (9001, 0.00, 'HIRE', '2020-01-01 00:00:00.000000');

INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
SELECT 9001, 0.00, 'ADJUSTMENT', TIMESTAMP('2020-01-01 00:00:00') + INTERVAL n MINUTE
  FROM (SELECT ROW_NUMBER() OVER () AS n
          FROM information_schema.COLUMNS c1
          CROSS JOIN information_schema.COLUMNS c2
         LIMIT 20000) seq;

ANALYZE TABLE salary_changes;
'@
$volume = Invoke-Sql -User $runtime -Password $env:TEST_DB_PASSWORD -Database $testDb -Sql $volumeSql -Force
if ($volume.Code -ne 0) { throw "Volume setup failed:`n$($volume.All)" }

$demoCount = Get-Scalar $runtime $env:TEST_DB_PASSWORD `
    "SELECT COUNT(*) FROM salary_changes WHERE employee_id = 9001;"
Add-Result 'X0' 'demo history rows for the index measurement' '20001' $demoCount

$explainQuery = @'
EXPLAIN FORMAT=TRADITIONAL SELECT id, amount_change, reason, changed_at
  FROM salary_changes
 WHERE employee_id = 9001
 ORDER BY changed_at DESC
 LIMIT 20;
'@
$beforeHeader = @"
========================================================================
INFOMAN1 Week 16 - Evidence 06: EXPLAIN BEFORE the migration
========================================================================
Table   : $testDb.salary_changes
Indexes : PRIMARY(id), idx_salary_changes_employee(employee_id)
Query   : history for one employee, newest first, LIMIT 20
Rows    : 20,001 ledger rows for employee 9001
========================================================================

"@
$before = Invoke-Sql -User $runtime -Password $env:TEST_DB_PASSWORD -Database $testDb `
    -Sql ("SHOW INDEX FROM salary_changes;`n" + $explainQuery + "`nEXPLAIN ANALYZE SELECT id, amount_change, reason, changed_at FROM salary_changes WHERE employee_id = 9001 ORDER BY changed_at DESC LIMIT 20;")
Save-Text '06-explain-before-index.txt' ($beforeHeader + $before.All)
Assert-Matches 'X1' 'before the migration the plan sorts with a filesort' $before.All 'Using filesort'

Write-Output 'Applying the additive migration as administrator ...'
$migrationSql = Get-Content (Join-Path $root 'migration_add_salary_changes_employee_changed_at.sql') -Raw
$migration = Invoke-Sql -User 'root' -Password $env:MYSQL_ROOT_PASSWORD -Database $testDb -Sql $migrationSql
if ($migration.Code -ne 0) { throw "Migration failed:`n$($migration.All)" }
$migrationCheck = Invoke-Sql -User 'root' -Password $env:MYSQL_ROOT_PASSWORD -Database $testDb `
    -Sql "SHOW INDEX FROM salary_changes;`nSHOW CREATE TABLE salary_changes\G"
$migrationHeader = @"
========================================================================
INFOMAN1 Week 16 - Evidence 07: the migration applied
========================================================================
Applied  : week16/migration_add_salary_changes_employee_changed_at.sql
Run as   : root (a DBA/CI step; the application never alters the schema)
Change   : ADD INDEX idx_salary_changes_employee_changed (employee_id, changed_at)
========================================================================

"@
Save-Text '07-migration-applied.txt' ($migrationHeader + $migration.All + "`n" + $migrationCheck.All)

Add-Result 'X2' 'the composite index exists with the right column order' 'employee_id,changed_at' `
    (Get-Scalar 'root' $env:MYSQL_ROOT_PASSWORD @'
SELECT GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX)
  FROM information_schema.STATISTICS
 WHERE TABLE_SCHEMA = 'webdev2_week16_test'
   AND TABLE_NAME = 'salary_changes'
   AND INDEX_NAME = 'idx_salary_changes_employee_changed';
'@)

$afterHeader = @"
========================================================================
INFOMAN1 Week 16 - Evidence 08: EXPLAIN AFTER the migration
========================================================================
Table   : $testDb.salary_changes
Indexes : PRIMARY(id), idx_salary_changes_employee(employee_id),
          idx_salary_changes_employee_changed(employee_id, changed_at)
Query   : the same history query as evidence 06
========================================================================

"@
$after = Invoke-Sql -User $runtime -Password $env:TEST_DB_PASSWORD -Database $testDb `
    -Sql ($explainQuery + "`nEXPLAIN ANALYZE SELECT id, amount_change, reason, changed_at FROM salary_changes WHERE employee_id = 9001 ORDER BY changed_at DESC LIMIT 20;")
Save-Text '08-explain-after-index.txt' ($afterHeader + $after.All)
Assert-Matches 'X3' 'after the migration the plan uses the composite index' $after.All 'idx_salary_changes_employee_changed'
Assert-Matches 'X3a' 'after the migration the plan uses a backward index scan' $after.All 'Backward index scan'
if ($after.All -match 'Using filesort') {
    throw "The plan still uses a filesort after the migration:`n$($after.All)"
}
$results.Add([pscustomobject]@{
    Id = 'X3b'; Case = 'after the migration there is no filesort'; Expected = 'no filesort'; Actual = 'none'; Pass = $true
})
Write-Output 'PASS  X3b  after the migration there is no filesort :: none'

# Cleanup the volume demo and the committed test employee, child rows first.
$cleanupSql = @'
START TRANSACTION;
DELETE FROM salary_changes WHERE employee_id = 9001;
DELETE FROM salary_changes
 WHERE employee_id = (SELECT id FROM employee WHERE emp_code = 'C16A1');
DELETE FROM employee WHERE id = 9001;
DELETE FROM employee WHERE emp_code = 'C16A1';
COMMIT;
'@
$cleanup = Invoke-Sql -User $runtime -Password $env:TEST_DB_PASSWORD -Database $testDb -Sql $cleanupSql -Force
if ($cleanup.Code -ne 0) { throw "Cleanup failed:`n$($cleanup.All)" }

$finalRuntime = Get-Scalar $runtime $env:TEST_DB_PASSWORD @'
SELECT CONCAT((SELECT COUNT(*) FROM department), '|',
              (SELECT COUNT(*) FROM employee), '|',
              (SELECT COUNT(*) FROM salary_changes));
'@
Add-Result 'F1' 'the seed is restored after cleanup' '6|8|11' $finalRuntime
Add-Result 'F2' 'the view is back to eight rows with no drift' '8|0' `
    (Get-Scalar $report $env:TEST_REPORT_PASSWORD `
        'SELECT CONCAT(COUNT(*), ''|'', SUM(drift <> 0)) FROM v_employee_salary;')

$finalHeader = @"
========================================================================
INFOMAN1 Week 16 - Evidence 10: final state after cleanup
========================================================================
The additive index remains; the demo employee and the test employee are gone.
========================================================================

"@
$finalBody = Get-QueryTable $runtime $env:TEST_DB_PASSWORD @'
SELECT (SELECT COUNT(*) FROM department)     AS departments,
       (SELECT COUNT(*) FROM employee)       AS employees,
       (SELECT COUNT(*) FROM salary_changes) AS ledger_rows;
SELECT INDEX_NAME, GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX) AS columns_in_index
  FROM information_schema.STATISTICS
 WHERE TABLE_SCHEMA = 'webdev2_week16_test' AND TABLE_NAME = 'salary_changes'
 GROUP BY INDEX_NAME ORDER BY INDEX_NAME;
'@
$finalReport = Get-QueryTable $report $env:TEST_REPORT_PASSWORD `
    'SELECT COUNT(*) AS view_rows, SUM(drift <> 0) AS drift_rows FROM v_employee_salary;'
Save-Text '10-final-state.txt' ($finalHeader + $finalBody + "`n" + $finalReport)

# ===========================================================================
# 8. Cross-layer: the database rejects, the transaction rolls back, the API
#    hides the reason behind a generic 500.
# ===========================================================================
Write-Output 'Starting the application for the cross-layer probe ...'
$app = Start-App
try {
    $csrf = Invoke-RestMethod -Uri "$base/api/auth/csrf" -SessionVariable session -UseBasicParsing
    $loginBody = @{ username = 'manager'; password = $env:TEST_MANAGER_PASSWORD } | ConvertTo-Json
    $login = Call-Api -Method 'POST' -Path '/api/auth/login' -Body $loginBody -Session $session -Csrf $csrf
    if ($login.Code -ne 200) { throw "Login failed: HTTP $($login.Code) $($login.Body)" }
    $csrf2 = Invoke-RestMethod -Uri "$base/api/auth/csrf" -WebSession $session -UseBasicParsing

    $triggerBody = @{
        empCode = 'TRG01'; firstName = 'Trigger'; lastName = 'Probe'; jobTitle = 'Tester'
        salary = 999999.99; hireDate = '2024-01-01'; status = 'ACTIVE'; departmentId = 1
    } | ConvertTo-Json
    $triggerCall = Call-Api -Method 'POST' -Path '/api/employees' -Body $triggerBody -Session $session -Csrf $csrf2

    $duplicateBody = @{
        empCode = 'E1001'; firstName = 'Dup'; lastName = 'Probe'; jobTitle = 'Tester'
        salary = 1000.00; hireDate = '2024-01-01'; status = 'ACTIVE'; departmentId = 1
    } | ConvertTo-Json
    $duplicateCall = Call-Api -Method 'POST' -Path '/api/employees' -Body $duplicateBody -Session $session -Csrf $csrf2

    $dbError = Invoke-Sql -User $runtime -Password $env:TEST_DB_PASSWORD -Database $testDb -Force -Sql @'
START TRANSACTION;
INSERT INTO employee
  (emp_code, first_name, last_name, job_title, salary, hire_date, status, department_id)
VALUES
  ('TRG02', 'Direct', 'Probe', 'Tester', 999999.99, '2024-01-01', 'ACTIVE', 1);
INSERT INTO salary_changes (employee_id, amount_change, reason, changed_at)
SELECT id, 999999.99, 'HIRE', NOW(6) FROM employee WHERE emp_code = 'TRG02';
ROLLBACK;
'@

    $afterProbe = Get-Scalar $runtime $env:TEST_DB_PASSWORD @'
SELECT CONCAT((SELECT COUNT(*) FROM employee WHERE emp_code IN ('TRG01','TRG02')), '|',
              (SELECT COUNT(*) FROM employee), '|',
              (SELECT COUNT(*) FROM salary_changes));
'@

    $probeHeader = @"
========================================================================
INFOMAN1 Week 16 - Evidence 09: cross-layer failure (D19)
========================================================================
Layers: HTTP client -> Spring controller/service -> Hibernate/JDBC -> MySQL
Test   : the same trigger that proves rollback in case C12.
========================================================================

1. The API request and its response
   POST /api/employees  (manager session, valid CSRF)
   body: $($triggerBody -replace "`r?`n", ' ')
   -> HTTP $($triggerCall.Code)
   <- $($triggerCall.Body)

2. A real integrity error through the same API (contrast)
   POST /api/employees  (empCode E1001, duplicate of the seed)
   -> HTTP $($duplicateCall.Code)
   <- $($duplicateCall.Body)

3. The same failure directly in MySQL as webdev2_test
   (the specific reason the API did not show)
$($dbError.All -replace "`n", "`n   ")

4. Database state after both failures
   (rows for TRG01/TRG02 | employees | ledger rows)
   $afterProbe

Reading: MySQL names the failed constraint and even reports the row count it
could see inside the open transaction (employee_rows=1). Spring maps the
integrity family (duplicate, FK, CHECK) to 409, but SQLSTATE 45000 from a
user-defined SIGNAL is not a DataIntegrityViolationException, so it reaches
the catch-all handler and becomes a generic 500. The transaction boundary is
correct - nothing was written - but the API contract loses the diagnosis.
========================================================================

"@
    Save-Text '09-cross-layer-500.txt' $probeHeader
} finally {
    Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
}

Add-Result 'C18' 'the 500 path rolled back and wrote nothing' '0|8|11' $afterProbe
Add-Result 'C18b' 'the API reports a duplicate as 409 (contrast)' '409' $duplicateCall.Code.ToString()
Add-Result 'C18c' 'the API reports the trigger failure as a generic 500' '500' $triggerCall.Code.ToString()
Assert-Matches 'C18d' 'MySQL gave the specific reason the API hid' $dbError.All 'ERROR 1644.*employee_rows=1|employee_rows=1.*ERROR 1644'
if ($dbError.All -notmatch 'employee_rows=1') {
    throw "Expected the trigger message with employee_rows=1:`n$($dbError.All)"
}

# ===========================================================================
# 9. Summary
# ===========================================================================
$pass = @($results | Where-Object { $_.Pass }).Count
$total = $results.Count
$summary = New-Object System.Text.StringBuilder
[void]$summary.AppendLine('========================================================================')
[void]$summary.AppendLine('INFOMAN1 Week 16 - verification summary')
[void]$summary.AppendLine('========================================================================')
[void]$summary.AppendLine("Run at      : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')")
[void]$summary.AppendLine("Test DB     : $testDb (disposable)")
[void]$summary.AppendLine("Live DB     : $liveDb (read-only cross-check)")
[void]$summary.AppendLine("Result      : $pass / $total checks passed")
[void]$summary.AppendLine('')
[void]$summary.AppendLine('ID    Result  Case')
[void]$summary.AppendLine('----  ------  ------------------------------------------------------------')
foreach ($r in $results) {
    $mark = if ($r.Pass) { 'PASS' } else { 'FAIL' }
    [void]$summary.AppendLine(("{0,-5} {1,-6}  {2}" -f $r.Id, $mark, $r.Case))
}
[void]$summary.AppendLine('')
[void]$summary.AppendLine('Evidence files:')
[void]$summary.AppendLine('  00-run-summary.txt  (this file)')
Get-ChildItem $ev -File | Where-Object { $_.Name -ne '00-run-summary.txt' } | Sort-Object Name | ForEach-Object {
    [void]$summary.AppendLine("  $($_.Name)  ($($_.Length) bytes)")
}
Save-Text '00-run-summary.txt' $summary.ToString()

if ($pass -ne $total) { throw "$($total - $pass) check(s) failed. See 00-run-summary.txt." }

Write-Output ''
Write-Output $summary.ToString()
Write-Output "All $total checks passed. Evidence: $ev"
exit 0
