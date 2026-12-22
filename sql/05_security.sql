-- =====================================================================
-- 05_security.sql : least-privilege access control (roles + accounts)
-- Run as a MySQL administrator.  Passwords below are DEMO values only.
-- =====================================================================
USE university_db;

-- ---- roles ----------------------------------------------------------
CREATE ROLE IF NOT EXISTS 'role_dba', 'role_registrar', 'role_teacher',
                          'role_student', 'role_analyst';

-- DBA: everything inside the application schema (not global privileges)
GRANT ALL PRIVILEGES ON university_db.* TO 'role_dba';

-- Registrar: maintain master data, register students through procedures
GRANT SELECT, INSERT, UPDATE ON university_db.student         TO 'role_registrar';
GRANT SELECT, INSERT, UPDATE ON university_db.teacher         TO 'role_registrar';
GRANT SELECT, INSERT, UPDATE ON university_db.course          TO 'role_registrar';
GRANT SELECT, INSERT, UPDATE ON university_db.course_offering TO 'role_registrar';
GRANT SELECT                 ON university_db.semester        TO 'role_registrar';
GRANT SELECT                 ON university_db.department      TO 'role_registrar';
GRANT SELECT                 ON university_db.major           TO 'role_registrar';
GRANT SELECT                 ON university_db.classroom       TO 'role_registrar';
GRANT SELECT                 ON university_db.v_transcript    TO 'role_registrar';
GRANT SELECT                 ON university_db.v_student_gpa   TO 'role_registrar';
GRANT EXECUTE ON PROCEDURE university_db.sp_enroll_student    TO 'role_registrar';
GRANT EXECUTE ON PROCEDURE university_db.sp_drop_course       TO 'role_registrar';

-- Teacher: sees only own sections / rosters, grades only through procedure
GRANT SELECT  ON university_db.v_my_sections   TO 'role_teacher';
GRANT SELECT  ON university_db.v_my_roster     TO 'role_teacher';
GRANT SELECT  ON university_db.v_course_catalog TO 'role_teacher';
GRANT EXECUTE ON PROCEDURE university_db.sp_record_scores TO 'role_teacher';

-- Student: sees only own grades, browses catalogue, self-service enrolment
GRANT SELECT  ON university_db.v_my_grades      TO 'role_student';
GRANT SELECT  ON university_db.v_course_catalog TO 'role_student';
GRANT EXECUTE ON PROCEDURE university_db.sp_enroll_self TO 'role_student';
GRANT EXECUTE ON PROCEDURE university_db.sp_drop_self   TO 'role_student';

-- Analyst: aggregated, non-personal statistics only
GRANT SELECT ON university_db.v_section_statistics TO 'role_analyst';
GRANT SELECT ON university_db.student_gpa_summary   TO 'role_analyst';

-- ---- demo accounts (MySQL login name = student_id / teacher_id) -----
-- Password policy: expiry + lock after 5 failed logins for 1 day
CREATE USER IF NOT EXISTS 'dba_li'@'localhost'      IDENTIFIED BY 'Dba#Demo2026!x'
    PASSWORD EXPIRE INTERVAL 90 DAY FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1;
CREATE USER IF NOT EXISTS 'registrar01'@'localhost' IDENTIFIED BY 'Reg#Demo2026!x'
    PASSWORD EXPIRE INTERVAL 90 DAY FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1;
CREATE USER IF NOT EXISTS 'analyst01'@'localhost'   IDENTIFIED BY 'Ana#Demo2026!x'
    PASSWORD EXPIRE INTERVAL 90 DAY FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1;
CREATE USER IF NOT EXISTS 'T00001'@'localhost'      IDENTIFIED BY 'Tch#Demo2026!x'
    PASSWORD EXPIRE INTERVAL 180 DAY FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1;
CREATE USER IF NOT EXISTS '2025010001'@'localhost'  IDENTIFIED BY 'Stu#Demo2026!x'
    PASSWORD EXPIRE INTERVAL 180 DAY FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1;
CREATE USER IF NOT EXISTS '2025010002'@'localhost'  IDENTIFIED BY 'Stu#Demo2026!y'
    PASSWORD EXPIRE INTERVAL 180 DAY FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1;

GRANT 'role_dba'       TO 'dba_li'@'localhost';
GRANT 'role_registrar' TO 'registrar01'@'localhost';
GRANT 'role_analyst'   TO 'analyst01'@'localhost';
GRANT 'role_teacher'   TO 'T00001'@'localhost';
GRANT 'role_student'   TO '2025010001'@'localhost', '2025010002'@'localhost';
SET DEFAULT ROLE ALL TO 'dba_li'@'localhost', 'registrar01'@'localhost', 'analyst01'@'localhost',
                        'T00001'@'localhost', '2025010001'@'localhost', '2025010002'@'localhost';
FLUSH PRIVILEGES;
