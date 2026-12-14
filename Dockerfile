FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# تثبيت الأدوات المطلوبة (tmate للـ SSH و curl لإرسال الطلبات والرسايل)
RUN apt-get update && apt-get install -y \
    tmate \
    curl \
    ca-certificates \
    openssh-client \
    python3 \
    nano \
    git \
    && rm -rf /var/lib/apt/lists/*

# إنشاء مفتاح SSH حتى يعمل tmate بدون مشاكل
RUN mkdir -p /root/.ssh && ssh-keygen -t ed25519 -N "" -f /root/.ssh/id_ed25519

# إنشاء سكربت التشغيل التلقائي (SSH + إرسال رسايل + منع الانطفاء)
RUN cat << 'EOF' > /start.sh
#!/bin/bash

# 1. تشغيل tmate واستخراج رابط الـ SSH
tmate -S /tmp/tmate.sock new-session -d
tmate -S /tmp/tmate.sock wait tmate-ready
SSH_URL=$(tmate -S /tmp/tmate.sock display -p '#{tmate_ssh}')

echo "=========================================="
echo "SSH LINK: $SSH_URL"
echo "=========================================="

# 2. إرسال رابط الـ SSH لبوت تيليغرام أول ما يشتغل السيرفر
if [ -n "$BOT_TOKEN" ] && [ -n "$CHAT_ID" ]; then
    curl -s -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
        -d chat_id="${CHAT_ID}" \
        -d text="السيرفر اشتغل! رابط الـ SSH: ${SSH_URL}" > /dev/null
fi

# 3. حلقة مستمرة تدز طلبات كل دقيقتين حتى ما ينطفي الدبلوي
COUNT=0
while true; do
    curl -s https://httpbin.org/get > /dev/null
    COUNT=$((COUNT + 1))
    echo "[$(date)] Keep-Alive #$COUNT | $SSH_URL"

    # يدز رسالة على تيليغرام كل 30 دقيقة (كل 15 دورة)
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


FROM --platform=linux/amd64 ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive


RUN apt update -y && apt install -y software-properties-common && \
    add-apt-repository ppa:deadsnakes/ppa -y && \
    apt update -y && apt install -y \
    openssh-server \
    sudo \
    vim \
    net-tools \
    curl \
    wget \
    git \
    tzdata \
    ffmpeg \
    python3.11 \
    python3.11-dev \
    python3.11-distutils \
    build-essential \
    && rm -rf /var/lib/apt/lists/*


RUN curl -sS https://bootstrap.pypa.io/get-pip.py | python3.11 && \
    python3.11 -m pip install --upgrade pip setuptools wheel


RUN python3.11 -m pip install --no-cache-dir \
    mtranslate \
    google-genai \
    requests \
    g4f \
    mutagen \
    tgcalls==3.0.0.dev6 \
    py-tgcalls~=2.2.11 \
    telethon \
    aiosqlite \
    aiocron \
    emoji \
    pytz \
    gtts \
    qrcode \
    Telegram \
    aiohttp \
    fake_useragent \
    user_agent \
    hijri_converter \
    gpytranslate \
    watchdog


WORKDIR /root
RUN git clone https://github.com/2mrxe2/pro


RUN mkdir /var/run/sshd
RUN echo "root:final1997@@@" | chpasswd
RUN sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin yes/' /etc/ssh/sshd_config

EXPOSE 22

CMD ["/usr/sbin/sshd", "-D"]
