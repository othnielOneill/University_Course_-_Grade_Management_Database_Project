-- =====================================================================
-- University Course & Grade Management Database  (MySQL 8.0, InnoDB)
-- 01_schema.sql : PHYSICAL DESIGN  - tables, keys, constraints
-- =====================================================================
SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;
DROP DATABASE IF EXISTS university_db;
CREATE DATABASE university_db
    DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE university_db;
SET FOREIGN_KEY_CHECKS = 1;

-- ---------------------------------------------------------------------
-- department : an academic school / department
-- ---------------------------------------------------------------------
CREATE TABLE department (
    dept_id          CHAR(4)      NOT NULL,
    dept_name        VARCHAR(80)  NOT NULL,
    office_location  VARCHAR(60)  NULL,
    phone            VARCHAR(20)  NULL,
    CONSTRAINT pk_department PRIMARY KEY (dept_id),
    CONSTRAINT uq_department_name UNIQUE (dept_name)
) ENGINE=InnoDB COMMENT='Academic schools / departments';

-- ---------------------------------------------------------------------
-- major : a degree programme run by one department
-- ---------------------------------------------------------------------
CREATE TABLE major (
    major_id        CHAR(2)      NOT NULL,
    major_name      VARCHAR(80)  NOT NULL,
    dept_id         CHAR(4)      NOT NULL,
    duration_years  TINYINT      NOT NULL DEFAULT 4,
    CONSTRAINT pk_major PRIMARY KEY (major_id),
    CONSTRAINT uq_major_name UNIQUE (dept_id, major_name),
    CONSTRAINT fk_major_dept FOREIGN KEY (dept_id)
        REFERENCES department (dept_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_major_years CHECK (duration_years BETWEEN 2 AND 6)
) ENGINE=InnoDB COMMENT='Degree programmes';

-- ---------------------------------------------------------------------
-- student
-- ---------------------------------------------------------------------
CREATE TABLE student (
    student_id    CHAR(10)      NOT NULL COMMENT 'YYYY + major_id(2) + seq(4)',
    student_name  VARCHAR(60)   NOT NULL,
    gender        ENUM('M','F') NOT NULL,
    birth_date    DATE          NOT NULL,
    email         VARCHAR(100)  NOT NULL,
    phone         VARCHAR(20)   NULL,
    major_id      CHAR(2)       NOT NULL,
    enroll_year   SMALLINT      NOT NULL,
    status        ENUM('active','suspended','graduated','withdrawn')
                                NOT NULL DEFAULT 'active',
    CONSTRAINT pk_student PRIMARY KEY (student_id),
    CONSTRAINT uq_student_email UNIQUE (email),
    CONSTRAINT fk_student_major FOREIGN KEY (major_id)
        REFERENCES major (major_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_student_year CHECK (enroll_year BETWEEN 2000 AND 2100),
    CONSTRAINT ck_student_id   CHECK (student_id REGEXP '^[0-9]{10}$')
) ENGINE=InnoDB COMMENT='Students';

-- ---------------------------------------------------------------------
-- teacher
-- ---------------------------------------------------------------------
CREATE TABLE teacher (
    teacher_id    CHAR(6)      NOT NULL COMMENT 'T + 5 digits',
    teacher_name  VARCHAR(60)  NOT NULL,
    title         ENUM('Teaching Assistant','Lecturer',
                       'Associate Professor','Professor') NOT NULL,
    email         VARCHAR(100) NOT NULL,
    dept_id       CHAR(4)      NOT NULL,
    hire_date     DATE         NOT NULL,
    CONSTRAINT pk_teacher PRIMARY KEY (teacher_id),
    CONSTRAINT uq_teacher_email UNIQUE (email),
    CONSTRAINT fk_teacher_dept FOREIGN KEY (dept_id)
        REFERENCES department (dept_id) ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB COMMENT='Teaching staff';

-- ---------------------------------------------------------------------
-- course : catalogue entry (what is taught, independent of semester)
-- ---------------------------------------------------------------------
CREATE TABLE course (
    course_id     CHAR(5)       NOT NULL COMMENT 'dept(2) + level(1) + seq(2)',
    course_name   VARCHAR(100)  NOT NULL,
    credits       DECIMAL(2,1)  NOT NULL,
    total_hours   SMALLINT      NOT NULL,
    course_level  TINYINT       NOT NULL COMMENT 'Recommended study year 1-4',
    course_type   ENUM('required','elective','general') NOT NULL,
    dept_id       CHAR(4)       NOT NULL,
    CONSTRAINT pk_course PRIMARY KEY (course_id),
    CONSTRAINT fk_course_dept FOREIGN KEY (dept_id)
        REFERENCES department (dept_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_course_credits CHECK (credits > 0 AND credits <= 10),
    CONSTRAINT ck_course_hours   CHECK (total_hours > 0),
    CONSTRAINT ck_course_level   CHECK (course_level BETWEEN 1 AND 4)
) ENGINE=InnoDB COMMENT='Course catalogue';

-- ---------------------------------------------------------------------
-- prerequisite : recursive M:N relationship on course
-- ---------------------------------------------------------------------
CREATE TABLE prerequisite (
    course_id         CHAR(5) NOT NULL,
    prereq_course_id  CHAR(5) NOT NULL,
    CONSTRAINT pk_prerequisite PRIMARY KEY (course_id, prereq_course_id),
    -- RESTRICT (not CASCADE): MySQL forbids a CHECK on a column that has a
    -- cascading referential action
    CONSTRAINT fk_prereq_course FOREIGN KEY (course_id)
        REFERENCES course (course_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT fk_prereq_prereq FOREIGN KEY (prereq_course_id)
        REFERENCES course (course_id) ON UPDATE RESTRICT ON DELETE RESTRICT,
    CONSTRAINT ck_prereq_self CHECK (course_id <> prereq_course_id)
) ENGINE=InnoDB COMMENT='Course prerequisites';

-- ---------------------------------------------------------------------
-- semester
-- ---------------------------------------------------------------------
CREATE TABLE semester (
    semester_id      TINYINT UNSIGNED NOT NULL AUTO_INCREMENT,
    academic_year    CHAR(9)      NOT NULL COMMENT 'e.g. 2024-2025',
    term_no          TINYINT      NOT NULL,
    start_date       DATE         NOT NULL,
    end_date         DATE         NOT NULL,
    enrollment_open  BOOLEAN      NOT NULL DEFAULT FALSE,
    CONSTRAINT pk_semester PRIMARY KEY (semester_id),
    CONSTRAINT uq_semester UNIQUE (academic_year, term_no),
    CONSTRAINT ck_semester_term  CHECK (term_no IN (1,2)),
    CONSTRAINT ck_semester_dates CHECK (end_date > start_date)
) ENGINE=InnoDB COMMENT='Academic terms';

-- ---------------------------------------------------------------------
-- classroom
-- ---------------------------------------------------------------------
CREATE TABLE classroom (
    room_id    SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    building   VARCHAR(40) NOT NULL,
    room_no    VARCHAR(10) NOT NULL,
    capacity   SMALLINT    NOT NULL,
    CONSTRAINT pk_classroom PRIMARY KEY (room_id),
    CONSTRAINT uq_classroom UNIQUE (building, room_no),
    CONSTRAINT ck_classroom_cap CHECK (capacity > 0)
) ENGINE=InnoDB COMMENT='Teaching rooms';

-- ---------------------------------------------------------------------
-- course_offering : a course delivered in a semester by a teacher
--                   in a room at a weekly time slot (a "section")
-- ---------------------------------------------------------------------
CREATE TABLE course_offering (
    offering_id     INT UNSIGNED      NOT NULL AUTO_INCREMENT,
    course_id       CHAR(5)           NOT NULL,
    semester_id     TINYINT UNSIGNED  NOT NULL,
    teacher_id      CHAR(6)           NOT NULL,
    room_id         SMALLINT UNSIGNED NOT NULL,
    weekday         TINYINT           NOT NULL COMMENT '1=Mon .. 7=Sun',
    start_period    TINYINT           NOT NULL,
    end_period      TINYINT           NOT NULL,
    max_capacity    SMALLINT          NOT NULL,
    enrolled_count  SMALLINT          NOT NULL DEFAULT 0,
    CONSTRAINT pk_offering PRIMARY KEY (offering_id),
    CONSTRAINT uq_offering_section UNIQUE (course_id, semester_id, teacher_id),
    -- a teacher / a room cannot be double-booked in the same time slot
    CONSTRAINT uq_offering_teacher_slot UNIQUE (semester_id, teacher_id, weekday, start_period),
    CONSTRAINT uq_offering_room_slot    UNIQUE (semester_id, room_id,    weekday, start_period),
    CONSTRAINT fk_offering_course FOREIGN KEY (course_id)
        REFERENCES course (course_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_offering_semester FOREIGN KEY (semester_id)
        REFERENCES semester (semester_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_offering_teacher FOREIGN KEY (teacher_id)
        REFERENCES teacher (teacher_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_offering_room FOREIGN KEY (room_id)
        REFERENCES classroom (room_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_offering_weekday CHECK (weekday BETWEEN 1 AND 7),
    CONSTRAINT ck_offering_period  CHECK (start_period BETWEEN 1 AND 12
                                          AND end_period BETWEEN start_period AND 12),
    CONSTRAINT ck_offering_cap     CHECK (max_capacity > 0
                                          AND enrolled_count BETWEEN 0 AND max_capacity)
) ENGINE=InnoDB COMMENT='Course sections per semester';

-- ---------------------------------------------------------------------
-- enrollment : M:N between student and course_offering, carries the grade
-- total_score is a STORED generated column: 40% usual + 60% exam
-- ---------------------------------------------------------------------
CREATE TABLE enrollment (
    student_id    CHAR(10)     NOT NULL,
    offering_id   INT UNSIGNED NOT NULL,
    enroll_time   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    usual_score   DECIMAL(4,1) NULL,
    exam_score    DECIMAL(4,1) NULL,
    total_score   DECIMAL(4,1) GENERATED ALWAYS AS (
                      IF(usual_score IS NULL OR exam_score IS NULL, NULL,
                         ROUND(usual_score * 0.4 + exam_score * 0.6, 1))
                  ) STORED,
    CONSTRAINT pk_enrollment PRIMARY KEY (student_id, offering_id),
    CONSTRAINT fk_enr_student FOREIGN KEY (student_id)
        REFERENCES student (student_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_enr_offering FOREIGN KEY (offering_id)
        REFERENCES course_offering (offering_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_enr_usual CHECK (usual_score IS NULL OR usual_score BETWEEN 0 AND 100),
    CONSTRAINT ck_enr_exam  CHECK (exam_score  IS NULL OR exam_score  BETWEEN 0 AND 100)
) ENGINE=InnoDB COMMENT='Student enrolments and scores';

-- ---------------------------------------------------------------------
-- grade_audit : who changed which score, when (filled by trigger)
-- ---------------------------------------------------------------------
CREATE TABLE grade_audit (
    audit_id     BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    student_id   CHAR(10)     NOT NULL,
    offering_id  INT UNSIGNED NOT NULL,
    old_usual    DECIMAL(4,1) NULL,
    old_exam     DECIMAL(4,1) NULL,
    new_usual    DECIMAL(4,1) NULL,
    new_exam     DECIMAL(4,1) NULL,
    changed_by   VARCHAR(100) NOT NULL,
    changed_at   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_grade_audit PRIMARY KEY (audit_id)
) ENGINE=InnoDB COMMENT='Audit trail of score changes (no FKs: audit rows must outlive data)';
