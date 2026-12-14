FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TERM=xterm

RUN apt-get update && apt-get install -y \
    openssh-server \
    openssh-client \
    curl \
    ca-certificates \
    python3 \
    nano \
    git \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /var/run/sshd /root/.ssh && \
    echo 'root:123456' | chpasswd && \
    sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin yes/' /etc/ssh/sshd_config

RUN cat << 'EOF' > /start.sh
#!/bin/bash
export TERM=xterm

echo ">>> [1] Server started at $(date)"
service ssh start

TUNNEL_PID=""
SSH_CMD=""

start_tunnel() {
    rm -f /tmp/pinggy.log
    ssh -o StrictHostKeyChecking=no -o ServerAliveInterval=30 -p 443 -R0:localhost:22 tcp@a.pinggy.io > /tmp/pinggy.log 2>&1 &
    TUNNEL_PID=$!
    sleep 5

    RAW_URL=$(grep -oE 'tcp://[^:]+:[0-9]+' /tmp/pinggy.log | head -n 1)
    if [ -n "$RAW_URL" ]; then
        HOST=$(echo "$RAW_URL" | sed -E 's|tcp://([^:]+):([0-9]+)|\1|')
        PORT=$(echo "$RAW_URL" | sed -E 's|tcp://([^:]+):([0-9]+)|\2|')
        SSH_CMD="ssh -p ${PORT} root@${HOST}"
        echo "=========================================="
        echo "SSH COMMAND: $SSH_CMD"
        echo "PASSWORD:    123456"
        echo "=========================================="

        if [ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ]; then
            curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
                -d chat_id="${CHAT_ID}" \
                -d text="رابط الـ SSH الجديد: ${SSH_CMD} | الباسورد: 123456" > /dev/null
        fi
    else
        echo ">>> Waiting for Pinggy tunnel URL..."
        cat /tmp/pinggy.log
    fi
}

echo ">>> [2] Starting Pinggy TCP SSH Tunnel..."
start_tunnel

COUNT=0
while true; do
    # إذا انتهت مهلة الـ 60 دقيقة الخاصة بـ Pinggy، يعيد فتح النفق تلقائياً
    if [ -z "$TUNNEL_PID" ] || ! kill -0 "$TUNNEL_PID" 2>/dev/null; then
        echo ">>> Tunnel expired or disconnected, reconnecting..."
        start_tunnel
    fi

    curl -s https://httpbin.org/get > /dev/null
    COUNT=$((COUNT + 1))
    echo "[$(date)] Keep-Alive #$COUNT | $SSH_CMD"

    if [ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ] && [ $((COUNT % 15)) -eq 1 ]; then
        curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
            -d chat_id="${CHAT_ID}" \
            -d text="السيرفر بعده شغال (#${COUNT}) - ${SSH_CMD}" > /dev/null
    fi

    sleep 120
done
EOF

RUN chmod +x /start.sh

CMD ["/start.sh"]
