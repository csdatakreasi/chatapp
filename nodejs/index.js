const express = require('express');
const cors = require('cors');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const https = require('https');
const http = require('http');
const fs = require('fs');
const { Server } = require('socket.io');
const db = require('./db');
const multer = require('multer');
const path = require('path');
require('dotenv').config();

const app = express();

const httpsOptions = process.env.USE_HTTPS === 'true' ? {
  key: fs.readFileSync(process.env.SSL_KEY_PATH),
  cert: fs.readFileSync(process.env.SSL_CERT_PATH)
} : null;

const protocol = process.env.USE_HTTPS === 'true' ? 'https' : 'http';

// Ensure uploads directories exist
const uploadDir = 'uploads/profiles';
const messageUploadDir = 'uploads/messages';
[uploadDir, messageUploadDir].forEach(dir => {
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
});

// Multer setup for profiles
const profileStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, uploadDir);
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    cb(null, 'profile-' + uniqueSuffix + path.extname(file.originalname));
  }
});

// Multer setup for messages
const messageStorage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, messageUploadDir);
  },
  filename: (req, file, cb) => {
    const uniqueSuffix = Date.now() + '-' + Math.round(Math.random() * 1E9);
    cb(null, 'msg-' + uniqueSuffix + path.extname(file.originalname));
  }
});

const upload = multer({ storage: profileStorage });
const messageUpload = multer({ storage: messageStorage });

let server;
if (protocol === 'https') {
  server = https.createServer(httpsOptions, app);
} else {
  server = http.createServer(app);
}

const io = new Server(server, {
  cors: {
    origin: "*",
    methods: ["GET", "POST"]
  }
});

const PORT = process.env.PORT || 3000;

app.use(cors());
app.use(express.json());
app.use('/uploads', express.static('uploads')); 

// --- Authentication Middleware ---
const authenticateToken = (req, res, next) => {
  const authHeader = req.headers['authorization'];
  const token = authHeader && authHeader.split(' ')[1];

  if (!token) return res.status(401).json({ message: 'Access denied. No token provided.' });

  jwt.verify(token, process.env.JWT_SECRET, (err, user) => {
    if (err) return res.status(403).json({ message: 'Invalid or expired token.' });
    req.user = user;
    next();
  });
};

// ... existing routes

// Upload Message Media
app.post('/api/messages/upload', authenticateToken, messageUpload.single('file'), async (req, res) => {
  if (!req.file) {
    return res.status(400).json({ message: 'No file uploaded.' });
  }
  const fileUrl = `/uploads/messages/${req.file.filename}`;
  res.json({ url: fileUrl });
});

// ... socket.io and other routes
const userSockets = new Map(); // Store user_id -> socket_id

io.on('connection', (socket) => {
  console.log('A user connected:', socket.id);

  socket.on('identify', (userId) => {
    userSockets.set(userId, socket.id);
    console.log(`User ${userId} identified with socket ${socket.id}`);
    // Broadcast that this user is online
    io.emit('user_status', { userId, status: 'online' });
  });

  socket.on('disconnect', () => {
    // Find and remove the user from map
    for (const [userId, socketId] of userSockets.entries()) {
      if (socketId === socket.id) {
        userSockets.delete(userId);
        console.log(`User ${userId} disconnected`);
        // Broadcast that this user is offline
        io.emit('user_status', { userId, status: 'offline' });
        break;
      }
    }
  });

  // --- WebRTC Signaling ---
  socket.on('call-user', (data) => {
    const receiverSocketId = userSockets.get(data.to);
    if (receiverSocketId) {
      console.log(`Forwarding call from ${data.from} to ${data.to}, isVideo: ${data.isVideo}`);
      io.to(receiverSocketId).emit('call-made', {
        offer: data.offer,
        from: data.from,
        callerName: data.callerName,
        isVideo: data.isVideo
      });
    }
  });

  socket.on('make-answer', (data) => {
    const callerSocketId = userSockets.get(data.to);
    if (callerSocketId) {
      console.log(`Forwarding answer from ${data.from} to ${data.to}`);
      io.to(callerSocketId).emit('answer-made', {
        answer: data.answer,
        from: data.from
      });
    }
  });

  socket.on('ice-candidate', (data) => {
    const otherSocketId = userSockets.get(data.to);
    if (otherSocketId) {
      io.to(otherSocketId).emit('ice-candidate', {
        candidate: data.candidate,
        from: data.from
      });
    }
  });

  socket.on('reject-call', (data) => {
    const callerSocketId = userSockets.get(data.to);
    if (callerSocketId) {
      io.to(callerSocketId).emit('call-rejected', {
        from: data.from
      });
    }
  });

  socket.on('typing', (data) => {
    const receiverSocketId = userSockets.get(data.to);
    if (receiverSocketId) {
      io.to(receiverSocketId).emit('user_typing', {
        from: data.from
      });
    }
  });

  socket.on('stop_typing', (data) => {
    const receiverSocketId = userSockets.get(data.to);
    if (receiverSocketId) {
      io.to(receiverSocketId).emit('user_stop_typing', {
        from: data.from
      });
    }
  });

  socket.on('end-call', (data) => {
    const otherSocketId = userSockets.get(data.to);
    if (otherSocketId) {
      io.to(otherSocketId).emit('call-ended', {
        from: data.from
      });
    }
  });
});

// --- Auth Routes ---

// Register
app.post('/api/auth/register', async (req, res) => {
  const { email, password, name, phone, dateOfBirth, gender, address } = req.body;

  try {
    // Check if user already exists
    const userExists = await db.query('SELECT * FROM users WHERE email = $1', [email]);
    if (userExists.rows.length > 0) {
      return res.status(400).json({ message: 'User with this email already exists.' });
    }

    // Hash password
    const salt = await bcrypt.genSalt(10);
    const passwordHash = await bcrypt.hash(password, salt);

    // Insert user
    const newUser = await db.query(
      'INSERT INTO users (email, password_hash, name, phone, date_of_birth, gender, address) VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id, email, name, phone, date_of_birth, gender, address, created_at',
      [email, passwordHash, name, phone, dateOfBirth, gender, address]
    );

    const user = newUser.rows[0];
    const token = jwt.sign({ id: user.id, email: user.email }, process.env.JWT_SECRET, { expiresIn: '24h' });

    res.status(201).json({ user, token });
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Server error during registration.' });
  }
});

// Login
app.post('/api/auth/login', async (req, res) => {
  const { email, password } = req.body;

  try {
    const result = await db.query('SELECT * FROM users WHERE email = $1', [email]);
    if (result.rows.length === 0) {
      return res.status(400).json({ message: 'Invalid email or password.' });
    }

    const user = result.rows[0];
    const validPassword = await bcrypt.compare(password, user.password_hash);
    if (!validPassword) {
      return res.status(400).json({ message: 'Invalid email or password.' });
    }

    const token = jwt.sign({ id: user.id, email: user.email }, process.env.JWT_SECRET, { expiresIn: '24h' });

    // Remove password_hash from user object
    delete user.password_hash;
    res.json({ user, token });
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Server error during login.' });
  }
});

// --- Message Routes ---

// Send Message
app.post('/api/messages', authenticateToken, async (req, res) => {
  const { receiver_id, text, type, media_url } = req.body;
  const sender_id = req.user.id;
  
  console.log(`Message received from ${sender_id} to ${receiver_id}: "${text}"`);

  try {
    const result = await db.query(
      'INSERT INTO messages (sender_id, receiver_id, text, type, media_url) VALUES ($1, $2, $3, $4, $5) RETURNING *',
      [sender_id, receiver_id, text, type || 'text', media_url]
    );
    const savedMessage = result.rows[0];

    // Emit to receiver if online
    const receiverSocketId = userSockets.get(receiver_id);
    if (receiverSocketId) {
      console.log(`Emitting message to receiver ${receiver_id} at socket ${receiverSocketId}`);
      io.to(receiverSocketId).emit('new_message', savedMessage);
    }

    res.status(201).json(savedMessage);

    // --- Bot Response Logic ---
    const BOT_ID = '00000000-0000-0000-0000-000000000000';
    if (receiver_id === BOT_ID) {
      setTimeout(async () => {
        try {
          const botResponses = [
            "Hello! I'm the Chat Bot. How can I help you today?",
            "That's interesting! Tell me more.",
            "I'm a simple bot, but I'm here to chat!",
            "Did you know Flutter is amazing for building apps?",
            "I'm currently running on a Node.js backend with PostgreSQL.",
            "Processing your message... Just kidding, I'm just a script!",
            "I'm always here if you need someone to talk to."
          ];
          const randomResponse = botResponses[Math.floor(Math.random() * botResponses.length)];
          
          const botResult = await db.query(
            'INSERT INTO messages (sender_id, receiver_id, text) VALUES ($1, $2, $3) RETURNING *',
            [BOT_ID, sender_id, randomResponse]
          );
          const botMessage = botResult.rows[0];

          // Emit to user if online
          const senderSocketId = userSockets.get(sender_id);
          if (senderSocketId) {
            io.to(senderSocketId).emit('new_message', botMessage);
          }
        } catch (err) {
          console.error('Error in bot response:', err);
        }
      }, 1000); // 1 second delay for realism
    }
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error sending message.' });
  }
});

// Get Chat History
app.get('/api/messages/:receiverId', authenticateToken, async (req, res) => {
  const sender_id = req.user.id;
  const receiver_id = req.params.receiverId;

  try {
    const messages = await db.query(
      'SELECT * FROM messages WHERE (sender_id = $1 AND receiver_id = $2) OR (sender_id = $2 AND receiver_id = $1) ORDER BY created_at ASC',
      [sender_id, receiver_id]
    );
    res.json(messages.rows);
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error fetching chat history.' });
  }
});

// Mark messages as read
app.post('/api/messages/read/:senderId', authenticateToken, async (req, res) => {
  const receiver_id = req.user.id;
  const sender_id = req.params.senderId;

  try {
    await db.query(
      'UPDATE messages SET is_read = TRUE WHERE sender_id = $1 AND receiver_id = $2 AND is_read = FALSE',
      [sender_id, receiver_id]
    );
    res.json({ success: true });
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error marking messages as read.' });
  }
});

// Delete Conversation
app.delete('/api/conversations/:otherUserId', authenticateToken, async (req, res) => {
  const user_id = req.user.id;
  const other_user_id = req.params.otherUserId;

  try {
    await db.query(
      'DELETE FROM messages WHERE (sender_id = $1 AND receiver_id = $2) OR (sender_id = $2 AND receiver_id = $1)',
      [user_id, other_user_id]
    );

    // Notify other user via socket
    const otherSocketId = userSockets.get(other_user_id);
    if (otherSocketId) {
      io.to(otherSocketId).emit('conversation-deleted', { from: user_id });
    }

    res.json({ success: true, message: 'Conversation deleted successfully.' });
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error deleting conversation.' });
  }
});

// Delete Single Message
app.delete('/api/messages/:messageId', authenticateToken, async (req, res) => {
  const message_id = req.params.messageId;
  const user_id = req.user.id;

  try {
    // Only allow deletion if the user is either the sender or receiver
    const result = await db.query(
      'DELETE FROM messages WHERE id = $1 AND (sender_id = $2 OR receiver_id = $2) RETURNING *',
      [message_id, user_id]
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ message: 'Message not found or access denied.' });
    }

    const deletedMessage = result.rows[0];
    const otherUserId = deletedMessage.sender_id === user_id ? deletedMessage.receiver_id : deletedMessage.sender_id;

    // Notify other user via socket
    const otherSocketId = userSockets.get(otherUserId);
    if (otherSocketId) {
      io.to(otherSocketId).emit('message-deleted', { messageId: message_id });
    }

    res.json({ success: true, message: 'Message deleted successfully.' });
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error deleting message.' });
  }
});

// --- User Routes ---

// Get all users (except current user) with last message and unread count
app.get('/api/users', authenticateToken, async (req, res) => {
  try {
    const current_user_id = req.user.id;
    const result = await db.query(
      `SELECT 
        u.id, u.name, u.email, u.phone, u.gender, u.created_at, u.profile_picture_url,
        (SELECT text FROM messages 
         WHERE (sender_id = u.id AND receiver_id = $1) 
            OR (sender_id = $1 AND receiver_id = u.id)
         ORDER BY created_at DESC LIMIT 1) as last_message,
        (SELECT created_at FROM messages 
         WHERE (sender_id = u.id AND receiver_id = $1) 
            OR (sender_id = $1 AND receiver_id = u.id)
         ORDER BY created_at DESC LIMIT 1) as last_message_time,
        (SELECT COUNT(*) FROM messages 
         WHERE sender_id = u.id AND receiver_id = $1 AND is_read = FALSE) as unread_count
      FROM users u 
      WHERE u.id != $1
      ORDER BY last_message_time DESC NULLS LAST, u.name ASC`,
      [current_user_id]
    );
    const users = result.rows.map(user => ({
      ...user,
      is_online: userSockets.has(user.id) || user.id === '00000000-0000-0000-0000-000000000000' // Bot is always online
    }));
    res.json(users);
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error fetching users.' });
  }
});

// Update Profile Picture
app.post('/api/users/profile-picture', authenticateToken, upload.single('image'), async (req, res) => {
  if (!req.file) {
    return res.status(400).json({ message: 'No file uploaded.' });
  }

  const userId = req.user.id;
  const profilePictureUrl = `/uploads/profiles/${req.file.filename}`;

  try {
    await db.query(
      'UPDATE users SET profile_picture_url = $1 WHERE id = $2',
      [profilePictureUrl, userId]
    );
    res.json({ profile_picture_url: profilePictureUrl });
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error updating profile picture.' });
  }
});

// Get Current User Profile
app.get('/api/users/profile', authenticateToken, async (req, res) => {
  try {
    const result = await db.query('SELECT id, email, name, phone, address, gender, date_of_birth, profile_picture_url, created_at FROM users WHERE id = $1', [req.user.id]);
    
    if (result.rows.length === 0) {
      return res.status(404).json({ message: 'User not found.' });
    }

    res.json(result.rows[0]);
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error fetching profile.' });
  }
});

// Update User Profile Info
app.put('/api/users/profile', authenticateToken, async (req, res) => {
  const { name, phone, address, gender, date_of_birth } = req.body;
  const userId = req.user.id;

  try {
    const result = await db.query(
      'UPDATE users SET name = COALESCE($1, name), phone = COALESCE($2, phone), address = COALESCE($3, address), gender = COALESCE($4, gender), date_of_birth = COALESCE($5, date_of_birth) WHERE id = $6 RETURNING id, email, name, phone, address, gender, date_of_birth, profile_picture_url, created_at',
      [name, phone, address, gender, date_of_birth, userId]
    );
    
    if (result.rows.length === 0) {
      return res.status(404).json({ message: 'User not found.' });
    }

    res.json(result.rows[0]);
  } catch (err) {
    console.error(err);
    res.status(500).json({ message: 'Error updating profile info.' });
  }
});

app.get('/', (req, res) => {
  res.send('Chat App API is running...');
});

server.listen(PORT, () => {
  console.log(`${protocol.toUpperCase()} Server running on port ${PORT}`);
});
