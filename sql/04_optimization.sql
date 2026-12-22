-- =====================================================================
-- 04_optimization.sql : PERFORMANCE tuning (applied after data load)
-- Each object below is justified by a measured benchmark (see report)
-- =====================================================================
USE university_db;

-- 1. Search students by name (LIKE 'Wang%' / equality)
CREATE INDEX idx_student_name ON student (student_name);

-- 2. Filter / rank by final score (failing lists, score bands)
CREATE INDEX idx_enrollment_total ON enrollment (total_score);

-- 3. Section statistics: covering index (offering_id, total_score) answers
--    COUNT/AVG/MIN/MAX per section without touching table rows.
--    It also serves the FK on offering_id, so the implicit FK index is
--    redundant and MySQL removes it.
CREATE INDEX idx_enrollment_offering_score ON enrollment (offering_id, total_score);

-- 4. Course history lookups: (course_id, semester_id) is already the
--    left prefix of uq_offering_section, so no extra index is needed.

-- 5. Pre-aggregated GPA table: the v_student_gpa view scans every
--    enrollment row; ranking queries read this summary instead.
CREATE TABLE student_gpa_summary (
    student_id      CHAR(10)      NOT NULL,
    major_id        CHAR(2)       NOT NULL,
    graded_courses  SMALLINT      NOT NULL,
    credits_earned  DECIMAL(6,1)  NOT NULL,
    gpa             DECIMAL(3,2)  NOT NULL,
    refreshed_at    DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_gpa_summary PRIMARY KEY (student_id),
    KEY idx_gpa_major_gpa (major_id, gpa)
) ENGINE=InnoDB COMMENT='Materialised GPA (refreshed by event)';

DELIMITER $$
CREATE PROCEDURE sp_refresh_gpa()
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    DELETE FROM student_gpa_summary;
    INSERT INTO student_gpa_summary (student_id, major_id, graded_courses, credits_earned, gpa)
    SELECT student_id, major_id, graded_courses, credits_earned, gpa FROM v_student_gpa;
    COMMIT;
END$$
DELIMITER ;

CREATE EVENT ev_refresh_gpa
    ON SCHEDULE EVERY 1 DAY STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 2 HOUR)
    DO CALL sp_refresh_gpa();

CALL sp_refresh_gpa();
ANALYZE TABLE department, major, student, teacher, course, prerequisite,
              semester, classroom, course_offering, enrollment, student_gpa_summary;
