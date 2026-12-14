FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TERM=xterm

RUN apt-get update && apt-get install -y \
    curl \
    ca-certificates \
    python3 \
    nano \
    git \
    && curl -fsSL https://tailscale.com/install.sh | sh \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /var/lib/tailscale /var/run/tailscale

RUN cat << 'EOF' > /start.sh
#!/bin/bash

echo ">>> [1] Starting Tailscale (userspace mode)..."
tailscaled --tun=userspace-networking --state=/var/lib/tailscale/tailscaled.state --socket=/var/run/tailscale/tailscaled.sock &
sleep 3

if [ -n "$TAILSCALE_AUTHKEY" ]; then
    echo ">>> [2] Connecting to Tailscale SSH..."
    tailscale --socket=/var/run/tailscale/tailscaled.sock up \
        --authkey="${TAILSCALE_AUTHKEY}" \
        --hostname="railway-vps" \
        --ssh \
        --accept-dns=false

    sleep 3
    TS_IP=$(tailscale --socket=/var/run/tailscale/tailscaled.sock ip -4 | head -n 1)
    echo "=========================================="
    echo "PERMANENT SSH IP:   ssh root@${TS_IP}"
    echo "PERMANENT SSH HOST: ssh root@railway-vps"
    echo "=========================================="

    if [ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ]; then
        curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
            -d chat_id="${CHAT_ID}" \
            -d text="السيرفر اشتغل! عنوان SSH الدائمي: ssh root@${TS_IP} أو ssh root@railway-vps" > /dev/null
    fi
else
    echo ">>> ERROR: TAILSCALE_AUTHKEY is missing in Railway Variables!"
fi

COUNT=0
while true; do
    curl -s https://httpbin.org/get > /dev/null
    COUNT=$((COUNT + 1))
    echo "[$(date)] Keep-Alive #$COUNT | IP: ${TS_IP:-pending}"

    if [ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ] && [ $((COUNT % 15)) -eq 1 ]; then
        curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
            -d chat_id="${CHAT_ID}" \
            -d text="السيرفر بعده شغال (#${COUNT}) - IP: ${TS_IP}" > /dev/null
    fi

    sleep 120
done
EOF

RUN chmod +x /start.sh

CMD ["/start.sh"]
