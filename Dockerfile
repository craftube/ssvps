FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TERM=xterm

RUN apt-get update && apt-get install -y \
    tmate \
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
    sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin yes/' /etc/ssh/sshd_config && \
    ssh-keygen -t ed25519 -N "" -f /root/.ssh/id_ed25519

RUN cat << 'EOF' > /start.sh
#!/bin/bash
export TERM=xterm

echo ">>> [1] Server started at $(date)"
service ssh start

echo ">>> [2] Starting tmate..."
tmate -S /tmp/tmate.sock new-session -d
timeout 15 tmate -S /tmp/tmate.sock wait tmate-ready
SSH_URL=$(tmate -S /tmp/tmate.sock display -p '#{tmate_ssh}' 2>/dev/null)

if [ -n "$SSH_URL" ]; then
    echo "=========================================="
    echo "SSH LINK: $SSH_URL"
    echo "=========================================="
else
    echo ">>> tmate delayed, starting Pinggy SSH (Password: 123456)..."
    ssh -o StrictHostKeyChecking=no -o ServerAliveInterval=30 -p 443 -R0:localhost:22 a.pinggy.io > /tmp/pinggy.log 2>&1 &
    sleep 5
    cat /tmp/pinggy.log
    SSH_URL=$(grep -oE 'ssh -p [0-9]+ [^ ]+' /tmp/pinggy.log | head -n 1)
fi

if [ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ]; then
    curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
        -d chat_id="${CHAT_ID}" \
        -d text="السيرفر اشتغل! رابط الـ SSH: ${SSH_URL}" > /dev/null
fi

COUNT=0
while true; do
    curl -s https://httpbin.org/get > /dev/null
    COUNT=$((COUNT + 1))
    echo "[$(date)] Keep-Alive #$COUNT | $SSH_URL"

    if [ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ] && [ $((COUNT % 15)) -eq 1 ]; then
        curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
            -d chat_id="${CHAT_ID}" \
            -d text="السيرفر بعده شغال (#${COUNT}) - ${SSH_URL}" > /dev/null
    fi

    sleep 120
done
EOF

RUN chmod +x /start.sh

CMD ["/start.sh"]
