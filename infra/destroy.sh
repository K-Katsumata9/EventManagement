#!/usr/bin/env bash
# deploy.sh で作成した AWS リソースをすべて削除する（課金停止）
#
# 使い方（リポジトリのルートから）:
#   ./infra/destroy.sh
#
# ECRリポジトリは force_delete = true のため、イメージが残っていても削除される。
# RDSは skip_final_snapshot = true のため、最終スナップショットは作成されない（データは消える）。
set -euo pipefail

TF_DIR="$(cd "$(dirname "$0")" && pwd)/terraform"

read -r -p "EventManagement の AWS リソースをすべて削除します。よろしいですか？ [y/N] " answer
[ "$answer" = "y" ] || [ "$answer" = "Y" ] || { echo "中止しました"; exit 1; }

terraform -chdir="$TF_DIR" init -input=false >/dev/null
terraform -chdir="$TF_DIR" destroy -input=false -auto-approve

echo "削除が完了しました。"
