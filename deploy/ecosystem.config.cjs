// PM2 process file for the Hostinger VPS (non-Docker) path.
// Usage: pm2 start deploy/ecosystem.config.cjs && pm2 save
// Assumes the repo lives at /var/www/vidrohi-anand and `npm run build` has run
// there with the production .env in place.
module.exports = {
  apps: [
    {
      name: "vidrohi-anand",
      cwd: "/var/www/vidrohi-anand",
      script: "node_modules/next/dist/bin/next",
      args: "start -p 3000 -H 127.0.0.1",
      instances: 1,
      exec_mode: "fork",
      autorestart: true,
      max_memory_restart: "512M",
      env: {
        NODE_ENV: "production",
        // Next loads .env.production / .env from cwd automatically.
      },
    },
  ],
};
