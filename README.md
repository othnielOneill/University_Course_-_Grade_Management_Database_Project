# University Course and Grade Management Database

A MySQL 8.0 database for managing students, teachers, courses, enrolments and grades.
Course project for *Database Fundamentals & Systems*, Nanjing University of Information Science and Technology.

**Authors:** Agyapong Francis Kofi and Oneill Danso

## Features

- 12 tables in third normal form, with 12 foreign keys and 15 CHECK constraints
- Enrolment procedure that checks prerequisites, timetable clashes, capacity and student status
- Row locking, so parallel sessions cannot overbook a section
- Audit trail for every score change
- Five roles (DBA, registrar, teacher, student, analyst) with least-privilege access
- Sample data: 3,000 synthetic students, 1,856 course sections and 41,414 enrolments

## Files

| File | Purpose |
| --- | --- |
| `01_schema.sql` | Database, tables, keys and constraints |
| `02_programmability.sql` | Function, triggers, procedures and views |
| `03_data.sql` | Sample data |
| `04_optimization.sql` | Indexes, GPA summary table and daily refresh event |
| `05_security.sql` | Roles, privileges and demo accounts |
| `06_tests.sql` | 93 automated tests |
| `07_fixes.sql` | Corrections for the defects found by testing |
| `08_login_and_concurrency_tests.sql` | Manual tests with real logins and parallel sessions |
| `09_benchmark.sql` | Query and insert benchmark |
| `10_load_test.sql` | 40-session race and throughput test (uses `mysqlslap`) |
| `university_db_full.sql` | Full dump of scripts 01 to 04, without the fixes |

## Installation

Requires MySQL 8.0.30 or later and an administrator account.

> **Warning:** `01_schema.sql` deletes any existing database named `university_db`.

Run the scripts in this order from a terminal (on Windows, use Command Prompt, not PowerShell):

```sh
mysql -u root -p < 01_schema.sql
mysql -u root -p < 02_programmability.sql
mysql -u root -p < 03_data.sql
mysql -u root -p < 04_optimization.sql
mysql -u root -p < 05_security.sql
mysql -u root -p < 07_fixes.sql
```

Or restore the dump in place of scripts 01 to 04:

```sh
mysql -u root -p < university_db_full.sql
mysql -u root -p < 05_security.sql
mysql -u root -p < 07_fixes.sql
```

## Example

```sql
USE university_db;
CALL sp_enroll_student('2025010001', 1819, @r);
SELECT @r;
SELECT * FROM v_student_gpa ORDER BY gpa DESC LIMIT 10;
```

## Testing

```sh
mysql -u root -p -t < 06_tests.sql
```

Expected result with the fixes installed: 92 of 93 tests pass. Without them, 84 pass.
The tests create their own records and remove them afterwards.

For scripts 08 and 10, follow the instructions at the top of each file.
Script 09 builds a separate database; remove it afterwards with `DROP DATABASE university_bench;`.

## Known limitations

- Test B08 fails: 174 enrolments in the sample data have no passed prerequisite.
- Teachers can still change grades from earlier years. Each change is recorded in the audit trail.

## Security note

The passwords in `05_security.sql` are for demonstration only. Change them before using the database anywhere else.
All student and teacher records are synthetic.
