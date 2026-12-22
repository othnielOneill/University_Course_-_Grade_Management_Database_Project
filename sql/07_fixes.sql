-- =====================================================================
-- 07_fixes.sql : OPTIONAL fixes for the defects found by 06_tests.sql
-- Run as root after 01-05.  Then run 06_tests.sql again.
-- Not fixed here: B08 (prerequisite history in the sample data)
-- =====================================================================
USE university_db;
SET NAMES utf8mb4;
SET SQL_SAFE_UPDATES = 0;

-- Data (test B09): sections of the open semester may not exceed their room
UPDATE course_offering o
  JOIN classroom r ON r.room_id = o.room_id
  JOIN semester  s ON s.semester_id = o.semester_id
   SET o.max_capacity = r.capacity
 WHERE s.enrollment_open = 1
   AND o.max_capacity > r.capacity
   AND o.enrolled_count <= r.capacity;

DROP PROCEDURE IF EXISTS sp_enroll_student;
DROP PROCEDURE IF EXISTS check_offering;
DROP TRIGGER   IF EXISTS trg_offering_bi;
DROP TRIGGER   IF EXISTS trg_offering_bu;
DROP TRIGGER   IF EXISTS trg_prerequisite_bi;
DELIMITER $$

-- FIX 1 (test E16): an unknown student crashed the procedure, because the
--        MySQL error text is longer than p_result VARCHAR(200)
-- FIX 2 (test X1 in 08): same student enrolling from two sessions
CREATE PROCEDURE sp_enroll_student(IN p_student CHAR(10), IN p_offering INT UNSIGNED,
                                   OUT p_result VARCHAR(200))
SQL SECURITY DEFINER
proc: BEGIN
    DECLARE v_course  CHAR(5) DEFAULT NULL;
    DECLARE v_sem     INT;
    DECLARE v_wd      TINYINT;
    DECLARE v_sp      TINYINT;
    DECLARE v_ep      TINYINT;
    DECLARE v_missing INT;
    DECLARE v_dup     INT;
    DECLARE v_clash   INT;
    DECLARE v_student CHAR(10) DEFAULT NULL;
    DECLARE v_msg     TEXT DEFAULT '';

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        ROLLBACK;
        SET p_result = LEFT(CONCAT('ERROR: ', v_msg), 200);      -- FIX 1
    END;

    START TRANSACTION;

    -- FIX 2: lock the student first, so two parallel sessions of the same
    -- student are handled one after the other and the clash check is reliable
    SELECT student_id INTO v_student FROM student
     WHERE student_id = p_student FOR UPDATE;
    IF v_student IS NULL THEN
        ROLLBACK; SET p_result = 'ERROR: Unknown student'; LEAVE proc;
    END IF;

    SELECT course_id, semester_id, weekday, start_period, end_period
      INTO v_course, v_sem, v_wd, v_sp, v_ep
      FROM course_offering WHERE offering_id = p_offering FOR UPDATE;

    IF v_course IS NULL THEN
        ROLLBACK; SET p_result = 'ERROR: Unknown course section'; LEAVE proc;
    END IF;

    -- already taking this course this semester, or already passed it
    SELECT COUNT(*) INTO v_dup
      FROM enrollment e JOIN course_offering o2 ON o2.offering_id = e.offering_id
     WHERE e.student_id = p_student AND o2.course_id = v_course
       AND (o2.semester_id = v_sem OR e.total_score >= 60);
    IF v_dup > 0 THEN
        ROLLBACK; SET p_result = 'ERROR: Already enrolled in or passed this course'; LEAVE proc;
    END IF;

    -- every prerequisite must have been passed (total_score >= 60)
    SELECT COUNT(*) INTO v_missing
      FROM prerequisite p
     WHERE p.course_id = v_course
       AND NOT EXISTS (SELECT 1
                         FROM enrollment e
                         JOIN course_offering o2 ON o2.offering_id = e.offering_id
                        WHERE e.student_id = p_student
                          AND o2.course_id = p.prereq_course_id
                          AND e.total_score >= 60);
    IF v_missing > 0 THEN
        ROLLBACK; SET p_result = 'ERROR: Prerequisite not satisfied'; LEAVE proc;
    END IF;

    -- timetable clash with another section in the same semester
    SELECT COUNT(*) INTO v_clash
      FROM enrollment e JOIN course_offering o2 ON o2.offering_id = e.offering_id
     WHERE e.student_id = p_student AND o2.semester_id = v_sem
       AND o2.weekday = v_wd
       AND o2.start_period <= v_ep AND o2.end_period >= v_sp;
    IF v_clash > 0 THEN
        ROLLBACK; SET p_result = 'ERROR: Timetable clash'; LEAVE proc;
    END IF;

    INSERT INTO enrollment (student_id, offering_id) VALUES (p_student, p_offering);
    COMMIT;
    SET p_result = 'OK';
END$$

-- FIX 3 (tests C21-C23): the UNIQUE keys only compare start_period, so
--        periods 3-4 and 4-5 were accepted; room size was never checked
CREATE PROCEDURE check_offering(p_id INT UNSIGNED, p_sem INT, p_teacher CHAR(6),
                                   p_room INT, p_wd INT, p_sp INT, p_ep INT, p_max INT)
BEGIN
    IF p_max > (SELECT capacity FROM classroom WHERE room_id = p_room) THEN
        SIGNAL SQLSTATE '45006' SET MESSAGE_TEXT = 'Section exceeds the room capacity';
    END IF;
    -- an equal start_period is left to the UNIQUE keys
    IF EXISTS (SELECT 1 FROM course_offering
                WHERE semester_id = p_sem AND weekday = p_wd
                  AND (teacher_id = p_teacher OR room_id = p_room)
                  AND offering_id <> p_id
                  AND start_period <> p_sp
                  AND start_period <= p_ep AND end_period >= p_sp) THEN
        SIGNAL SQLSTATE '45007' SET MESSAGE_TEXT = 'Teacher or room has an overlapping section';
    END IF;
END$$

CREATE TRIGGER trg_offering_bi BEFORE INSERT ON course_offering
FOR EACH ROW
    CALL check_offering(0, NEW.semester_id, NEW.teacher_id, NEW.room_id, NEW.weekday,
                           NEW.start_period, NEW.end_period, NEW.max_capacity)$$

-- only when the schedule itself changes, not when enrolled_count changes
CREATE TRIGGER trg_offering_bu BEFORE UPDATE ON course_offering
FOR EACH ROW
BEGIN
    IF (NEW.semester_id, NEW.teacher_id, NEW.room_id, NEW.weekday,
        NEW.start_period, NEW.end_period, NEW.max_capacity)
       <> (OLD.semester_id, OLD.teacher_id, OLD.room_id, OLD.weekday,
           OLD.start_period, OLD.end_period, OLD.max_capacity) THEN
        CALL check_offering(OLD.offering_id, NEW.semester_id, NEW.teacher_id, NEW.room_id,
                               NEW.weekday, NEW.start_period, NEW.end_period, NEW.max_capacity);
    END IF;
END$$

-- FIX 4 (test C24): follow the prerequisite chain and refuse a circle
CREATE TRIGGER trg_prerequisite_bi BEFORE INSERT ON prerequisite
FOR EACH ROW
BEGIN
    IF NEW.course_id <> NEW.prereq_course_id AND EXISTS (
        WITH RECURSIVE chain (cid) AS (
            SELECT prereq_course_id FROM prerequisite WHERE course_id = NEW.prereq_course_id
            UNION
            SELECT p.prereq_course_id FROM prerequisite p JOIN chain c ON p.course_id = c.cid)
        SELECT 1 FROM chain WHERE cid = NEW.course_id) THEN
        SIGNAL SQLSTATE '45008' SET MESSAGE_TEXT = 'Circular prerequisite';
    END IF;
END$$
DELIMITER ;

-- DROP PROCEDURE also removed its EXECUTE grant: give it back
GRANT EXECUTE ON PROCEDURE university_db.sp_enroll_student TO 'role_registrar';

-- FIX 5 (test I05): registrar edits the schedule, never enrolled_count
REVOKE IF EXISTS INSERT, UPDATE ON university_db.course_offering FROM 'role_registrar';
GRANT INSERT (course_id, semester_id, teacher_id, room_id, weekday, start_period, end_period, max_capacity),
      UPDATE (course_id, semester_id, teacher_id, room_id, weekday, start_period, end_period, max_capacity)
   ON university_db.course_offering TO 'role_registrar';

-- FIX 6 (test I06): analyst gets GPA per major instead of per student
CREATE OR REPLACE VIEW v_major_gpa AS
SELECT m.major_id, m.major_name, COUNT(*) AS students,
       ROUND(AVG(g.gpa), 2) AS avg_gpa, MIN(g.gpa) AS min_gpa, MAX(g.gpa) AS max_gpa
  FROM student_gpa_summary g JOIN major m ON m.major_id = g.major_id
 GROUP BY m.major_id, m.major_name;
REVOKE IF EXISTS SELECT ON university_db.student_gpa_summary FROM 'role_analyst';
GRANT  SELECT ON university_db.v_major_gpa TO 'role_analyst';
