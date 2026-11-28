SET NAMES utf8mb4;
USE faaps;

-- Default current semester and active AI configuration
INSERT INTO semesters (id, code, name, start_date, end_date, is_current)
SELECT UUID(), 'FA2026', 'Fall 2026', '2026-09-01', '2026-12-25', TRUE
WHERE NOT EXISTS (SELECT 1 FROM semesters WHERE is_current = TRUE OR code = 'FA2026');

INSERT INTO ai_configurations (id, name, provider, model_name, purpose, temperature, max_tokens, system_prompt, is_active)
SELECT UUID(), 'Default Academic Advisor', 'GEMINI', 'gemini-3-flash-preview', 'CHAT', 0.70, 2048,
       'You are an academic advisor assistant for FPT University students.', TRUE
WHERE NOT EXISTS (SELECT 1 FROM ai_configurations WHERE is_active = TRUE);

START TRANSACTION;

-- Password hash for the seeded Admin account.
-- The installer replaces this hash with one for the generated FAAPS_ADMIN_PASSWORD.
-- Default value below is the BCrypt hash of "Admin@123".
SET @pwd_hash = '$2a$10$IhY3G.nYBGFFUHCSg4n6jeehylHRuxFJk9a5bFpE5VvChXT0paE7q';

-- 1. Single ADMIN account: admin@fpt.edu.vn (also accepts alias "admin")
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

-- No demo advisor, student or assignment is seeded. Advisors and students are
-- created through the app, and the Admin imports the real course catalogue.

-- 2. Keep the Admin on the seeded password and a verified email
UPDATE users
SET password_hash = @pwd_hash,
    auth_provider = 'LOCAL',
    status = 'ACTIVE',
    email_verified_at = COALESCE(email_verified_at, CURRENT_TIMESTAMP)
WHERE email = 'admin@fpt.edu.vn';

COMMIT;
