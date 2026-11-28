SET NAMES utf8mb4;
USE faaps;

-- Default current semester and active AI configuration
INSERT INTO semesters (id, code, name, start_date, end_date, is_current)
SELECT UUID(), 'FA2026', 'Fall 2026', '2026-09-01', '2026-12-25', TRUE
WHERE NOT EXISTS (SELECT 1 FROM semesters WHERE is_current = TRUE OR code = 'FA2026');

INSERT INTO ai_configurations (id, name, provider, model_name, purpose, temperature, max_tokens, system_prompt, is_active)
SELECT UUID(), 'Default Academic Advisor', 'GEMINI', 'gemini-1.5-pro', 'CHAT', 0.70, 2048,
       'You are an academic advisor assistant for FPT University students.', TRUE
WHERE NOT EXISTS (SELECT 1 FROM ai_configurations WHERE is_active = TRUE);

START TRANSACTION;

-- Password hash for the seeded accounts.
-- The installer replaces this hash with one for the generated FAAPS_ADMIN_PASSWORD.
-- Default value below is the BCrypt hash of "Admin@123".
SET @pwd_hash = '$2a$10$IhY3G.nYBGFFUHCSg4n6jeehylHRuxFJk9a5bFpE5VvChXT0paE7q';

-- 1. Repair UTF-8 names from 02-local-seed.sql if MySQL entrypoint imported without utf8mb4
UPDATE users SET full_name = 'Nguyễn Thị Thu Hà', phone = '0901234501' WHERE email = 'hantt@fpt.edu.vn';
UPDATE users SET full_name = 'Phạm Quốc Bảo', phone = '0901234502' WHERE email = 'baopq@fpt.edu.vn';
UPDATE users SET full_name = 'Nguyễn Văn Lương', phone = '0912345601', date_of_birth = '2003-04-12' WHERE email = 'luongnvse173012@fpt.edu.vn';
UPDATE users SET full_name = 'Võ Thanh Lâm', phone = '0912345602', date_of_birth = '2003-08-25' WHERE email = 'lamvtse173026@fpt.edu.vn';
UPDATE users SET full_name = 'Trần Minh Khôi', phone = '0912345603', date_of_birth = '2003-11-03' WHERE email = 'khoitmia173041@fpt.edu.vn';
UPDATE users SET full_name = 'Lê Hoàng Anh', phone = '0912345604', date_of_birth = '2003-02-19' WHERE email = 'anhlhia173055@fpt.edu.vn';

-- 2. Single ADMIN account: admin@fpt.edu.vn (also accepts alias "admin")
SET @admin_role = (SELECT id FROM roles WHERE code = 'ADMIN' LIMIT 1);
SET @admin_id = (SELECT u.id FROM users u WHERE u.role_id = @admin_role LIMIT 1);

INSERT INTO users (id, role_id, email, password_hash, auth_provider, full_name, phone, status, email_verified_at)
SELECT UUID(), @admin_role, 'admin@fpt.edu.vn', @pwd_hash, 'LOCAL', 'Quản trị viên Hệ thống', '0900000001', 'ACTIVE', CURRENT_TIMESTAMP
FROM DUAL
WHERE @admin_id IS NULL;

SET @admin_id = (SELECT u.id FROM users u WHERE u.role_id = @admin_role LIMIT 1);

UPDATE users
SET email = 'admin@fpt.edu.vn',
    password_hash = @pwd_hash,
    auth_provider = 'LOCAL',
    full_name = 'Quản trị viên Hệ thống',
    phone = '0900000001',
    status = 'ACTIVE',
    email_verified_at = COALESCE(email_verified_at, CURRENT_TIMESTAMP),
    failed_login_attempts = 0,
    locked_until = NULL
WHERE id = @admin_id;

INSERT INTO admin_account (singleton_id, user_id)
VALUES (1, @admin_id)
ON DUPLICATE KEY UPDATE user_id = VALUES(user_id);

-- 3. Primary demo ADVISOR account: advisor@fpt.edu.vn
INSERT INTO users (id, role_id, email, password_hash, auth_provider, full_name, phone, status, email_verified_at)
SELECT UUID(), r.id, 'advisor@fpt.edu.vn', @pwd_hash, 'LOCAL', 'Trần Minh Tuấn', '0901234500', 'ACTIVE', CURRENT_TIMESTAMP
FROM roles r
WHERE r.code = 'ADVISOR'
  AND NOT EXISTS (SELECT 1 FROM users WHERE email = 'advisor@fpt.edu.vn');

-- The seed already gives ADV001 to hantt@fpt.edu.vn, so the demo advisor uses
-- a code of its own. A duplicate advisor_code aborts the whole init script.
INSERT INTO advisors (user_id, advisor_code, specialization, max_advisees, status, assignment_start_date)
SELECT u.id, 'ADV000', 'Software Engineering & Academic Advising', 40, 'ACTIVE', '2024-09-01'
FROM users u
WHERE u.email = 'advisor@fpt.edu.vn'
  AND NOT EXISTS (SELECT 1 FROM advisors a WHERE a.user_id = u.id)
  AND NOT EXISTS (SELECT 1 FROM advisors a WHERE a.advisor_code = 'ADV000');

-- Enrich existing seeded advisors
UPDATE advisors a
JOIN users u ON u.id = a.user_id
SET a.advisor_code = COALESCE(a.advisor_code, 'ADV002'),
    a.specialization = COALESCE(a.specialization, 'Software Engineering'),
    a.assignment_start_date = COALESCE(a.assignment_start_date, '2024-09-01')
WHERE u.email = 'hantt@fpt.edu.vn';

UPDATE advisors a
JOIN users u ON u.id = a.user_id
SET a.advisor_code = COALESCE(a.advisor_code, 'ADV003'),
    a.specialization = COALESCE(a.specialization, 'Information Assurance & Cybersecurity'),
    a.assignment_start_date = COALESCE(a.assignment_start_date, '2024-09-01')
WHERE u.email = 'baopq@fpt.edu.vn';

-- 4. Primary demo STUDENT account: student@fpt.edu.vn
INSERT INTO users (id, role_id, email, password_hash, auth_provider, full_name, phone, date_of_birth, status, email_verified_at)
SELECT UUID(), r.id, 'student@fpt.edu.vn', @pwd_hash, 'LOCAL', 'Nguyễn Minh Quân', '0912345600', '2004-05-15', 'ACTIVE', CURRENT_TIMESTAMP
FROM roles r
WHERE r.code = 'STUDENT'
  AND NOT EXISTS (SELECT 1 FROM users WHERE email = 'student@fpt.edu.vn');

INSERT INTO students (user_id, student_code, major_id, curriculum_version_id, enrollment_semester_id, current_semester, current_gpa, total_credits_earned, academic_status)
SELECT u.id, 'SE180001', m.id, cv.id, sem.id, 5, 8.20, 72, 'ACTIVE'
FROM users u
JOIN majors m ON m.code = 'SE'
JOIN curriculum_versions cv ON cv.major_id = m.id AND cv.version = 'K17'
JOIN semesters sem ON sem.code = 'FA2022'
WHERE u.email = 'student@fpt.edu.vn'
  AND NOT EXISTS (SELECT 1 FROM students s WHERE s.user_id = u.id);

-- Assign student@fpt.edu.vn to advisor@fpt.edu.vn
INSERT INTO student_advisor_assignments (id, student_id, advisor_id, group_name, assigned_date, assigned_by_user_id, is_primary, status, notes)
SELECT UUID(), stu.id, adv.id, 'K17 - SE', '2026-09-01', @admin_id, TRUE, 'ACTIVE', 'Local dev demo assignment'
FROM users stu
JOIN users adv ON adv.email = 'advisor@fpt.edu.vn'
WHERE stu.email = 'student@fpt.edu.vn'
  AND NOT EXISTS (
    SELECT 1 FROM student_advisor_assignments a
    WHERE a.student_id = stu.id AND a.status = 'ACTIVE'
  );

-- 5. Ensure ALL seeded local users have password "Admin@123" and verified email
UPDATE users
SET password_hash = @pwd_hash,
    auth_provider = 'LOCAL',
    status = 'ACTIVE',
    email_verified_at = COALESCE(email_verified_at, CURRENT_TIMESTAMP)
WHERE email IN (
  'advisor@fpt.edu.vn',
  'hantt@fpt.edu.vn',
  'baopq@fpt.edu.vn',
  'student@fpt.edu.vn',
  'luongnvse173012@fpt.edu.vn',
  'lamvtse173026@fpt.edu.vn',
  'khoitmia173041@fpt.edu.vn',
  'anhlhia173055@fpt.edu.vn'
);

COMMIT;
