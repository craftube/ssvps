FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV PYTHONUNBUFFERED=1
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

# 1. تثبيت Dropbear (SSH) مع دعم SFTP والأدوات الأساسية + متطلبات إضافة مستودع Python 3.11
RUN apt-get update && apt-get install -y --no-install-recommends \
    dropbear-bin openssh-sftp-server ca-certificates curl wget gnupg \
    software-properties-common nano git tmux screen htop procps tzdata \
    && update-ca-certificates \
    && ([ -e /usr/lib/sftp-server ] || ln -s /usr/lib/openssh/sftp-server /usr/lib/sftp-server) \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# 2. تثبيت Python 3.11 + pip (بدون المساس بـ python3 الافتراضي 3.10 الخاص بأوبنتو)
RUN add-apt-repository -y ppa:deadsnakes/ppa \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
      python3.11 python3.11-venv python3.11-dev \
    && curl -fsSL https://bootstrap.pypa.io/get-pip.py | python3.11 \
    && python3.11 -m pip install --no-cache-dir telethon requests \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# 3. تثبيت Tailscale
RUN curl -fsSL https://pkgs.tailscale.com/stable/tailscale_latest_amd64.tgz -o /tmp/ts.tgz \
    && tar -xzf /tmp/ts.tgz -C /tmp \
    && cp /tmp/tailscale_*_amd64/tailscale /usr/local/bin/ \
    && cp /tmp/tailscale_*_amd64/tailscaled /usr/local/bin/ \
    && rm -rf /tmp/ts.tgz /tmp/tailscale_*

# 4. توليد مفاتيح التشفير لخادم Dropbear مسبقاً
RUN mkdir -p /etc/dropbear \
    && dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key \
    && dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key

# 5. إنشاء سيرفر Keep-Alive مستقل يدعم الطلبات المتزامنة
RUN cat << 'EOF' > /keepalive.py
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

port = int(os.environ.get("PORT", 8080))

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(b"OK")

    def do_HEAD(self):
        self.send_response(200)
        self.end_headers()

    def log_message(self, format, *args):
        pass

print(f">>> Keep-Alive server listening on port {port}", flush=True)
ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
EOF

# 6. إنشاء سكربت التشغيل الرئيسي
RUN cat << 'EOF' > /start.sh
#!/bin/bash

echo ">>> Starting Dock VPS (Ubuntu 22.04)..."

# تعيين كلمة مرور root
echo "root:${SSH_PASSWORD:-123456}" | chpasswd

# تشغيل Dropbear (SSH + SFTP على بورت 2222) مع طباعة السجلات للـ Logs
dropbear -F -E -p 2222 \
  -r /etc/dropbear/dropbear_ed25519_host_key \
  -r /etc/dropbear/dropbear_rsa_host_key &
echo ">>> Dropbear SSH + SFTP started on port 2222"

# تشغيل Tailscale بالخلفية (وضع HTTPS/DERP)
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
        --hostname="${TS_HOSTNAME:-dock-vps}" \
        --accept-dns=false || true
      TS_IP=$(tailscale --socket=/tmp/tailscale/tailscaled.sock ip -4 2>/dev/null)
      echo ">>> Tailscale IP: ${TS_IP:-pending}"
    else
      echo ">>> ERROR: TAILSCALE_AUTHKEY is missing!"
    fi
    wait $TS_PID
    sleep 5
  done
) &

# حلقة Keep-Alive داخلية (تشتغل تلقائياً إذا ضفت متغير APP_URL)
if [ -n "$APP_URL" ]; then
  (
    while true; do
      sleep 240
      curl -fsS "$APP_URL" > /dev/null 2>&1 || true
    done
  ) &
  echo ">>> Internal Keep-Alive active for $APP_URL"
fi

# تشغيل سيرفر الويب بالواجهة الأمامية
exec python3.11 -u /keepalive.py
EOF

RUN chmod +x /start.sh

EXPOSE 8080

CMD ["/start.sh"]
