#!/usr/bin/env bash
# EventManagement を AWS（VPC + EC2 + RDS + ECR）へ一括デプロイするスクリプト
#
# 使い方（リポジトリのルートから）:
#   ./infra/deploy.sh
#
# 処理の流れ:
#   1. 前提ツール・AWS認証・terraform.tfvars を確認
#   2. ECRリポジトリだけ先に作成
#   3. backend / frontend のイメージを linux/amd64 でビルドして ECR へ push
#   4. 残りのインフラ（VPC・RDS・EC2 など）を作成
#      → EC2 の user_data がイメージを pull して docker compose で自動起動する
#      （EC2 が既に存在する再デプロイ時は SSM 経由でコンテナを再起動する）
#   5. ヘルスチェックが通るまで待ち、アクセスURLを表示する
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
TF_DIR="$SCRIPT_DIR/terraform"
TF="terraform -chdir=$TF_DIR"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
log "1/5 前提条件を確認"
for cmd in aws terraform docker curl; do
  command -v "$cmd" >/dev/null || die "$cmd がインストールされていません"
done
docker info >/dev/null 2>&1 || die "Docker が起動していません"
aws sts get-caller-identity >/dev/null || die "AWS CLI の認証情報がありません（aws configure を実行してください）"
[ -f "$TF_DIR/terraform.tfvars" ] || die "infra/terraform/terraform.tfvars がありません（terraform.tfvars.example をコピーして作成してください）"

$TF init -input=false >/dev/null
REGION="$($TF console <<<'var.aws_region' | tr -d '"')"
EC2_EXISTED=false
$TF state list 2>/dev/null | grep -qx 'aws_instance.app' && EC2_EXISTED=true

# ---------------------------------------------------------------------------
log "2/5 ECRリポジトリを作成"
$TF apply -input=false -auto-approve \
  -target=aws_ecr_repository.backend \
  -target=aws_ecr_repository.frontend

BACKEND_REPO="$($TF output -raw ecr_backend_repository_url)"
FRONTEND_REPO="$($TF output -raw ecr_frontend_repository_url)"
REGISTRY="${BACKEND_REPO%%/*}"

# ---------------------------------------------------------------------------
log "3/5 Dockerイメージをビルドして ECR へ push"
aws ecr get-login-password --region "$REGION" |
  docker login --username AWS --password-stdin "$REGISTRY"

docker build --platform linux/amd64 -t "$BACKEND_REPO:latest" "$ROOT_DIR/backend"
docker push "$BACKEND_REPO:latest"

docker build --platform linux/amd64 -t "$FRONTEND_REPO:latest" "$ROOT_DIR/frontend"
docker push "$FRONTEND_REPO:latest"

# ---------------------------------------------------------------------------
log "4/5 インフラ全体を作成（RDSの作成に5〜10分ほどかかります）"
$TF apply -input=false -auto-approve

INSTANCE_ID="$($TF output -raw ec2_instance_id)"
PUBLIC_IP="$($TF output -raw ec2_public_ip)"

if [ "$EC2_EXISTED" = true ]; then
  log "既存のEC2のため、SSM経由で最新イメージを pull してコンテナを再起動"
  CMD_ID="$(aws ssm send-command \
    --region "$REGION" \
    --instance-ids "$INSTANCE_ID" \
    --document-name AWS-RunShellScript \
    --parameters "commands=[
      \"cd /opt/eventmanagement\",
      \"aws ecr get-login-password --region $REGION | docker login --username AWS --password-stdin $REGISTRY\",
      \"docker compose --env-file .env -f docker-compose.prod.yml pull\",
      \"docker compose --env-file .env -f docker-compose.prod.yml up -d\"
    ]" \
    --query Command.CommandId --output text)"
  aws ssm wait command-executed --region "$REGION" --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" ||
    die "SSMでのコンテナ再起動に失敗しました（aws ssm get-command-invocation --command-id $CMD_ID --instance-id $INSTANCE_ID で確認）"
fi

# ---------------------------------------------------------------------------
log "5/5 アプリの起動を待機（最大10分）"
for _ in $(seq 1 60); do
  if curl -fsS -m 5 "http://$PUBLIC_IP/api/health" >/dev/null 2>&1; then
    printf '\n\033[1;32mデプロイ完了: http://%s/\033[0m\n' "$PUBLIC_IP"
    echo "確認が終わったら ./infra/destroy.sh でリソースを削除してください（課金停止）。"
    exit 0
  fi
  sleep 10
done

die "ヘルスチェックがタイムアウトしました。EC2のコンソール出力（aws ec2 get-console-output --instance-id $INSTANCE_ID）を確認してください"
