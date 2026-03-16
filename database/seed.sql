-- Seed script to create the System Bot user
-- This user must exist for chat logs using the default _botId to work.

INSERT INTO users (id, email, password_hash, name, phone, gender, address, profile_picture_url) 
VALUES (
    '00000000-0000-0000-0000-000000000000', 
    'bot@chatapp.com', 
    '$2a$10$UnAuthPlaceholderHash', -- Placeholder hash
    'Chat Bot', 
    '+0 000 000 000', 
    'System', 
    'Cloud Server',
    '/uploads/profiles/bot.png'
)
ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
