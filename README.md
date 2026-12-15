# terraform-aws-vercel-oidc-secrets

Vercel にデプロイしたアプリが、長期のアクセスキーなしで AWS Systems Manager Parameter Store の秘密情報を読むための Terraform module です。Vercel の OIDC トークンで環境（production・preview・Custom Environment）ごとのロールを引き受け、その環境のパスだけを読みます。

秘密の値は Terraform で作りません。Terraform が扱うのはパス・権限・ロールだけで、値は state に入りません。

「Vercel」は Vercel の、「AWS」は Amazon Web Services の製品名です。このリポジトリは Vercel・AWS の公式のものではありません。

## 構成

```mermaid
flowchart LR
    subgraph VC["Vercel project"]
        FN["Function<br/>production・preview"]
    end
    subgraph AWS["AWS account・region"]
        subgraph M1["modules/oidc-provider（account と team の組に 1 つ）"]
            OIDC["IAM OIDC provider<br/>oidc.vercel.com/&lt;team&gt;"]
        end
        subgraph M2["ルートの module（アプリごと）"]
            ROLE["ロール<br/>環境ごと"]
            POL["IAM policy<br/>環境ごとの読み取り専用"]
        end
        SSM["SSM Parameter Store<br/>/&lt;app&gt;/&lt;environment&gt;/&lt;KEY&gt;"]
    end
    FN -->|OIDC token| OIDC
    OIDC -->|AssumeRoleWithWebIdentity| ROLE
    POL -.->|attach| ROLE
    ROLE -->|GetParametersByPath・Decrypt| SSM
```

| パス | 単位 | 作るもの |
| --- | --- | --- |
| [`modules/oidc-provider`](modules/oidc-provider) | AWS アカウントと Vercel team の組に 1 つ | IAM OIDC provider |
| ルート（このディレクトリ） | アプリ（Vercel project）ごと | 環境ごとの読み取り専用 IAM policy とロール |
| [`examples/complete`](examples/complete) | - | 上の 2 つを使う Terraform の例。そのまま `terraform apply` できる |
| [`examples/app-runtime`](examples/app-runtime) | - | アプリ側で Parameter Store を読む TypeScript のコード。アプリにコピーして使う |

## 前提

| 必要なもの | 条件 |
| --- | --- |
| Terraform | 1.11 以上。AWS provider 6.x |
| AWS の権限 | IAM の OIDC provider・ロール・policy を作れること |
| Vercel | 対象の team の slug と project の名前。project の設定 → Security → Secure backend access with OIDC federation で **Team** を選ぶ |

## 使い方

### 1. Terraform

```hcl
module "oidc_provider" {
  source = "git::https://github.com/InnovateLink-JP/terraform-aws-vercel-oidc-secrets.git//modules/oidc-provider?ref=v1.0.0"

  vercel_team_slug = "your-vercel-team-slug"
}

module "app_secrets" {
  source = "git::https://github.com/InnovateLink-JP/terraform-aws-vercel-oidc-secrets.git?ref=v1.0.0"

  name_prefix         = "acme-shop"
  app_name            = "shop"
  vercel_team_slug    = "your-vercel-team-slug"
  vercel_project_name = "your-vercel-project"
  oidc_provider_arn   = module.oidc_provider.arn
}

output "role_arns" {
  value = module.app_secrets.role_arns
}

output "parameter_path_prefixes" {
  value = module.app_secrets.parameter_path_prefixes
}
```

この例では、ロールは `acme-shop-vercel-production`・`acme-shop-vercel-preview`、パスは `/shop/production`・`/shop/preview` になります。手順 3 で 2 つの output の値を Vercel に設定します。

同じ team の OIDC provider がアカウントにすでにある場合は、`modules/oidc-provider` を使わず、その ARN を `oidc_provider_arn` に渡します。

### 2. 値の投入

値は環境ごとのパスへ SecureString で入れます。

```sh
aws ssm put-parameter --region <region> --type SecureString --name /<app_name>/production/<KEY> --value <value>
aws ssm put-parameter --region <region> --type SecureString --name /<app_name>/preview/<KEY> --value <value>
```

### 3. Vercel の設定

project の Environment Variables に次を設定します。

| 変数 | Environment | 値 |
| --- | --- | --- |
| `AWS_ROLE_ARN` | Production・Preview それぞれ | output `role_arns` の同じ環境の値 |
| `AWS_REGION` | Production・Preview | parameter を置いた region。未設定だと function の region（例: `iad1` なら `us-east-1`）になり、parameter の region と食い違う |
| `RUNTIME_ENV_PARAMETER_PATH` | Production・Preview それぞれ | output `parameter_path_prefixes` の同じ環境の値（例: `/shop/production`） |

`AWS_ROLE_ARN` と `RUNTIME_ENV_PARAMETER_PATH` は、[examples/app-runtime](examples/app-runtime) の読み取りコードが使う名前です。

IAM ポリシーの ARN は provider の region（`data.aws_region.current`）で作ります。provider の region は parameter を置いた region にし、Vercel の `AWS_REGION` と同じ値にします。

Parameter Store へ移した名前（手順 2 の `<KEY>`）が Vercel の Environment Variables に残っていれば削除します。残っていると、そちらの値が使われます。設定を変えたら再デプロイします。

### 4. アプリ側

[`examples/app-runtime/lib/runtime-env.ts`](examples/app-runtime/lib/runtime-env.ts) をアプリにコピーし、読む名前を宣言します。依存するパッケージは `@aws-sdk/client-ssm` と `@vercel/oidc-aws-credentials-provider` です。

```ts
// lib/env.ts
import { createRuntimeEnv } from "./runtime-env";

export const runtimeEnv = createRuntimeEnv(["EXAMPLE_API_KEY"]);
```

```ts
// app/api/example/route.ts
import { runtimeEnv } from "../../../lib/env";

export async function GET(): Promise<Response> {
  const apiKey = await runtimeEnv.get("EXAMPLE_API_KEY");
  const response = await fetch("https://api.example.com/v1/status", { headers: { Authorization: `Bearer ${apiKey}` } });
  return Response.json({ upstreamStatus: response.status });
}
```

| 実行場所 | `RUNTIME_ENV_PARAMETER_PATH` | 値の取得元 |
| --- | --- | --- |
| Vercel | あり | Parameter Store（`AWS_ROLE_ARN` のロールを OIDC で引き受ける） |
| ローカル | あり | Parameter Store（AWS SDK の既定の認証。`AWS_REGION` も必要） |
| どこでも | なし | 環境変数だけ |

`get` はリクエストごとに実行されるコードから呼びます。ビルド時に評価されるコードから呼ぶと、値がビルドの成果物に埋め込まれます。読み取りコードは Node.js ランタイム用で、Edge ランタイムでは使えません。

`get` は最初の呼び出しで 1 回だけ Parameter Store を読み、宣言した名前のうち、環境変数が未設定か空のものだけを埋めます。読み取りに失敗した場合は、次の呼び出しで読み直します。

## 入力と出力

### ルートの module

| 入力 | 既定値 | 内容 |
| --- | --- | --- |
| `name_prefix` | なし（必須） | IAM policy・ロールの名前の接頭辞。ロールの名前に `app_name` は入らないため、アプリごとにアカウント内で一意にする |
| `app_name` | なし（必須） | parameter のパス `/<app_name>/<environment>/<KEY>` の先頭 |
| `vercel_team_slug` | なし（必須） | Vercel team の slug。OIDC provider と同じ値 |
| `vercel_project_name` | なし（必須） | ロールを引き受ける Vercel project の名前 |
| `oidc_provider_arn` | なし（必須） | `oidc.vercel.com/<vercel_team_slug>` の OIDC provider の ARN |
| `environments` | `["production", "preview"]` | policy とロールを作る環境。`production`・`preview`・Custom Environment の slug（小文字・数字・ハイフンで 16 文字まで）。`development` は指定できない |
| `additional_policy_arns` | `{}` | 環境ごとにロールへ足す policy の ARN。環境と、利用者が付ける名前をキーにする（例: `{ production = { s3 = aws_iam_policy.s3.arn } }`） |
| `tags` | `{}` | policy とロールに付けるタグ |

| 出力 | 内容 |
| --- | --- |
| `role_arns` | 環境ごとのロールの ARN。Vercel の `AWS_ROLE_ARN` に設定する |
| `policy_arns` | 環境ごとの読み取り専用 policy の ARN |
| `parameter_path_prefixes` | 環境ごとのパス。Vercel の `RUNTIME_ENV_PARAMETER_PATH` に設定する |

### modules/oidc-provider

| 入力 | 既定値 | 内容 |
| --- | --- | --- |
| `vercel_team_slug` | なし（必須） | Vercel team の slug |
| `tags` | `{}` | OIDC provider に付けるタグ |

| 出力 | 内容 |
| --- | --- |
| `arn` | OIDC provider の ARN。ルートの module の `oidc_provider_arn` に渡す |

## 仕様

| 対象 | 項目 | 仕様 |
| --- | --- | --- |
| OIDC provider | issuer | `https://oidc.vercel.com/<vercel_team_slug>`（Vercel の Team モード） |
| OIDC provider | audience | `https://vercel.com/<vercel_team_slug>`（Vercel の既定値） |
| policy | 名前 | `<name_prefix>-<app_name>-<environment>-parameters-read` |
| policy | SSM | `/<app_name>/<environment>` とその配下に、`ssm:GetParametersByPath`・`ssm:GetParameters`・`ssm:GetParameter` だけを許可する |
| policy | KMS | `kms:Decrypt` を、`kms:ViaService` が `ssm.<region>.amazonaws.com` で、`kms:EncryptionContext:PARAMETER_ARN` がその環境のパスの配下のときだけ許可する |
| ロール | 名前 | `<name_prefix>-vercel-<environment>`（64 文字まで。`name_prefix` は 40 文字、環境は 16 文字までに制限している） |
| ロール | trust policy | `sts:AssumeRoleWithWebIdentity` を OIDC provider だけに許可する |
| ロール | 条件 | `aud` が `https://vercel.com/<team>`、`sub` が `owner:<team>:project:<project>:environment:<environment>` に `StringEquals` で一致する。AWS が Vercel の issuer で条件に使えるのは `aud`・`sub`・`amr` で、`owner_id`・`project_id` は使えない |
| ロール | 付ける policy | 同じ環境の読み取り専用 policy と、`additional_policy_arns` の同じ環境の policy |

## 制約

| 制約 | 内容 |
| --- | --- |
| Vercel の環境変数が優先 | Vercel に同じ名前の環境変数があり値が空でないと、Parameter Store の値は使われない。Parameter Store へ移した名前は Vercel から削除する |
| OIDC トークン | Vercel Functions では、トークンはリクエストの `x-vercel-oidc-token` ヘッダーで渡されるため、`get` は module の直下ではなくリクエストの処理中に呼ぶ。ビルドでは環境変数 `VERCEL_OIDC_TOKEN` で渡される |
| ビルドの信頼 | ビルドで動くコード（依存パッケージの install スクリプトを含む）も、そのデプロイの環境のロールを引き受けて秘密を読める。ビルドに渡すコードは、秘密を読めるアプリのコードと同じ信頼の範囲に入る |
| preview | プレビューデプロイを作れる人（ブランチを push できる人。設定によっては fork の PR を出す人）のコードが、preview のロールを引き受けられる。preview（`additional_policy_arns` で足す policy を含む）には、試験用の値と読み取りだけを置く |
| `development` | 対象外。`vercel env pull` で開発者の端末に OIDC トークンが渡るため、ロールを作らない |
| 値の更新 | `get` は最初の 1 回しか Parameter Store を読まない。値を変えたら再デプロイする |
| team と project の名前 | 信頼の条件は名前で決まる。team の slug を変える・手放す場合や project を削除する場合は、先にロールと OIDC provider を削除する。残すと、同じ名前を取った team や project が引き受けられる |
| OIDC provider の数 | AWS アカウントと Vercel team の組に 1 つだけ作れる。同じ team の 2 つ目のアプリは既存の ARN を使う |
| 暗号化 | SecureString を前提にする。カスタマー管理キーを使う場合は、キーポリシーで IAM policy による許可を有効にする |
| 読める名前 | アプリ側は `createRuntimeEnv` に渡した名前だけを環境変数に設定する |

## 検証

| 試験 | 方法 | 期待する結果 |
| --- | --- | --- |
| Terraform の構成 | リポジトリのルートで `terraform init` → `terraform test`（mock provider を使い、AWS には接続しない） | `0 failed` |
| 例の構成 | `examples/complete` で `terraform init -backend=false` → `terraform validate` | `Success! The configuration is valid.` |
| 読み取りコード | `examples/app-runtime` で `npm ci` → `npm run typecheck` → `npm test`（Node.js 26） | `fail 0` |
| Vercel 上の読み取り | Preview にデプロイし、`get` を呼ぶページか API を開く | エラーにならない。CloudTrail のイベント履歴に、ロール `<name_prefix>-vercel-preview` による `GetParametersByPath` が記録される |
| 環境の分離 | 下のコマンド（構築後の AWS アカウントで実行する） | 下の表 |

preview のロールで production のパスを読めないことを、IAM のシミュレーションで確かめます。

```sh
aws iam simulate-principal-policy \
  --policy-source-arn <preview のロールの ARN> \
  --action-names ssm:GetParameter \
  --resource-arns arn:aws:ssm:<region>:<account id>:parameter/<app_name>/preview/<KEY> arn:aws:ssm:<region>:<account id>:parameter/<app_name>/production/<KEY> \
  --query "EvaluationResults[].[EvalResourceName,EvalDecision]" --output text
```

| resource | 期待する `EvalDecision` |
| --- | --- |
| `.../preview/<KEY>` | `allowed` |
| `.../production/<KEY>` | `implicitDeny` |

読み取りは CloudTrail の `GetParametersByPath` に記録されます。

## 撤去

アプリが `AWS_ROLE_ARN` を使わない状態に戻してから、作成と逆の順に削除します。

1. Vercel の `AWS_ROLE_ARN`・`AWS_REGION`・`RUNTIME_ENV_PARAMETER_PATH` を削除する。
2. ルートの module を削除する。policy とロールが消え、parameter は残る。
3. 不要な parameter を `aws ssm delete-parameter --region <region> --name /<app_name>/<environment>/<KEY>` で削除する。
4. `modules/oidc-provider` は、同じ team を使うほかのアプリのロールがないことを確かめてから削除する。team の slug を手放す前に必ず削除する。

## Issue と PR

Issue と PR は受け付けますが、対応するかどうかと時期は約束しません。脆弱性は [SECURITY.md](SECURITY.md) の方法で報告してください。

## ライセンス

[Apache License 2.0](LICENSE)

## 参照

- [Vercel: Connect to Amazon Web Services (AWS)](https://vercel.com/docs/oidc/aws)
- [Vercel: OIDC Federation reference](https://vercel.com/docs/oidc/reference)
- [AWS Systems Manager Parameter Store](https://docs.aws.amazon.com/systems-manager/latest/userguide/systems-manager-parameter-store.html)
- [How AWS Systems Manager Parameter Store uses AWS KMS](https://docs.aws.amazon.com/kms/latest/developerguide/services-parameter-store.html)
- [IAM の OIDC ID プロバイダ](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_providers_create_oidc.html)
