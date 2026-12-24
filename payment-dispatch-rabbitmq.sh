#!/bin/bash

START_TIME=$(date +%s)
USERID=$(id -u)
R="\e[31m"
G="\e[32m"
Y="\e[33m"
N="\e[0m"
LOGS_FOLDER="/var/log/roboshop-logs"
SCRIPT_NAME=$(basename "$0" | cut -d "." -f1)
LOG_FILE="$LOGS_FOLDER/$SCRIPT_NAME.log"
SCRIPT_DIR="$PWD"

mkdir -p "$LOGS_FOLDER"
echo "Script started executing at: $(date)" | tee -a "$LOG_FILE"

if [ "$USERID" -ne 0 ]; then
    echo -e "$R ERROR:: Please run this script with root access $N" | tee -a "$LOG_FILE"
    exit 1
fi

echo "You are running with root access" | tee -a "$LOG_FILE"

echo "Please enter rabbitmq password to setup"
read -rs RABBITMQ_PASSWORD
echo ""

VALIDATE() {
    if [ "$1" -eq 0 ]; then
        echo -e "$2 is ...$G SUCCESS $N" | tee -a "$LOG_FILE"
    else
        echo -e "$2 is ...$R FAILURE $N" | tee -a "$LOG_FILE"
        exit 1
    fi
}

echo "--------------rabbitmq setup--------------"

cp "$SCRIPT_DIR/rabbitmq.repo" /etc/yum.repos.d/rabbitmq.repo &>>"$LOG_FILE"
VALIDATE $? "Adding rabbitmq repo"

dnf install rabbitmq-server -y &>>"$LOG_FILE"
VALIDATE $? "Install rabbitmq server"

systemctl enable rabbitmq-server &>>"$LOG_FILE"
VALIDATE $? "enable rabbitmq server"

systemctl start rabbitmq-server &>>"$LOG_FILE"
VALIDATE $? "start rabbitmq server"

if rabbitmqctl list_users | awk '{print $1}' | grep -qx "roboshop"; then
    rabbitmqctl change_password roboshop "$RABBITMQ_PASSWORD" &>>"$LOG_FILE"
    VALIDATE $? "Update roboshop rabbitmq password"
else
    rabbitmqctl add_user roboshop "$RABBITMQ_PASSWORD" &>>"$LOG_FILE"
    VALIDATE $? "Add roboshop rabbitmq user"
fi

rabbitmqctl set_permissions -p / roboshop ".*" ".*" ".*" &>>"$LOG_FILE"
VALIDATE $? "Set permissions for roboshop"

echo "--------------payment service--------------"

dnf install python3 gcc python3-devel -y &>>"$LOG_FILE"
VALIDATE $? "install python 3 packages"

if ! id roboshop &>>"$LOG_FILE"; then
    useradd --system --home /app --shell /sbin/nologin --comment "roboshop system user" roboshop &>>"$LOG_FILE"
    VALIDATE $? "Create roboshop system user"
else
    echo -e "System user roboshop already created... $Y SKIPPING $N" | tee -a "$LOG_FILE"
fi

mkdir -p /opt/payment
VALIDATE $? "Creating /opt/payment directory"

curl -L -o /tmp/payment.zip https://roboshop-artifacts.s3.amazonaws.com/payment-v3.zip &>>"$LOG_FILE"
VALIDATE $? "Downloading payment"

rm -rf /opt/payment/*
cd /opt/payment || exit 1
VALIDATE $? "Moving to /opt/payment directory"

unzip -o /tmp/payment.zip &>>"$LOG_FILE"
VALIDATE $? "Unzipping payment"

pip3 install -r requirements.txt &>>"$LOG_FILE"
VALIDATE $? "Installing dependencies"

chown -R roboshop:roboshop /opt/payment
VALIDATE $? "Setting ownership on /opt/payment"

cp "$SCRIPT_DIR/payment.service" /etc/systemd/system/payment.service &>>"$LOG_FILE"
VALIDATE $? "copying payment service"

systemctl daemon-reload &>>"$LOG_FILE"
VALIDATE $? "Daemon reload"

systemctl enable payment &>>"$LOG_FILE"
VALIDATE $? "enable payment"

systemctl start payment &>>"$LOG_FILE"
VALIDATE $? "start payment"

echo "--------------dispatch service--------------"

dnf install golang -y &>>"$LOG_FILE"
VALIDATE $? "Installing GoLang"

mkdir -p /opt/dispatch
VALIDATE $? "Creating /opt/dispatch directory"

curl -L -o /tmp/dispatch.zip https://roboshop-artifacts.s3.amazonaws.com/dispatch-v3.zip &>>"$LOG_FILE"
VALIDATE $? "Downloading dispatch"

rm -rf /opt/dispatch/*
cd /opt/dispatch || exit 1
VALIDATE $? "Moving to /opt/dispatch directory"

unzip -o /tmp/dispatch.zip &>>"$LOG_FILE"
VALIDATE $? "Unzipping dispatch"

go mod init dispatch &>>"$LOG_FILE"
VALIDATE $? "Initializing Go module"

go get &>>"$LOG_FILE"
VALIDATE $? "Downloading Go dependencies"

go build &>>"$LOG_FILE"
VALIDATE $? "Building dispatch binary"

chown -R roboshop:roboshop /opt/dispatch
VALIDATE $? "Setting ownership on /opt/dispatch"

if [ -f "$SCRIPT_DIR/dispatch.service" ]; then
    cp "$SCRIPT_DIR/dispatch.service" /etc/systemd/system/dispatch.service &>>"$LOG_FILE"
    VALIDATE $? "Copying dispatch service"
else
    cat <<'EOF' > /etc/systemd/system/dispatch.service
[Unit]
Description=Dispatch Service

[Service]
User=roboshop
WorkingDirectory=/opt/dispatch
Environment=AMQP_HOST=172.31.15.7
Environment=AMQP_USER=roboshop
Environment=AMQP_PASS=roboshop123
ExecStart=/opt/dispatch/dispatch
SyslogIdentifier=dispatch

[Install]
WantedBy=multi-user.target
EOF
    VALIDATE $? "Writing dispatch service"
fi

sed -i "s/^Environment=AMQP_PASS=.*/Environment=AMQP_PASS=${RABBITMQ_PASSWORD}/" /etc/systemd/system/dispatch.service &>>"$LOG_FILE"
VALIDATE $? "Syncing AMQP_PASS in dispatch.service"

systemctl daemon-reload &>>"$LOG_FILE"
VALIDATE $? "Daemon reload for dispatch"

systemctl enable dispatch &>>"$LOG_FILE"
VALIDATE $? "Enabling dispatch"

systemctl start dispatch &>>"$LOG_FILE"
VALIDATE $? "Starting dispatch"

END_TIME=$(date +%s)
TOTAL_TIME=$((END_TIME - START_TIME))
echo -e "Script execution completed successfully, $Y time taken: $TOTAL_TIME seconds $N" | tee -a "$LOG_FILE"