-- =====================================================================
-- 08_login_and_concurrency_tests.sql : MANUAL TESTS (good for a live demo)
-- These need real logins or two windows, so 06_tests.sql cannot do them.
-- Do NOT run this file in one go: open a connection for each part and
-- paste that part.  Expected results are in the comments.
-- =====================================================================

-- ---------------------------------------------------------------------
-- PART S : log in as  2025010001  (student)
-- ---------------------------------------------------------------------
USE university_db;
SELECT COUNT(*), COUNT(DISTINCT student_id) FROM v_my_grades;  -- S1: 4 rows, 1 student (only yourself)
SELECT * FROM student LIMIT 1;                                 -- S2: ERROR 1142 SELECT denied
CALL sp_enroll_student('2025010002', 1819, @r);                -- S3: ERROR 1370 EXECUTE denied (somebody else)
CALL sp_enroll_self(1819, @r); SELECT @r;                      -- S4: OK
CALL sp_enroll_self(1819, @r); SELECT @r;                      -- S5: ERROR: Already enrolled in or passed this course
CALL sp_drop_self(1819, @r);   SELECT @r;                      -- S6: OK

-- ---------------------------------------------------------------------
-- PART T : log in as  T00001  (teacher)
-- ---------------------------------------------------------------------
USE university_db;
SELECT COUNT(*) FROM v_my_sections;                            -- T1: 31 (own sections only)
SELECT * FROM enrollment LIMIT 1;                              -- T2: ERROR 1142 SELECT denied
CALL sp_record_scores(3, '2022010001', 100, 100, @r); SELECT @r;  -- T3: ERROR: You may only grade your own sections
CALL sp_record_scores(1, '2022010001', 101, 50, @r);  SELECT @r;  -- T4: ERROR: Check constraint 'ck_enr_usual' is violated.
-- T5 KNOWN GAP: a grade from 2022 can still be changed today -> OK
CALL sp_record_scores(1, '2022010001', 99, 99, @r);   SELECT @r;
CALL sp_record_scores(1, '2022010001', 74.9, 52.9, @r); SELECT @r;  -- put the old score back

-- ---------------------------------------------------------------------
-- PART R : log in as  registrar01
-- ---------------------------------------------------------------------
USE university_db;
CALL sp_enroll_student('2025010001', 1635, @r); SELECT @r;     -- R1: ERROR: Prerequisite not satisfied (CS203 needs CS103)
DELETE FROM student WHERE student_id = '2025010001';           -- R2: ERROR 1142 DELETE denied
UPDATE course_offering SET enrolled_count = enrolled_count WHERE offering_id = 1819;
                                                               -- R3: accepted before 07_fixes, ERROR 1143 after it

-- ---------------------------------------------------------------------
-- PART N : log in as  analyst01
-- ---------------------------------------------------------------------
USE university_db;
SELECT * FROM v_section_statistics LIMIT 3;                    -- N1: 3 rows
SELECT * FROM student LIMIT 1;                                 -- N2: ERROR 1142 SELECT denied
SELECT * FROM student_gpa_summary LIMIT 1;                     -- N3: returns a student before 07_fixes, ERROR 1142 after it

-- ---------------------------------------------------------------------
-- PART X1 : one student, two windows, two courses at the same time
--           (sections 1819 and 1829 are both Thursday, periods 7-8)
-- Open THREE root windows A, B and C.
-- ---------------------------------------------------------------------
-- A:
START TRANSACTION;
SELECT student_id FROM student WHERE student_id = '2025010001' FOR UPDATE;
-- B (waits):
CALL sp_enroll_student('2025010001', 1819, @r); SELECT @r;
-- C (waits):
CALL sp_enroll_student('2025010001', 1829, @r); SELECT @r;
-- A:
ROLLBACK;
-- Before 07_fixes: B and C both say OK  -> timetable clash stored (DEFECT)
-- After  07_fixes: one says OK, the other "ERROR: Timetable clash"
-- Clean up:
DELETE FROM enrollment WHERE student_id = '2025010001' AND offering_id IN (1819, 1829);

-- ---------------------------------------------------------------------
-- PART X2 : two students, one last seat.  Two root windows A and B.
-- ---------------------------------------------------------------------
-- A:
UPDATE course_offering SET max_capacity = 1 WHERE offering_id = 1649;
START TRANSACTION;
INSERT INTO enrollment (student_id, offering_id) VALUES ('2025010003', 1649);
-- B (waits for A):
CALL sp_enroll_student('2025010004', 1649, @r); SELECT @r;
-- A:
COMMIT;
-- B now says "ERROR: Course section is full" -> no overbooking
-- Clean up:
DELETE FROM enrollment WHERE student_id = '2025010003' AND offering_id = 1649;
UPDATE course_offering SET max_capacity = 80 WHERE offering_id = 1649;
