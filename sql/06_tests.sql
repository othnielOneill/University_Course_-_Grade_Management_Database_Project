-- =====================================================================
-- 06_tests.sql : AUTOMATED TEST SUITE for university_db (MySQL 8.0)
-- Run as root AFTER scripts 01-05.  Can be run again at any time.
--
-- How it works
--   * t_error : runs a statement that MUST be rejected, checks the reason
--   * t_value : runs a query and compares the answer with the expected one
--   * t_call  : calls a procedure and checks its p_result message
-- The suite creates its own students / courses / semesters (ZZ..., 999999...)
-- and removes them at the end; the last test proves your data is unchanged.
-- Results stay in university_test.test_result
-- =====================================================================
SET NAMES utf8mb4;
SET SQL_SAFE_UPDATES = 0;
SET autocommit = 1;
CREATE DATABASE IF NOT EXISTS university_test DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
DROP TABLE IF EXISTS university_test.test_result;
CREATE TABLE university_test.test_result (
    seq       INT AUTO_INCREMENT PRIMARY KEY,
    test_id   VARCHAR(6)   NOT NULL UNIQUE,
    area      VARCHAR(20)  NOT NULL,
    test_name VARCHAR(120) NOT NULL,
    expected  VARCHAR(200) NOT NULL,
    actual    VARCHAR(400) NULL,
    result    ENUM('PASS','FAIL') NOT NULL
);

USE university_db;
DROP PROCEDURE IF EXISTS t_error;
DROP PROCEDURE IF EXISTS t_value;
DROP PROCEDURE IF EXISTS t_call;
DROP PROCEDURE IF EXISTS t_cleanup;
DELIMITER $$

CREATE PROCEDURE t_error(p_id VARCHAR(6), p_area VARCHAR(20), p_name VARCHAR(120),
                         p_sql TEXT, p_expect VARCHAR(200))
BEGIN
    DECLARE v_msg TEXT DEFAULT 'accepted (no error)';
    BEGIN
        -- SQLWARNING is needed too: a bad ENUM value is error 1265, SQLSTATE 01000
        DECLARE EXIT HANDLER FOR SQLEXCEPTION, SQLWARNING
            GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        START TRANSACTION;
        SET @t_sql = p_sql;
        PREPARE s FROM @t_sql;
        EXECUTE s;
    END;
    ROLLBACK;
    INSERT INTO university_test.test_result (test_id, area, test_name, expected, actual, result)
    VALUES (p_id, p_area, p_name, CONCAT('rejected: ', p_expect), LEFT(v_msg, 400),
            IF(LOCATE(p_expect, v_msg) > 0, 'PASS', 'FAIL'));
END$$

CREATE PROCEDURE t_value(p_id VARCHAR(6), p_area VARCHAR(20), p_name VARCHAR(120),
                         p_sql TEXT, p_expect VARCHAR(200))
BEGIN
    DECLARE v_msg TEXT DEFAULT NULL;
    SET @t_val = NULL;
    BEGIN
        DECLARE EXIT HANDLER FOR SQLEXCEPTION
            GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        SET @t_sql = CONCAT('SELECT CAST((', p_sql, ') AS CHAR) INTO @t_val');
        PREPARE s FROM @t_sql;
        EXECUTE s;
    END;
    SET v_msg = COALESCE(v_msg, CAST(@t_val AS CHAR), 'NULL');
    INSERT INTO university_test.test_result (test_id, area, test_name, expected, actual, result)
    VALUES (p_id, p_area, p_name, p_expect, LEFT(v_msg, 400), IF(v_msg = p_expect, 'PASS', 'FAIL'));
END$$

CREATE PROCEDURE t_call(p_id VARCHAR(6), p_area VARCHAR(20), p_name VARCHAR(120),
                        p_call TEXT, p_expect VARCHAR(200))
BEGIN
    DECLARE v_msg TEXT DEFAULT NULL;
    SET @r = NULL;
    BEGIN
        DECLARE EXIT HANDLER FOR SQLEXCEPTION
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
            SET v_msg = CONCAT('procedure crashed: ', v_msg);
        END;
        SET @t_sql = CONCAT('CALL ', p_call);
        PREPARE s FROM @t_sql;
        EXECUTE s;
    END;
    SET v_msg = COALESCE(v_msg, @r, 'NULL');
    INSERT INTO university_test.test_result (test_id, area, test_name, expected, actual, result)
    VALUES (p_id, p_area, p_name, p_expect, LEFT(v_msg, 400),
            IF(LEFT(v_msg, CHAR_LENGTH(p_expect)) = p_expect, 'PASS', 'FAIL'));
END$$

-- removes every test row (also after an interrupted run)
CREATE PROCEDURE t_cleanup()
BEGIN
    UPDATE enrollment SET usual_score = NULL, exam_score = NULL WHERE student_id LIKE '999999%';
    DELETE FROM enrollment      WHERE student_id LIKE '999999%';
    DELETE FROM grade_audit     WHERE student_id LIKE '999999%';
    DELETE FROM course_offering WHERE course_id  LIKE 'ZZ%';
    DELETE FROM prerequisite    WHERE course_id  LIKE 'ZZ%';
    DELETE FROM course          WHERE course_id  LIKE 'ZZ%';
    DELETE FROM student         WHERE student_id LIKE '999999%';
    DELETE FROM teacher         WHERE teacher_id LIKE 'T9999%';
    DELETE FROM classroom       WHERE building = 'Test Building';
    DELETE FROM semester        WHERE academic_year IN ('2097-2098','2098-2099');
    DELETE FROM major           WHERE major_id = 'ZZ';
    DELETE FROM department      WHERE dept_id  = 'ZZ';
END$$
DELIMITER ;

CALL t_cleanup();
SET @sum_enr = (SELECT CONCAT(COUNT(*), '/', SUM(CRC32(CONCAT_WS('|', student_id, offering_id, enroll_time, usual_score, exam_score)))) FROM enrollment);
SET @sum_off = (SELECT CONCAT(COUNT(*), '/', SUM(CRC32(CONCAT_WS('|', offering_id, course_id, semester_id, teacher_id, room_id, weekday, start_period, end_period, max_capacity, enrolled_count)))) FROM course_offering);
SET @sum_aud = (SELECT COUNT(*) FROM grade_audit);

-- ---------------------------------------------------------------------
-- A. STRUCTURE : is everything installed?
-- ---------------------------------------------------------------------
CALL t_value('A01','Structure','12 base tables exist',
 'SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=''university_db'' AND table_type=''BASE TABLE''','12');
CALL t_value('A02','Structure','12 foreign keys exist',
 'SELECT COUNT(*) FROM information_schema.referential_constraints WHERE constraint_schema=''university_db''','12');
CALL t_value('A03','Structure','6 triggers on enrollment',
 'SELECT COUNT(*) FROM information_schema.triggers WHERE trigger_schema=''university_db'' AND event_object_table=''enrollment''','6');
CALL t_value('A04','Structure','7 project views exist',
 'SELECT COUNT(*) FROM information_schema.views WHERE table_schema=''university_db'' AND table_name IN (''v_transcript'',''v_student_gpa'',''v_section_statistics'',''v_course_catalog'',''v_my_grades'',''v_my_sections'',''v_my_roster'')','7');
CALL t_value('A05','Structure','1 function + 6 procedures exist',
 'SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema=''university_db'' AND (routine_name LIKE ''sp\\_%'' OR routine_name LIKE ''fn\\_%'')','7');
CALL t_value('A06','Structure','GPA refresh event is enabled',
 'SELECT status FROM information_schema.events WHERE event_schema=''university_db'' AND event_name=''ev_refresh_gpa''','ENABLED');
CALL t_value('A07','Structure','All base tables use InnoDB',
 'SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=''university_db'' AND table_type=''BASE TABLE'' AND engine<>''InnoDB''','0');

-- ---------------------------------------------------------------------
-- B. DATA QUALITY : is the loaded data consistent?
-- ---------------------------------------------------------------------
CALL t_value('B01','Data quality','enrolled_count equals the real number of enrolments',
 'SELECT COUNT(*) FROM course_offering o WHERE enrolled_count <> (SELECT COUNT(*) FROM enrollment e WHERE e.offering_id=o.offering_id)','0');
CALL t_value('B02','Data quality','total_score = 40% usual + 60% exam on every row',
 'SELECT COUNT(*) FROM enrollment WHERE NOT (total_score <=> ROUND(usual_score*0.4+exam_score*0.6,1))','0');
CALL t_value('B03','Data quality','student_id matches enrol year and major',
 'SELECT COUNT(*) FROM student WHERE LEFT(student_id,4)<>enroll_year OR SUBSTRING(student_id,5,2)<>major_id','0');
CALL t_value('B04','Data quality','No teacher has overlapping sections',
 'SELECT COUNT(*) FROM course_offering a JOIN course_offering b ON a.semester_id=b.semester_id AND a.teacher_id=b.teacher_id AND a.weekday=b.weekday AND a.offering_id<b.offering_id AND a.start_period<=b.end_period AND b.start_period<=a.end_period','0');
CALL t_value('B05','Data quality','No room has overlapping sections',
 'SELECT COUNT(*) FROM course_offering a JOIN course_offering b ON a.semester_id=b.semester_id AND a.room_id=b.room_id AND a.weekday=b.weekday AND a.offering_id<b.offering_id AND a.start_period<=b.end_period AND b.start_period<=a.end_period','0');
CALL t_value('B06','Data quality','No student has a timetable clash',
 'SELECT COUNT(*) FROM enrollment x JOIN course_offering a ON a.offering_id=x.offering_id JOIN enrollment y ON y.student_id=x.student_id AND y.offering_id>x.offering_id JOIN course_offering b ON b.offering_id=y.offering_id WHERE a.semester_id=b.semester_id AND a.weekday=b.weekday AND a.start_period<=b.end_period AND b.start_period<=a.end_period','0');
CALL t_value('B07','Data quality','No student passed the same course twice',
 'SELECT COUNT(*) FROM (SELECT 1 FROM enrollment JOIN course_offering USING (offering_id) WHERE total_score>=60 GROUP BY student_id, course_id HAVING COUNT(*)>1) z','0');
CALL t_value('B08','Data quality','Every prerequisite was passed in an earlier semester',
 'SELECT COUNT(*) FROM enrollment e JOIN course_offering o ON o.offering_id=e.offering_id JOIN prerequisite p ON p.course_id=o.course_id WHERE NOT EXISTS (SELECT 1 FROM enrollment e2 JOIN course_offering o2 ON o2.offering_id=e2.offering_id WHERE e2.student_id=e.student_id AND o2.course_id=p.prereq_course_id AND o2.semester_id<o.semester_id AND e2.total_score>=60)','0');
CALL t_value('B09','Data quality','Open-semester sections fit into their room',
 'SELECT COUNT(*) FROM course_offering o JOIN classroom r ON r.room_id=o.room_id JOIN semester s ON s.semester_id=o.semester_id WHERE s.enrollment_open=1 AND o.max_capacity>r.capacity','0');

-- ---------------------------------------------------------------------
-- FIXTURES (own test data)
-- ---------------------------------------------------------------------
INSERT INTO department (dept_id, dept_name) VALUES ('ZZ','Test Department');
INSERT INTO major (major_id, major_name, dept_id) VALUES ('ZZ','Test Major','ZZ');
INSERT INTO teacher VALUES ('T99991','Test Teacher 1','Lecturer','t99991@test','ZZ','2020-01-01'),
                           ('T99992','Test Teacher 2','Lecturer','t99992@test','ZZ','2020-01-01');
INSERT INTO classroom (building, room_no, capacity) VALUES ('Test Building','1',50);
SET @r1 = LAST_INSERT_ID();
INSERT INTO classroom (building, room_no, capacity) VALUES ('Test Building','2',50);
SET @r2 = LAST_INSERT_ID();
INSERT INTO semester (academic_year, term_no, start_date, end_date, enrollment_open) VALUES ('2097-2098',1,'2097-09-01','2098-01-15',1);
SET @sem_old = LAST_INSERT_ID();
INSERT INTO semester (academic_year, term_no, start_date, end_date, enrollment_open) VALUES ('2098-2099',1,'2098-09-01','2099-01-15',1);
SET @sem = LAST_INSERT_ID();
INSERT INTO student (student_id, student_name, gender, birth_date, email, major_id, enroll_year, status) VALUES
 ('9999990001','Test One',  'F','2004-01-01','s1@test','ZZ',2097,'active'),
 ('9999990002','Test Two',  'M','2004-01-01','s2@test','ZZ',2097,'suspended'),
 ('9999990003','Test Three','F','2004-01-01','s3@test','ZZ',2097,'active'),
 ('9999990004','Test Four', 'M','2004-01-01','s4@test','ZZ',2097,'active');
INSERT INTO course VALUES ('ZZ101','Test Basics',3.0,48,1,'required','ZZ'), ('ZZ102','Test Clash',2.0,32,1,'elective','ZZ'),
                          ('ZZ103','Test Small',2.0,32,1,'elective','ZZ'), ('ZZ104','Test Adjacent',2.0,32,1,'elective','ZZ'),
                          ('ZZ201','Test Advanced',2.0,32,2,'required','ZZ');
INSERT INTO prerequisite VALUES ('ZZ201','ZZ101');
INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES ('ZZ101',@sem_old,'T99991',@r1,1,1,2,50);
SET @o_old = LAST_INSERT_ID();
INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES ('ZZ101',@sem,'T99991',@r1,1,1,2,50);
SET @o101 = LAST_INSERT_ID();
INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES ('ZZ102',@sem,'T99992',@r2,1,2,3,50);
SET @o102 = LAST_INSERT_ID();   -- overlaps o101 in period 2
INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES ('ZZ103',@sem,'T99992',@r2,3,1,2,1);
SET @o103 = LAST_INSERT_ID();   -- one seat only
INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES ('ZZ104',@sem,'T99991',@r1,1,3,4,50);
SET @o104 = LAST_INSERT_ID();   -- starts right after o101
INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES ('ZZ201',@sem,'T99991',@r1,2,1,2,50);
SET @o201 = LAST_INSERT_ID();
-- history: student 3 failed ZZ101 with 59.9, student 4 passed with exactly 60
INSERT INTO enrollment (student_id, offering_id, usual_score, exam_score) VALUES
 ('9999990003',@o_old,59.9,59.9), ('9999990004',@o_old,60,60);
UPDATE semester SET enrollment_open = 0 WHERE semester_id = @sem_old;

-- ---------------------------------------------------------------------
-- C. CONSTRAINTS : bad data must be rejected
-- ---------------------------------------------------------------------
CALL t_error('C01','Constraints','Duplicate student_id (PK)',
 'INSERT INTO student VALUES (''9999990001'',''X'',''M'',''2004-01-01'',''x@test'',NULL,''ZZ'',2097,''active'')','student.PRIMARY');
CALL t_error('C02','Constraints','Duplicate student e-mail (UNIQUE)',
 'INSERT INTO student VALUES (''9999990009'',''X'',''M'',''2004-01-01'',''s1@test'',NULL,''ZZ'',2097,''active'')','uq_student_email');
CALL t_error('C03','Constraints','Student with unknown major (FK)',
 'INSERT INTO student VALUES (''9999990009'',''X'',''M'',''2004-01-01'',''x@test'',NULL,''QQ'',2097,''active'')','fk_student_major');
CALL t_error('C04','Constraints','student_id containing letters (CHECK)',
 'INSERT INTO student VALUES (''99999900A9'',''X'',''M'',''2004-01-01'',''x@test'',NULL,''ZZ'',2097,''active'')','ck_student_id');
CALL t_error('C05','Constraints','Enrol year 1999 (CHECK lower boundary)',
 'INSERT INTO student VALUES (''9999990009'',''X'',''M'',''2004-01-01'',''x@test'',NULL,''ZZ'',1999,''active'')','ck_student_year');
CALL t_error('C06','Constraints','Student without a name (NOT NULL)',
 'INSERT INTO student VALUES (''9999990009'',NULL,''M'',''2004-01-01'',''x@test'',NULL,''ZZ'',2097,''active'')','student_name');
CALL t_error('C07','Constraints','Invalid status value (ENUM)',
 'UPDATE student SET status=''sleeping'' WHERE student_id=''9999990001''','status');
CALL t_error('C08','Constraints','Delete a department that is in use (RESTRICT)',
 'DELETE FROM department WHERE dept_id=''ZZ''','foreign key constraint fails');
CALL t_error('C09','Constraints','Course with 0 credits (CHECK)',
 'UPDATE course SET credits=0 WHERE course_id=''ZZ101''','ck_course_credits');
CALL t_error('C10','Constraints','Course level 5 (CHECK)',
 'UPDATE course SET course_level=5 WHERE course_id=''ZZ101''','ck_course_level');
CALL t_error('C11','Constraints','Course is its own prerequisite (CHECK)',
 'INSERT INTO prerequisite VALUES (''ZZ101'',''ZZ101'')','ck_prereq_self');
CALL t_error('C12','Constraints','Semester ends before it starts (CHECK)',
 'UPDATE semester SET end_date=''2098-01-01'' WHERE semester_id=@sem','ck_semester_dates');
CALL t_error('C13','Constraints','Term number 3 (CHECK)',
 'UPDATE semester SET term_no=3 WHERE semester_id=@sem','ck_semester_term');
CALL t_error('C14','Constraints','Weekday 8 (CHECK)',
 'UPDATE course_offering SET weekday=8 WHERE offering_id=@o101','ck_offering_weekday');
CALL t_error('C15','Constraints','end_period before start_period (CHECK)',
 'UPDATE course_offering SET start_period=5, end_period=4 WHERE offering_id=@o101','ck_offering_period');
CALL t_error('C16','Constraints','Teacher double-booked, same start period (UNIQUE)',
 'INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES (''ZZ102'',@sem,''T99991'',@r2,1,1,1,10)','uq_offering_teacher_slot');
CALL t_error('C17','Constraints','Room double-booked, same start period (UNIQUE)',
 'INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES (''ZZ103'',@sem,''T99991'',@r2,3,1,2,10)','uq_offering_room_slot');
CALL t_error('C18','Constraints','Score 100.1 (CHECK upper boundary)',
 'UPDATE enrollment SET exam_score=100.1 WHERE student_id=''9999990004'' AND offering_id=@o_old','ck_enr_exam');
CALL t_error('C19','Constraints','Score -0.1 (CHECK lower boundary)',
 'UPDATE enrollment SET usual_score=-0.1 WHERE student_id=''9999990004'' AND offering_id=@o_old','ck_enr_usual');
CALL t_error('C20','Constraints','Writing total_score by hand (generated column)',
 'UPDATE enrollment SET total_score=100 WHERE student_id=''9999990004'' AND offering_id=@o_old','generated column');
CALL t_error('C21','Constraints','Teacher double-booked by OVERLAP (periods 3-4 and 4-5)',
 'INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES (''ZZ103'',@sem,''T99991'',@r2,1,4,5,10)','overlap');
CALL t_error('C22','Constraints','Room double-booked by OVERLAP',
 'INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES (''ZZ104'',@sem,''T99992'',@r1,1,4,5,10)','overlap');
CALL t_error('C23','Constraints','Section larger than its classroom',
 'INSERT INTO course_offering (course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity) VALUES (''ZZ101'',@sem,''T99992'',@r2,5,1,2,51)','room capacity');
CALL t_error('C24','Constraints','Circular prerequisite (A needs B, B needs A)',
 'INSERT INTO prerequisite VALUES (''ZZ101'',''ZZ201'')','Circular');

-- ---------------------------------------------------------------------
-- D. FUNCTION fn_grade_point : boundary values
-- ---------------------------------------------------------------------
CALL t_value('D01','Function','Lower bound of each band: 90 85 82 78 75 72 68 64 60 0',
 'SELECT CONCAT_WS('' '',fn_grade_point(90),fn_grade_point(85),fn_grade_point(82),fn_grade_point(78),fn_grade_point(75),fn_grade_point(72),fn_grade_point(68),fn_grade_point(64),fn_grade_point(60),fn_grade_point(0))','4.0 3.7 3.3 3.0 2.7 2.3 2.0 1.5 1.0 0.0');
CALL t_value('D02','Function','0.1 below each bound: 89.9 84.9 81.9 77.9 74.9 71.9 67.9 63.9 59.9',
 'SELECT CONCAT_WS('' '',fn_grade_point(89.9),fn_grade_point(84.9),fn_grade_point(81.9),fn_grade_point(77.9),fn_grade_point(74.9),fn_grade_point(71.9),fn_grade_point(67.9),fn_grade_point(63.9),fn_grade_point(59.9))','3.7 3.3 3.0 2.7 2.3 2.0 1.5 1.0 0.0');
CALL t_value('D03','Function','No score gives no grade point','SELECT fn_grade_point(NULL)','NULL');

-- ---------------------------------------------------------------------
-- E. PROCEDURES : enrol and drop
-- ---------------------------------------------------------------------
CALL t_call('E01','Procedures','Enrol: valid request','sp_enroll_student(''9999990001'',@o101,@r)','OK');
CALL t_value('E02','Procedures','...enrolled_count went from 0 to 1','SELECT enrolled_count FROM course_offering WHERE offering_id=@o101','1');
CALL t_call('E03','Procedures','Enrol: same course twice','sp_enroll_student(''9999990001'',@o101,@r)','ERROR: Already enrolled in or passed');
CALL t_call('E04','Procedures','Enrol: overlapping timetable (1-2 and 2-3)','sp_enroll_student(''9999990001'',@o102,@r)','ERROR: Timetable clash');
CALL t_call('E05','Procedures','Enrol: back-to-back classes are allowed (1-2 and 3-4)','sp_enroll_student(''9999990001'',@o104,@r)','OK');
CALL t_call('E06','Procedures','Enrol: prerequisite never taken','sp_enroll_student(''9999990001'',@o201,@r)','ERROR: Prerequisite not satisfied');
CALL t_call('E07','Procedures','Enrol: prerequisite failed with 59.9','sp_enroll_student(''9999990003'',@o201,@r)','ERROR: Prerequisite not satisfied');
CALL t_call('E08','Procedures','Enrol: prerequisite passed with exactly 60.0','sp_enroll_student(''9999990004'',@o201,@r)','OK');
CALL t_call('E09','Procedures','Enrol: course already passed earlier','sp_enroll_student(''9999990004'',@o101,@r)','ERROR: Already enrolled in or passed');
CALL t_call('E10','Procedures','Enrol: retake after failing is allowed','sp_enroll_student(''9999990003'',@o101,@r)','OK');
CALL t_call('E11','Procedures','Enrol: suspended student','sp_enroll_student(''9999990002'',@o103,@r)','ERROR: Only active students may enroll');
CALL t_call('E12','Procedures','Enrol: last free seat','sp_enroll_student(''9999990001'',@o103,@r)','OK');
CALL t_call('E13','Procedures','Enrol: section is full','sp_enroll_student(''9999990004'',@o103,@r)','ERROR: Course section is full');
CALL t_call('E14','Procedures','Enrol: semester is closed','sp_enroll_student(''9999990001'',@o_old,@r)','ERROR: Enrollment is closed');
CALL t_call('E15','Procedures','Enrol: section does not exist','sp_enroll_student(''9999990001'',4000000000,@r)','ERROR: Unknown course section');
CALL t_call('E16','Procedures','Enrol: student does not exist','sp_enroll_student(''9999990099'',@o102,@r)','ERROR: ');
CALL t_call('E17','Procedures','Drop: valid request','sp_drop_course(''9999990001'',@o104,@r)','OK');
CALL t_value('E18','Procedures','...the seat is released again','SELECT enrolled_count FROM course_offering WHERE offering_id=@o104','0');
CALL t_call('E19','Procedures','Drop: not enrolled','sp_drop_course(''9999990001'',@o104,@r)','ERROR: No such enrollment');
CALL t_call('E20','Procedures','Drop: semester is closed','sp_drop_course(''9999990004'',@o_old,@r)','ERROR: Semester closed');
CALL t_call('E21','Procedures','Grade: caller does not teach this section','sp_record_scores(@o101,''9999990001'',80,80,@r)','ERROR: You may only grade your own sections');

-- ---------------------------------------------------------------------
-- F. TRIGGERS
-- ---------------------------------------------------------------------
CALL t_error('F01','Triggers','Direct INSERT into a closed semester',
 'INSERT INTO enrollment (student_id,offering_id) VALUES (''9999990001'',@o_old)','Enrollment is closed');
CALL t_error('F02','Triggers','Direct INSERT into a full section',
 'INSERT INTO enrollment (student_id,offering_id) VALUES (''9999990004'',@o103)','Course section is full');
CALL t_error('F03','Triggers','Moving an enrolment to another section',
 'UPDATE enrollment SET offering_id=@o104 WHERE student_id=''9999990001'' AND offering_id=@o101','cannot be moved');
DELETE FROM grade_audit WHERE student_id LIKE '999999%';
UPDATE enrollment SET usual_score=80 WHERE student_id='9999990001' AND offering_id=@o101;
CALL t_value('F04','Triggers','Only one part graded: total_score stays NULL',
 'SELECT total_score FROM enrollment WHERE student_id=''9999990001'' AND offering_id=@o101','NULL');
UPDATE enrollment SET usual_score=85.5, exam_score=76.3 WHERE student_id='9999990001' AND offering_id=@o101;
CALL t_value('F05','Triggers','Weighting and rounding: 85.5 and 76.3 give 80.0',
 'SELECT total_score FROM enrollment WHERE student_id=''9999990001'' AND offering_id=@o101','80.0');
UPDATE enrollment SET enroll_time=NOW(), usual_score=85.5 WHERE student_id='9999990001' AND offering_id=@o101;
CALL t_value('F06','Triggers','Audit: 2 real changes logged, unchanged score not logged',
 'SELECT COUNT(*) FROM grade_audit WHERE student_id=''9999990001'' AND offering_id=@o101','2');
CALL t_value('F07','Triggers','Audit: old and new values and user are correct',
 'SELECT CONCAT_WS('' '',old_usual,IFNULL(old_exam,''NULL''),new_usual,new_exam,changed_by=USER()) FROM grade_audit WHERE student_id=''9999990001'' AND offering_id=@o101 ORDER BY audit_id DESC LIMIT 1','80.0 NULL 85.5 76.3 1');
CALL t_error('F08','Triggers','Deleting a graded enrolment',
 'DELETE FROM enrollment WHERE student_id=''9999990001'' AND offering_id=@o101','graded enrollment cannot be deleted');
CALL t_call('F09','Triggers','Drop procedure also refuses a graded enrolment','sp_drop_course(''9999990001'',@o101,@r)','ERROR: A graded enrollment');

-- ---------------------------------------------------------------------
-- G. VIEWS and GPA : compared with hand calculation
-- ---------------------------------------------------------------------
UPDATE enrollment SET usual_score=90, exam_score=90 WHERE student_id='9999990004' AND offering_id=@o201;
CALL t_value('G01','Views','GPA weighted by credits: (1.0*3 + 4.0*2)/5 = 2.20',
 'SELECT gpa FROM v_student_gpa WHERE student_id=''9999990004''','2.20');
CALL t_value('G02','Views','Credits earned = 3 + 2',
 'SELECT credits_earned FROM v_student_gpa WHERE student_id=''9999990004''','5.0');
CALL t_value('G03','Views','Failed course earns 0 credits',
 'SELECT credits_earned FROM v_student_gpa WHERE student_id=''9999990003''','0.0');
UPDATE enrollment SET usual_score=80, exam_score=80 WHERE student_id='9999990003' AND offering_id=@o101;
CALL t_value('G04','Views','Retake: both attempts count, (0.0*3 + 3.0*3)/6 = 1.50',
 'SELECT gpa FROM v_student_gpa WHERE student_id=''9999990003''','1.50');
CALL t_value('G05','Views','Transcript lists every graded course',
 'SELECT COUNT(*) FROM v_transcript WHERE student_id=''9999990004''','2');
CALL t_value('G06','Views','Section statistics: 1 pass + 1 fail = 50.0 %',
 'SELECT CONCAT_WS('' '',graded,max_score,min_score,pass_rate_pct) FROM v_section_statistics WHERE offering_id=@o_old','2 60.0 59.9 50.0');
CALL t_value('G07','Views','Catalogue shows 0 seats left in the full section',
 'SELECT seats_left FROM v_course_catalog WHERE offering_id=@o103','0');
CALL t_value('G08','Views','v_my_grades is empty for a login that is not a student',
 'SELECT COUNT(*) FROM v_my_grades','0');

-- ---------------------------------------------------------------------
-- H. OPTIMISATION objects
-- ---------------------------------------------------------------------
CALL sp_refresh_gpa();
CALL t_value('H01','Optimisation','GPA summary equals the live GPA view (differences)',
 'SELECT COUNT(*) FROM v_student_gpa v LEFT JOIN student_gpa_summary s ON s.student_id=v.student_id WHERE NOT (v.gpa<=>s.gpa AND v.credits_earned<=>s.credits_earned AND v.graded_courses<=>s.graded_courses)','0');
CALL t_value('H02','Optimisation','4 tuning indexes exist',
 'SELECT COUNT(DISTINCT index_name) FROM information_schema.statistics WHERE table_schema=''university_db'' AND index_name IN (''idx_student_name'',''idx_enrollment_total'',''idx_enrollment_offering_score'',''idx_gpa_major_gpa'')','4');
CALL t_value('H03','Optimisation','Redundant FK index on offering_id was removed',
 'SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema=''university_db'' AND index_name=''fk_enr_offering''','0');

-- ---------------------------------------------------------------------
-- I. PRIVILEGES granted to the roles (real logins: see 08)
-- ---------------------------------------------------------------------
CALL t_value('I01','Privileges','Students and teachers have no access to base tables',
 'SELECT COUNT(*) FROM mysql.tables_priv WHERE db=''university_db'' AND user IN (''role_student'',''role_teacher'') AND table_name NOT LIKE ''v\\_%''','0');
CALL t_value('I02','Privileges','No role except DBA can write enrollment directly',
 'SELECT COUNT(*) FROM mysql.tables_priv WHERE db=''university_db'' AND table_name=''enrollment''','0');
CALL t_value('I03','Privileges','Student may only run the two self-service procedures',
 'SELECT GROUP_CONCAT(routine_name ORDER BY routine_name) FROM mysql.procs_priv WHERE db=''university_db'' AND user=''role_student''','sp_drop_self,sp_enroll_self');
CALL t_value('I04','Privileges','No role can delete rows (except DBA)',
 'SELECT COUNT(*) FROM mysql.tables_priv WHERE db=''university_db'' AND FIND_IN_SET(''Delete'',table_priv)','0');
CALL t_value('I05','Privileges','Registrar cannot overwrite enrolled_count',
 'SELECT COUNT(*) FROM mysql.tables_priv WHERE db=''university_db'' AND user=''role_registrar'' AND table_name=''course_offering'' AND (FIND_IN_SET(''Update'',table_priv) OR FIND_IN_SET(''Insert'',table_priv))','0');
CALL t_value('I06','Privileges','Analyst cannot read data of individual students',
 'SELECT COUNT(*) FROM mysql.tables_priv WHERE db=''university_db'' AND user=''role_analyst'' AND table_name=''student_gpa_summary''','0');

-- ---------------------------------------------------------------------
-- CLEAN UP and prove that the real data is unchanged
-- ---------------------------------------------------------------------
CALL t_cleanup();
CALL sp_refresh_gpa();
ALTER TABLE course_offering AUTO_INCREMENT = 1;   -- InnoDB resets to MAX(id)+1
ALTER TABLE classroom       AUTO_INCREMENT = 1;
ALTER TABLE semester        AUTO_INCREMENT = 1;
ALTER TABLE grade_audit     AUTO_INCREMENT = 1;
CALL t_value('Z01','Clean-up','enrollment unchanged by the test run',
 'SELECT CONCAT(COUNT(*),''/'',SUM(CRC32(CONCAT_WS(''|'',student_id,offering_id,enroll_time,usual_score,exam_score))))=@sum_enr FROM enrollment','1');
CALL t_value('Z02','Clean-up','course_offering unchanged by the test run',
 'SELECT CONCAT(COUNT(*),''/'',SUM(CRC32(CONCAT_WS(''|'',offering_id,course_id,semester_id,teacher_id,room_id,weekday,start_period,end_period,max_capacity,enrolled_count))))=@sum_off FROM course_offering','1');
CALL t_value('Z03','Clean-up','grade_audit unchanged by the test run',
 'SELECT COUNT(*)=@sum_aud FROM grade_audit','1');
DROP PROCEDURE t_error;
DROP PROCEDURE t_value;
DROP PROCEDURE t_call;
DROP PROCEDURE t_cleanup;

-- ---------------------------------------------------------------------
-- RESULTS
-- ---------------------------------------------------------------------
SELECT test_id, area, test_name, expected, actual, result FROM university_test.test_result ORDER BY seq;
SELECT area, COUNT(*) AS tests, SUM(result='PASS') AS passed, SUM(result='FAIL') AS failed
  FROM university_test.test_result GROUP BY area WITH ROLLUP;
SELECT test_id, test_name, expected, actual FROM university_test.test_result WHERE result='FAIL' ORDER BY seq;
