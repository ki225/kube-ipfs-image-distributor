const express = require('express');
const os = require('os');

const app = express();
const PORT = process.env.PORT || 3000;

// 健康檢查端點
app.get('/health', (req, res) => {
  res.json({ 
    status: 'healthy',
    timestamp: new Date().toISOString(),
    hostname: os.hostname()
  });
});

// 主頁
app.get('/', (req, res) => {
  const html = `
    <!DOCTYPE html>
    <html>
    <head>
      <title>IPFS Test App</title>
      <style>
        body {
          font-family: Arial, sans-serif;
          max-width: 800px;
          margin: 50px auto;
          padding: 20px;
          background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
        }
        .container {
          background: white;
          padding: 30px;
          border-radius: 10px;
          box-shadow: 0 4px 6px rgba(0,0,0,0.1);
        }
        h1 { color: #333; }
        .info { 
          background: #f5f5f5;
          padding: 15px;
          border-radius: 5px;
          margin: 10px 0;
        }
        .info strong { color: #667eea; }
        .status {
          display: inline-block;
          padding: 5px 10px;
          background: #4CAF50;
          color: white;
          border-radius: 3px;
          font-weight: bold;
        }
      </style>
    </head>
    <body>
      <div class="container">
        <h1>[START] Node.js App from IPFS</h1>
        <p><span class="status">RUNNING</span></p>
        
        <div class="info">
          <p><strong>Hostname:</strong> ${os.hostname()}</p>
          <p><strong>Platform:</strong> ${os.platform()}</p>
          <p><strong>Architecture:</strong> ${os.arch()}</p>
          <p><strong>Node Version:</strong> ${process.version}</p>
          <p><strong>Uptime:</strong> ${Math.floor(process.uptime())} seconds</p>
          <p><strong>Memory Usage:</strong> ${Math.round(process.memoryUsage().heapUsed / 1024 / 1024)} MB</p>
        </div>

        <h2>[STATS] System Info</h2>
        <div class="info">
          <p><strong>CPU Cores:</strong> ${os.cpus().length}</p>
          <p><strong>Total Memory:</strong> ${Math.round(os.totalmem() / 1024 / 1024 / 1024)} GB</p>
          <p><strong>Free Memory:</strong> ${Math.round(os.freemem() / 1024 / 1024 / 1024)} GB</p>
        </div>

        <h2>[API] API Endpoints</h2>
        <div class="info">
          <p><strong>GET /</strong> - This page</p>
          <p><strong>GET /health</strong> - Health check (JSON)</p>
          <p><strong>GET /info</strong> - System information (JSON)</p>
        </div>

        <p style="margin-top: 30px; text-align: center; color: #666;">
          Distributed via IPFS | Built for Kubernetes
        </p>
      </div>
    </body>
    </html>
  `;
  
  res.send(html);
});

// 系統資訊端點
app.get('/info', (req, res) => {
  res.json({
    hostname: os.hostname(),
    platform: os.platform(),
    arch: os.arch(),
    nodeVersion: process.version,
    uptime: process.uptime(),
    memory: {
      total: os.totalmem(),
      free: os.freemem(),
      used: process.memoryUsage()
    },
    cpus: os.cpus().length,
    loadAvg: os.loadavg()
  });
});

// 啟動伺服器
app.listen(PORT, '0.0.0.0', () => {
  console.log(`[INFO] Server listening on port ${PORT}`);
  console.log(`[INFO] Hostname: ${os.hostname()}`);
  console.log(`[INFO] Node version: ${process.version}`);
  console.log(`[INFO] Environment: ${process.env.NODE_ENV || 'development'}`);
  console.log(`[OK] Application started successfully!`);
});

// 優雅關閉
process.on('SIGTERM', () => {
  console.log('[INFO] SIGTERM received, shutting down gracefully...');
  process.exit(0);
});

process.on('SIGINT', () => {
  console.log('[INFO] SIGINT received, shutting down gracefully...');
  process.exit(0);
});
