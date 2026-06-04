// hello-server.js
// A tiny zero-dependency web service to verify Node + PM2 + boot-persistence.
// No npm install required: uses only Node's built-in 'http' and 'os' modules.
//
// Run directly:      node hello-server.js
// Run under PM2:     pm2 start hello-server.js --name hello
// Then open:         http://localhost:3000   (or http://<mac-ip>:3000 from another device)

const http = require("http");
const os = require("os");

const PORT = process.env.PORT || 3000;

const server = http.createServer((req, res) => {
  // Health-check endpoint returns plain "ok" for uptime monitors.
  if (req.url === "/health") {
    res.writeHead(200, { "Content-Type": "text/plain" });
    res.end("ok\n");
    return;
  }

  const payload = {
    message: "Hello from your Mac Mini server! 🎉",
    hostname: os.hostname(),
    node: process.version,
    pid: process.pid,
    uptimeSeconds: Math.round(process.uptime()),
    loadAverage: os.loadavg().map((n) => Number(n.toFixed(2))),
    time: new Date().toISOString(),
  };

  res.writeHead(200, { "Content-Type": "application/json" });
  res.end(JSON.stringify(payload, null, 2) + "\n");
});

server.listen(PORT, () => {
  console.log(`hello-server listening on http://0.0.0.0:${PORT} (pid ${process.pid})`);
});

// Log clean shutdowns so PM2 restart/stop events are visible in `pm2 logs`.
process.on("SIGINT", () => { console.log("SIGINT received, shutting down"); process.exit(0); });
process.on("SIGTERM", () => { console.log("SIGTERM received, shutting down"); process.exit(0); });
