# EventManagement

イベント・予定管理Webアプリ（学習用プロジェクト）。
イベントをCRUDで管理し、日付とステータス（予定／対応中／完了）で状況を把握できます。一覧表示とカレンダー表示に対応しています。

本リポジトリは **AWS（EC2 + RDS + ECR）へのデプロイと動作確認** の課題提出物です。
インフラは Terraform でコード化しており、`./infra/deploy.sh` を1回実行するだけでデプロイできます。

## 目次

1. [課題の提出内容](#1-課題の提出内容)
2. [アプリ概要・技術構成](#2-アプリ概要技術構成)
3. [AWS構成](#3-aws構成)
4. [動作確認結果（AWS上）](#4-動作確認結果aws上)
5. [デプロイ手順（誰でも再現できる手順）](#5-デプロイ手順誰でも再現できる手順)
6. [ローカル開発環境](#6-ローカル開発環境)
7. [デプロイ時に詰まった点と対応](#7-デプロイ時に詰まった点と対応)
8. [ディレクトリ構成・ドキュメント](#8-ディレクトリ構成ドキュメント)

---

## 1. 課題の提出内容

| 項目 | 内容 |
|---|---|
| 課題 | EventManagement を AWS にデプロイし、機能の動作確認結果をキャプチャで README にまとめる |
| デプロイ先 | AWS 東京リージョン（ap-northeast-1） |
| 動作確認日 | 2026-12-05 |
| 確認方法 | EC2 のパブリックIPにブラウザでアクセスし、イベントの作成・参照・更新・削除を実施 |
| 結果 | **すべての操作が正常に動作することを確認**（[4. 動作確認結果](#4-動作確認結果aws上)） |

> 動作確認後、課金を止めるため `terraform destroy` で全リソースを削除済みです。
> 再度確認する場合は [5. デプロイ手順](#5-デプロイ手順誰でも再現できる手順) で、いつでも同じ環境を再構築できます。

## 2. アプリ概要・技術構成

| 項目 | 使用技術 |
|---|---|
| フロントエンド | Vue 3（TypeScript）+ Vite + Vuetify / 本番は Nginx で配信 |
| バックエンド | Ruby on Rails 8（APIモード） |
| データベース | MySQL 8.0（ローカル: Docker / AWS: RDS） |
| インフラ | Terraform（VPC・EC2・RDS・ECR・IAM） |
| コンテナ | Docker / Docker Compose |

主な機能:

- イベントの作成・一覧表示・編集・削除（CRUD）
- ステータス（予定／対応中／完了）の変更・絞り込み、開始日での並び替え
- 月表示のカレンダー（ステータスで色分け、前月・次月・今日への移動）

バージョンの詳細は [docs/tech-stack.md](docs/tech-stack.md) を参照してください。

## 3. AWS構成

```
                     Internet
                        │ HTTP :80
┌───────────────────────┼──────────────────────────────────── VPC 10.0.0.0/16 ─┐
│  Public Subnet        ▼                                                       │
│  ┌──────────────────────────────────────────────┐                            │
│  │ EC2 (Amazon Linux 2023 / t3.small)            │                            │
│  │  docker compose                               │                            │
│  │  ┌─────────────────┐   /api/*  ┌────────────┐ │                            │
│  │  │ frontend(Nginx) │ ────────▶ │ backend    │ │                            │
│  │  │ Vueのビルド成果物│           │ (Rails API)│ │                            │
│  │  └─────────────────┘           └─────┬──────┘ │                            │
│  └──────────────────────────────────────┼───────┘                            │
│                                          │ MySQL :3306（EC2のSGからのみ許可） │
│  Private Subnet ×2                       ▼                                    │
│  ┌──────────────────────────────────────────────┐                            │
│  │ RDS for MySQL 8.0 (db.t4g.micro / 非公開)     │                            │
│  └──────────────────────────────────────────────┘                            │
└──────────────────────────────────────────────────────────────────────────────┘
  ECR（frontend / backend のイメージ） ──pull──▶ EC2（IAMロールで認証）
  SSM Session Manager ──▶ EC2（SSH鍵なしで運用操作）
```

| リソース | 役割 |
|---|---|
| VPC / Subnet / IGW | アプリ専用ネットワーク。EC2はパブリック、RDSはプライベートに配置 |
| EC2 | 起動時の `user_data` で Docker をセットアップし、ECRからイメージを pull して `docker compose` で起動 |
| RDS for MySQL | アプリのデータベース。インターネットからは接続できず、EC2からのみ接続可能 |
| ECR | frontend / backend の Docker イメージを保管 |
| IAM | EC2に ECR 読み取り権限と SSM 接続権限を付与 |

詳細は [docs/infra-design.md](docs/infra-design.md) と [infra/terraform/](infra/terraform/) を参照してください。

## 4. 動作確認結果（AWS上）

EC2 のパブリックIP（`http://<EC2のパブリックIP>/`）にブラウザでアクセスして確認しました。
初期データ（seed）として20件のイベントが登録された状態から、1件を作成 → 更新 → 削除しています。

| # | 操作 | 確認内容 | 結果 |
|---|---|---|---|
| 1 | Create | 「イベントを追加」から新しいイベントを登録できる | ✅ |
| 2 | Read | 登録したイベントが一覧に表示され、件数が20件→21件になる | ✅ |
| 3 | Update | 編集ダイアログからタイトルを変更でき、一覧に反映される | ✅ |
| 4 | Delete | 確認ダイアログを経て削除でき、件数が21件→20件に戻る | ✅ |
| 5 | Read（カレンダー） | 月表示のカレンダーにイベントがステータス別の色で表示される | ✅ |

### 4-1. Create：イベントの作成

「＋ イベントを追加」ボタンからダイアログを開き、タイトル「イベント追加テスト」、詳細「1回目」、開始日・終了日、ステータス「予定」を入力して保存します。

![イベント作成ダイアログ](docs/images/01_create_input.png)

### 4-2. Read / Update：作成結果の確認と編集

保存後、一覧に **「イベント追加テスト」が追加され、件数が `1-10 of 21` に増えている** ことを確認しました（Create の結果）。
続けて、このイベントの鉛筆アイコンから編集ダイアログを開き、タイトルを「イベント追加テスト_修正」に変更して保存します。

![作成結果と編集ダイアログ](docs/images/02_create_result_and_update_input.png)

### 4-3. Update：更新結果の確認

一覧のタイトルが **「イベント追加テスト_修正」に更新されている** ことを確認しました。

![更新後の一覧](docs/images/03_update_result.png)

### 4-4. Delete：イベントの削除

ゴミ箱アイコンを押すと、確認ダイアログ「『イベント追加テスト_修正』を削除します。」が表示されます。「削除」を押して確定します。

![削除確認ダイアログ](docs/images/04_delete_confirm.png)

### 4-5. Delete：削除結果の確認

一覧から対象のイベントが消え、**件数が `1-10 of 20` に戻っている** ことを確認しました。

![削除後の一覧](docs/images/05_delete_result.png)

### 4-6. Read：カレンダー表示

右上の「カレンダー」タブから月表示のカレンダーに切り替えると、RDS に保存されたイベントが期間どおりに表示されます。
ステータスごとに色分けされます（灰：予定 / 黄：対応中 / 緑：完了）。

![カレンダー画面](docs/images/06_read_calendar.png)

## 5. デプロイ手順（誰でも再現できる手順）

### 5-1. 必要なもの

| ツール | 確認コマンド | 補足 |
|---|---|---|
| AWSアカウントと AWS CLI v2 | `aws sts get-caller-identity` | VPC・EC2・RDS・ECR・IAM を作成できる権限が必要 |
| Terraform 1.7.0 以上 | `terraform version` | |
| Docker（起動しておく） | `docker info` | `--platform linux/amd64` でビルドできること（Docker Desktop なら対応済み） |

### 5-2. 初回だけ行う準備

```bash
git clone https://github.com/K-Katsumata9/EventManagement.git
cd EventManagement

cp infra/terraform/terraform.tfvars.example infra/terraform/terraform.tfvars
```

`infra/terraform/terraform.tfvars` に次の2つを設定します（このファイルは git 管理外です）。

| 変数 | 設定する値 |
|---|---|
| `db_password` | RDS のパスワード（8文字以上の任意の文字列。`/` `"` `@` と空白は使えません） |
| `secret_key_base` | Rails の秘密値。`openssl rand -hex 64` の出力をそのまま貼り付ける |

> Rails の `master.key` は不要です。本番では `secret_key_base` を環境変数 `SECRET_KEY_BASE` で渡しているため、
> 各自が生成した値でデプロイできます。

### 5-3. デプロイ（コマンド1つ）

```bash
./infra/deploy.sh
```

15〜20分ほどで完了し、最後にアクセス先のURLが表示されます。

```
デプロイ完了: http://<EC2のパブリックIP>/
```

`deploy.sh` は次の処理を自動で行います。

1. 必要なツール・AWS認証・`terraform.tfvars` があるかを確認
2. ECR リポジトリを先に作成
3. backend / frontend の Docker イメージを `linux/amd64` でビルドし、ECR に push
4. 残りのインフラ（VPC・RDS・EC2 など）を作成
   - EC2 が起動すると `user_data` が ECR からイメージを pull し、`docker compose up -d` でアプリを起動
   - backend の起動時に `rails db:prepare` が実行され、テーブル作成と初期データの投入が自動で行われる
5. `/api/health` が応答するまで待ち、URL を表示

> コードを修正した後にもう一度 `./infra/deploy.sh` を実行すると、イメージを作り直して push し、
> 既存の EC2 上のコンテナを SSM 経由で再起動します（EC2 は作り直しません）。

### 5-4. 削除（課金停止）

EC2 と RDS は起動している間ずっと課金されるため、確認が終わったら必ず削除してください。

```bash
./infra/destroy.sh
```

確認のプロンプトで `y` を入力すると、作成したリソースがすべて削除されます。RDS のデータも消えます。

手動で1ステップずつ実行したい場合は [infra/README.md](infra/README.md) を参照してください。

## 6. ローカル開発環境

```bash
docker compose up
```

| サービス | URL |
|---|---|
| フロントエンド | http://localhost:5173 |
| バックエンドAPI | http://localhost:3000 |
| MySQL | localhost:3306（root / password） |

## 7. デプロイ時に詰まった点と対応

| 事象 | 原因 | 対応 |
|---|---|---|
| EC2 が SSM に登録されず、Session Manager で接続できない | AMI のフィルタ `al2023-ami-*-x86_64` が、SSM Agent の入っていない **minimal 版 AMI** にマッチしていた | フィルタを `al2023-ami-2023.*-kernel-*-x86_64`（標準版）に限定（[ec2.tf](infra/terraform/ec2.tf)） |
| EC2 起動時にコンテナが立ち上がらない | `user_data` の実行時点で ECR にまだイメージがなかった | `deploy.sh` で **ECR の作成とイメージの push を EC2 より先に** 行う順番にした |
| ブラウザでリダイレクトループになる | Rails の本番設定がデフォルトで `force_ssl = true` だった（本構成は HTTP） | 環境変数 `RAILS_FORCE_SSL=false` / `RAILS_ASSUME_SSL=false` を設定（[docker-compose.prod.yml](docker-compose.prod.yml)） |
| フロントから `localhost:3000` を呼んでしまう | `VITE_API_BASE_URL \|\| 'http://localhost:3000'` で、空文字がフォールバックされていた | `??` に変更し、相対パス（Nginx 経由）で API を呼ぶようにした（[client.ts](frontend/src/api/client.ts)） |
| EC2 の作成が `InvalidBlockDeviceMapping` で失敗する | ルートボリューム 20GB が AMI のスナップショットサイズより小さかった | 30GB に変更（[ec2.tf](infra/terraform/ec2.tf)） |

## 8. ディレクトリ構成・ドキュメント

```
.
├── backend/                  Rails APIバックエンド
├── frontend/                 Vueフロントエンド（本番は Nginx で配信）
├── infra/
│   ├── deploy.sh             AWSへの一括デプロイスクリプト
│   ├── destroy.sh            AWSリソースの一括削除スクリプト
│   ├── README.md             手動でのデプロイ手順
│   └── terraform/            Terraformコード（VPC・EC2・RDS・ECR・IAM）
├── docs/
│   ├── images/               動作確認のキャプチャ
│   └── *.md                  要件定義・設計ドキュメント
├── docker-compose.yml        ローカル開発用
└── docker-compose.prod.yml   EC2上での本番起動用
```

| ドキュメント | 内容 |
|---|---|
| [docs/requirements.md](docs/requirements.md) | 要件定義書（全体概要・非機能要件など） |
| [docs/functional-requirements.md](docs/functional-requirements.md) | 機能要件・対象外機能・受け入れ基準 |
| [docs/screen-design.md](docs/screen-design.md) | 画面設計（一覧画面・カレンダー画面） |
| [docs/database-design.md](docs/database-design.md) | データベース設計（テーブル定義） |
| [docs/tech-stack.md](docs/tech-stack.md) | 技術スタックと採用バージョン |
| [docs/infra-design.md](docs/infra-design.md) | AWSネットワーク構成・Terraform管理範囲 |
| [CLAUDE.md](CLAUDE.md) | 開発ルール（Issue駆動・ブランチ運用・PR必須） |
