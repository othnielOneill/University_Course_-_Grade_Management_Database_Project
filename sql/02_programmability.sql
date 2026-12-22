-- =====================================================================
-- 02_programmability.sql : function, triggers, stored procedures, views
-- =====================================================================
USE university_db;
DELIMITER $$

-- ---------------------------------------------------------------------
-- Score -> grade point (4.0 scale)
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_grade_point(p_score DECIMAL(4,1))
RETURNS DECIMAL(2,1) DETERMINISTIC NO SQL
RETURN CASE
         WHEN p_score IS NULL THEN NULL
         WHEN p_score >= 90 THEN 4.0
         WHEN p_score >= 85 THEN 3.7
         WHEN p_score >= 82 THEN 3.3
         WHEN p_score >= 78 THEN 3.0
         WHEN p_score >= 75 THEN 2.7
         WHEN p_score >= 72 THEN 2.3
         WHEN p_score >= 68 THEN 2.0
         WHEN p_score >= 64 THEN 1.5
         WHEN p_score >= 60 THEN 1.0
         ELSE 0.0
       END$$

-- ---------------------------------------------------------------------
-- TRIGGERS : business rules enforced inside the database
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_enrollment_bi BEFORE INSERT ON enrollment
FOR EACH ROW
BEGIN
    DECLARE v_open   TINYINT;
    DECLARE v_cnt    INT;
    DECLARE v_max    INT;
    DECLARE v_status VARCHAR(20);

    -- FOR UPDATE OF o : lock the section row so that two concurrent
    -- sessions cannot both take the last seat
    SELECT s.enrollment_open, o.enrolled_count, o.max_capacity
      INTO v_open, v_cnt, v_max
      FROM course_offering o
      JOIN semester s ON s.semester_id = o.semester_id
     WHERE o.offering_id = NEW.offering_id
       FOR UPDATE OF o;

    IF v_open IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unknown course section';
    END IF;
    IF v_open = 0 THEN
        SIGNAL SQLSTATE '45001' SET MESSAGE_TEXT = 'Enrollment is closed for this semester';
    END IF;
    IF v_cnt >= v_max THEN
        SIGNAL SQLSTATE '45002' SET MESSAGE_TEXT = 'Course section is full';
    END IF;

    SELECT status INTO v_status FROM student WHERE student_id = NEW.student_id;
    IF v_status IS NOT NULL AND v_status <> 'active' THEN
        SIGNAL SQLSTATE '45003' SET MESSAGE_TEXT = 'Only active students may enroll';
    END IF;
END$$

CREATE TRIGGER trg_enrollment_ai AFTER INSERT ON enrollment
FOR EACH ROW
BEGIN
    UPDATE course_offering
       SET enrolled_count = enrolled_count + 1
     WHERE offering_id = NEW.offering_id;
END$$

CREATE TRIGGER trg_enrollment_bu BEFORE UPDATE ON enrollment
FOR EACH ROW
BEGIN
    IF NEW.student_id <> OLD.student_id OR NEW.offering_id <> OLD.offering_id THEN
        SIGNAL SQLSTATE '45004'
           SET MESSAGE_TEXT = 'An enrollment cannot be moved; drop and re-enroll instead';
    END IF;
END$$

CREATE TRIGGER trg_enrollment_au AFTER UPDATE ON enrollment
FOR EACH ROW
BEGIN
    IF NOT (OLD.usual_score <=> NEW.usual_score AND OLD.exam_score <=> NEW.exam_score) THEN
        INSERT INTO grade_audit (student_id, offering_id, old_usual, old_exam,
                                 new_usual, new_exam, changed_by)
        VALUES (OLD.student_id, OLD.offering_id, OLD.usual_score, OLD.exam_score,
                NEW.usual_score, NEW.exam_score, USER());
    END IF;
END$$

CREATE TRIGGER trg_enrollment_bd BEFORE DELETE ON enrollment
FOR EACH ROW
BEGIN
    IF OLD.total_score IS NOT NULL THEN
        SIGNAL SQLSTATE '45005' SET MESSAGE_TEXT = 'A graded enrollment cannot be deleted';
    END IF;
END$$

CREATE TRIGGER trg_enrollment_ad AFTER DELETE ON enrollment
FOR EACH ROW
BEGIN
    UPDATE course_offering
       SET enrolled_count = GREATEST(enrolled_count - 1, 0)
     WHERE offering_id = OLD.offering_id;
END$$

-- ---------------------------------------------------------------------
-- STORED PROCEDURES
-- ---------------------------------------------------------------------

-- Register a student in a section (registrar / internal use).
-- Checks: section exists, prerequisites passed, not already enrolled /
-- passed, no timetable clash; capacity + open window by trigger.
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
    DECLARE v_msg     TEXT DEFAULT '';

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        ROLLBACK;
        SET p_result = CONCAT('ERROR: ', v_msg);
    END;

    START TRANSACTION;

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

-- A student enrolls themself: the identity comes from the MySQL login name,
-- so a student can never act on behalf of somebody else.
CREATE PROCEDURE sp_enroll_self(IN p_offering INT UNSIGNED, OUT p_result VARCHAR(200))
SQL SECURITY DEFINER
BEGIN
    CALL sp_enroll_student(SUBSTRING_INDEX(USER(), '@', 1), p_offering, p_result);
END$$

CREATE PROCEDURE sp_drop_course(IN p_student CHAR(10), IN p_offering INT UNSIGNED,
                                OUT p_result VARCHAR(200))
SQL SECURITY DEFINER
proc: BEGIN
    DECLARE v_open TINYINT DEFAULT NULL;
    DECLARE v_msg  TEXT DEFAULT '';
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        ROLLBACK;
        SET p_result = CONCAT('ERROR: ', v_msg);
    END;

    START TRANSACTION;
    SELECT s.enrollment_open INTO v_open
      FROM course_offering o JOIN semester s ON s.semester_id = o.semester_id
     WHERE o.offering_id = p_offering FOR UPDATE OF o;
    IF v_open IS NULL OR v_open = 0 THEN
        ROLLBACK; SET p_result = 'ERROR: Semester closed or section unknown'; LEAVE proc;
    END IF;

    DELETE FROM enrollment WHERE student_id = p_student AND offering_id = p_offering;
    IF ROW_COUNT() = 0 THEN
        ROLLBACK; SET p_result = 'ERROR: No such enrollment'; LEAVE proc;
    END IF;
    COMMIT;
    SET p_result = 'OK';
END$$

CREATE PROCEDURE sp_drop_self(IN p_offering INT UNSIGNED, OUT p_result VARCHAR(200))
SQL SECURITY DEFINER
BEGIN
    CALL sp_drop_course(SUBSTRING_INDEX(USER(), '@', 1), p_offering, p_result);
END$$

-- A teacher records scores, but only for their own sections.
CREATE PROCEDURE sp_record_scores(IN p_offering INT UNSIGNED, IN p_student CHAR(10),
                                  IN p_usual DECIMAL(4,1), IN p_exam DECIMAL(4,1),
                                  OUT p_result VARCHAR(200))
SQL SECURITY DEFINER
proc: BEGIN
    DECLARE v_owner CHAR(6) DEFAULT NULL;
    DECLARE v_msg   TEXT DEFAULT '';
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
        ROLLBACK;
        SET p_result = CONCAT('ERROR: ', v_msg);
    END;

    SELECT teacher_id INTO v_owner FROM course_offering WHERE offering_id = p_offering;
    IF v_owner IS NULL OR v_owner <> SUBSTRING_INDEX(USER(), '@', 1) THEN
        SET p_result = 'ERROR: You may only grade your own sections'; LEAVE proc;
    END IF;

    START TRANSACTION;
    UPDATE enrollment SET usual_score = p_usual, exam_score = p_exam
     WHERE student_id = p_student AND offering_id = p_offering;
    IF ROW_COUNT() = 0 THEN
        ROLLBACK; SET p_result = 'ERROR: Student is not enrolled in this section (or no change)';
        LEAVE proc;
    END IF;
    COMMIT;
    SET p_result = 'OK';
END$$

DELIMITER ;

-- ---------------------------------------------------------------------
-- VIEWS
-- ---------------------------------------------------------------------
CREATE VIEW v_transcript AS
SELECT e.student_id, st.student_name,
       sm.academic_year, sm.term_no,
       c.course_id, c.course_name, c.credits,
       e.usual_score, e.exam_score, e.total_score,
       fn_grade_point(e.total_score) AS grade_point
  FROM enrollment e
  JOIN student st        ON st.student_id  = e.student_id
  JOIN course_offering o ON o.offering_id  = e.offering_id
  JOIN course c          ON c.course_id    = o.course_id
  JOIN semester sm       ON sm.semester_id = o.semester_id;

-- GPA = sum(grade_point * credits) / sum(credits) over graded courses
CREATE VIEW v_student_gpa AS
SELECT st.student_id, st.student_name, st.major_id,
       COUNT(e.total_score)                                         AS graded_courses,
       SUM(CASE WHEN e.total_score >= 60 THEN c.credits ELSE 0 END) AS credits_earned,
       ROUND(SUM(fn_grade_point(e.total_score) * c.credits) / SUM(c.credits), 2) AS gpa
  FROM student st
  JOIN enrollment e      ON e.student_id  = st.student_id AND e.total_score IS NOT NULL
  JOIN course_offering o ON o.offering_id = e.offering_id
  JOIN course c          ON c.course_id   = o.course_id
 GROUP BY st.student_id, st.student_name, st.major_id;

CREATE VIEW v_section_statistics AS
SELECT o.offering_id, sm.academic_year, sm.term_no, c.course_id, c.course_name,
       t.teacher_name, o.max_capacity, o.enrolled_count,
       COUNT(e.total_score)                                         AS graded,
       ROUND(AVG(e.total_score), 2)                                 AS avg_score,
       MAX(e.total_score)                                           AS max_score,
       MIN(e.total_score)                                           AS min_score,
       ROUND(100 * SUM(e.total_score >= 60) / NULLIF(COUNT(e.total_score), 0), 1) AS pass_rate_pct
  FROM course_offering o
  JOIN course c    ON c.course_id    = o.course_id
  JOIN semester sm ON sm.semester_id = o.semester_id
  JOIN teacher t   ON t.teacher_id   = o.teacher_id
  LEFT JOIN enrollment e ON e.offering_id = o.offering_id
 GROUP BY o.offering_id, sm.academic_year, sm.term_no, c.course_id, c.course_name,
          t.teacher_name, o.max_capacity, o.enrolled_count;

CREATE VIEW v_course_catalog AS
SELECT o.offering_id, sm.academic_year, sm.term_no, sm.enrollment_open,
       c.course_id, c.course_name, c.credits, d.dept_name,
       t.teacher_name, cr.building, cr.room_no,
       o.weekday, o.start_period, o.end_period,
       o.max_capacity - o.enrolled_count AS seats_left
  FROM course_offering o
  JOIN course c     ON c.course_id    = o.course_id
  JOIN department d ON d.dept_id      = c.dept_id
  JOIN semester sm  ON sm.semester_id = o.semester_id
  JOIN teacher t    ON t.teacher_id   = o.teacher_id
  JOIN classroom cr ON cr.room_id     = o.room_id;

-- --- identity-aware views (row-level security emulation) --------------
-- The MySQL login name equals student_id / teacher_id.
CREATE SQL SECURITY DEFINER VIEW v_my_grades AS
SELECT * FROM v_transcript
 WHERE student_id = SUBSTRING_INDEX(USER(), '@', 1);

CREATE SQL SECURITY DEFINER VIEW v_my_sections AS
SELECT s.* FROM v_section_statistics s
  JOIN course_offering o ON o.offering_id = s.offering_id
 WHERE o.teacher_id = SUBSTRING_INDEX(USER(), '@', 1);

CREATE SQL SECURITY DEFINER VIEW v_my_roster AS
SELECT e.offering_id, e.student_id, st.student_name,
       e.usual_score, e.exam_score, e.total_score
  FROM enrollment e
  JOIN student st        ON st.student_id = e.student_id
  JOIN course_offering o ON o.offering_id = e.offering_id
 WHERE o.teacher_id = SUBSTRING_INDEX(USER(), '@', 1);
