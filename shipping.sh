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

echo "Please enter MySQL root password to setup"
read -rs MYSQL_ROOT_PASSWORD
echo ""

VALIDATE() {
    if [ "$1" -eq 0 ]; then
        echo -e "$2 is ...$G SUCCESS $N" | tee -a "$LOG_FILE"
    else
        echo -e "$2 is ...$R FAILURE $N" | tee -a "$LOG_FILE"
        exit 1
    fi
}

dnf install maven -y &>>"$LOG_FILE"
VALIDATE $? "Installing Maven and Java"

if ! id roboshop &>>"$LOG_FILE"; then
    useradd --system --home /app --shell /sbin/nologin --comment "roboshop system user" roboshop &>>"$LOG_FILE"
    VALIDATE $? "Create roboshop system user"
else
    echo -e "System user roboshop already created... $Y SKIPPING $N" | tee -a "$LOG_FILE"
fi

mkdir -p /app
VALIDATE $? "Creating app directory"

curl -L -o /tmp/shipping.zip https://roboshop-artifacts.s3.amazonaws.com/shipping-v3.zip &>>"$LOG_FILE"
VALIDATE $? "Downloading shipping"

rm -rf /app/*
cd /app || exit 1
VALIDATE $? "Moving to app directory"

unzip -o /tmp/shipping.zip &>>"$LOG_FILE"
VALIDATE $? "Unzipping shipping"

echo "Building shipping JAR with Maven (this can take a few minutes on t3.micro)..." | tee -a "$LOG_FILE"
mvn clean package &>>"$LOG_FILE"
VALIDATE $? "Packaging the shipping application"

mv target/shipping-1.0.jar /app/shipping.jar &>>"$LOG_FILE"
VALIDATE $? "Moving and renaming Jar file"

chown -R roboshop:roboshop /app &>>"$LOG_FILE"
VALIDATE $? "Setting ownership on /app"

cp "$SCRIPT_DIR/shipping.service" /etc/systemd/system/shipping.service &>>"$LOG_FILE"
VALIDATE $? "Copying shipping service"

systemctl daemon-reload &>>"$LOG_FILE"
VALIDATE $? "Daemon reload"

systemctl enable shipping &>>"$LOG_FILE"
VALIDATE $? "Enabling shipping"

systemctl start shipping &>>"$LOG_FILE"
VALIDATE $? "Starting shipping"

dnf install mysql -y &>>"$LOG_FILE"
VALIDATE $? "Install mysql"

if ! mysql -h mysql.arunsubramani8467.shop -u root -p"$MYSQL_ROOT_PASSWORD" --connect-timeout=10 -e 'use cities' &>>"$LOG_FILE"; then
    mysql -h mysql.arunsubramani8467.shop -u root -p"$MYSQL_ROOT_PASSWORD" < /app/db/schema.sql &>>"$LOG_FILE"
    VALIDATE $? "Loading schema.sql into MySQL"
    mysql -h mysql.arunsubramani8467.shop -u root -p"$MYSQL_ROOT_PASSWORD" < /app/db/app-user.sql &>>"$LOG_FILE"
    VALIDATE $? "Loading app-user.sql into MySQL"
    mysql -h mysql.arunsubramani8467.shop -u root -p"$MYSQL_ROOT_PASSWORD" < /app/db/master-data.sql &>>"$LOG_FILE"
    VALIDATE $? "Loading master-data.sql into MySQL"
else
    echo -e "Data is already loaded into MySQL... $Y SKIPPING $N" | tee -a "$LOG_FILE"
fi

systemctl restart shipping &>>"$LOG_FILE"
VALIDATE $? "Restart shipping"

END_TIME=$(date +%s)
TOTAL_TIME=$((END_TIME - START_TIME))
echo -e "Script execution completed successfully, $Y time taken: $TOTAL_TIME seconds $N" | tee -a "$LOG_FILE"