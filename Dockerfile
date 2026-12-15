FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# 1. تثبيت SSH وشهادات HTTPS (ضرورية جداً لعمل Tailscale عند حظر UDP)
RUN apt-get update && apt-get install -y --no-install-recommends \
    openssh-server ca-certificates curl wget nano git python3 tmux htop \
    && update-ca-certificates \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# 2. تثبيت Tailscale
RUN curl -fsSL https://pkgs.tailscale.com/stable/tailscale_latest_amd64.tgz -o /tmp/ts.tgz \
    && tar -xzf /tmp/ts.tgz -C /tmp \
    && cp /tmp/tailscale_*_amd64/tailscale /usr/local/bin/ \
    && cp /tmp/tailscale_*_amd64/tailscaled /usr/local/bin/ \
    && rm -rf /tmp/ts.tgz /tmp/tailscale_*

# 3. إعداد SSH و SFTP على بورت 2222
RUN mkdir -p /run/sshd \
    && ssh-keygen -A \
    && printf "Port 2222\nPermitRootLogin yes\nPasswordAuthentication yes\nKbdInteractiveAuthentication no\nUsePAM no\nSubsystem sftp internal-sftp\n" > /etc/ssh/sshd_config

# 4. إنشاء سكربت التشغيل مع Keep-Alive و Tailscale (وضع HTTPS/DERP)
RUN cat << 'EOF' > /start.sh
#!/bin/bash

# تعيين كلمة مرور root
echo "root:${SSH_PASSWORD:-123456}" | chpasswd

# تشغيل SSH و SFTP
mkdir -p /run/sshd
/usr/sbin/sshd

# تشغيل Tailscale بوضع userspace (يعمل تلقائياً عبر HTTPS عند حظر UDP)
mkdir -p /tmp/tailscale
(
  while true; do
    tailscaled \
      --tun=userspace-networking \
      --state=/tmp/tailscale/tailscaled.state \
      --socket=/tmp/tailscale/tailscaled.sock &
    TS_PID=$!
    sleep 3
    if [ -n "$TAILSCALE_AUTHKEY" ]; then
      tailscale --socket=/tmp/tailscale/tailscaled.sock up \
        --authkey="$TAILSCALE_AUTHKEY" \
        --hostname="blitz-vps" \
        --accept-dns=false || true
    else
      echo ">>> ERROR: TAILSCALE_AUTHKEY is missing!"
    fi
    wait $TS_PID
    sleep 5
  done
) &

# حلقة Keep-Alive داخلية (إذا أضفت رابط تطبيقك في متغير APP_URL)
if [ -n "$APP_URL" ]; then
  (
    while true; do
      sleep 240
      curl -fsS "$APP_URL" > /dev/null 2>&1 || true
    done
  ) &
fi

# سيرفر ويب يقرأ بورت المنصة تلقائياً للرد على Blitz Cloud و UptimeRobot
exec python3 -c '
import os
from http.server import BaseHTTPRequestHandler, HTTPServer

port = int(os.environ.get("PORT", 8080))

class H(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(b"OK")
    def do_HEAD(self):
        self.send_response(200)
        self.end_headers()
    def log_message(self, *args):
        pass

print(f">>> Keep-Alive server listening on port {port}", flush=True)
HTTPServer(("0.0.0.0", port), H).serve_forever()
'
EOF

RUN chmod +x /start.sh

EXPOSE 8080

CMD ["/start.sh"]
