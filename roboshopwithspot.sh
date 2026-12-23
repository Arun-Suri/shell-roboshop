#!/bin/bash

AMI_ID="ami-0055977a6e828a4f4"
SG_ID="sg-07232c17e03b41ea1"
ZONE_ID="Z10294841VSCOUVFO9DH1"
DOMAIN_NAME="arunsubramani8467.shop"

ONDEMAND_INSTANCES=("mongodb" "mysql" "shipping" "redis-rabbitmq")
SPOT_INSTANCES=("frontend" "catalogue" "user-cart" "payment-dispatch")

launch_and_register() {
  local instance="$1"
  local market="$2"
  local market_args=()
  local credit_args=()

  if [ "$market" = "spot" ]; then
    market_args=(--instance-market-options '{"MarketType":"spot","SpotOptions":{"SpotInstanceType":"one-time"}}')
    credit_args=(--credit-specification '{"CpuCredits":"standard"}')
  fi

  INSTANCE_ID=$(aws ec2 run-instances \
    --image-id "$AMI_ID" \
    --instance-type t3.micro \
    --security-group-ids "$SG_ID" \
    "${credit_args[@]}" \
    "${market_args[@]}" \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$instance}]" \
    --query "Instances[0].InstanceId" \
    --output text)

  aws ec2 wait instance-running --instance-ids "$INSTANCE_ID"

  if [ "$instance" != "frontend" ]; then
    IP=$(aws ec2 describe-instances \
      --instance-ids "$INSTANCE_ID" \
      --query "Reservations[0].Instances[0].PrivateIpAddress" \
      --output text)
    RECORD_NAME="$instance.$DOMAIN_NAME"
  else
    IP=$(aws ec2 describe-instances \
      --instance-ids "$INSTANCE_ID" \
      --query "Reservations[0].Instances[0].PublicIpAddress" \
      --output text)
    RECORD_NAME="$DOMAIN_NAME"
  fi

  echo "$instance ($market) -> $INSTANCE_ID | $RECORD_NAME -> $IP"

  aws route53 change-resource-record-sets \
    --hosted-zone-id "$ZONE_ID" \
    --change-batch "{
      \"Comment\": \"Upsert A record for $RECORD_NAME\",
      \"Changes\": [{
        \"Action\": \"UPSERT\",
        \"ResourceRecordSet\": {
          \"Name\": \"$RECORD_NAME\",
          \"Type\": \"A\",
          \"TTL\": 1,
          \"ResourceRecords\": [{\"Value\": \"$IP\"}]
        }
      }]
    }"
}

for instance in "${ONDEMAND_INSTANCES[@]}"; do
  launch_and_register "$instance" "ondemand"
done

for instance in "${SPOT_INSTANCES[@]}"; do
  launch_and_register "$instance" "spot"
done