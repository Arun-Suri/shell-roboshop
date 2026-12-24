#!/bin/bash

START_TIME=$(date +%s)
USERID=$(id -u)
R="\e[31m"
G="\e[32m"
Y="\e[33m"
N="\e[0m"
LOGS_FOLDER="/var/log/roboshop-logs" 
SCRIPT_NAME=$(echo $0 |cut -d "." -f1)
LOG_FILE="$LOGS_FOLDER/$SCRIPT_NAME.log"
SCRIPT_DIR=$PWD

mkdir -p $LOGS_FOLDER
echo "Script started executing at: $(date)"| tee -a $LOG_FILE

# check the user has root privilges or not
if [ $USERID -ne 0 ]
then
    echo -e "$R ERROR:: Please run this script with root access $N" | tee -a $LOG_FILE
    exit 1 #give other than 0 upto 127
else
    echo "You are running with root access"|tee -a $LOG_FILE
fi

# validate functions takes input as exit status, what command they tried to install
VALIDATE(){
    if [ $1 -eq 0 ]
    then
        echo -e "$2 is ...$G SUCCESS $N" |tee -a $LOG_FILE
    else
        echo -e "$2 is ...$R FAILURE $N"|tee -a $LOG_FILE
        exit 1
    fi
}

dnf install python3 gcc python3-devel -y
VALIDATE $? "install python 3 packages"

id roboshop
if [ $? -ne 0 ]
then
    useradd --system --home /app --shell /sbin/nologin --comment "roboshop system user" roboshop &>>$LOG_FILE
    VALIDATE $? "Create roboshop system user"
else
    echo -e "System user roboshop already created... $Y SKIPPING"$N
fi
mkdir -p /app 
VALIDATE $? "Creating app directory"

curl -o /tmp/payment.zip https://roboshop-artifacts.s3.amazonaws.com/payment-v3.zip &>>$LOG_FILE
VALIDATE $? "Downloading payment"

rm -rf /app/*
cd /app 
VALIDATE $? "Moving to app directory"

unzip /tmp/user.zip &>>$LOG_FILE
VALIDATE $? "Unzipping payment"

pip3 install -r requirements.txt
VALIDATE $? "Installing dependencies"
