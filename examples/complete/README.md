# examples/complete

OIDC provider と、アプリ 1 つ分の policy・role を作る例です。state はこのディレクトリのローカルに置きます（backend の設定はありません）。

| 手順 | 作業 |
| --- | --- |
| 1 | `terraform.tfvars.example` を `terraform.tfvars` にコピーし、下の表に従って値を書き換える |
| 2 | `terraform init` |
| 3 | `terraform plan` で作るものを確かめ、`terraform apply` |
| 4 | `terraform output` の `role_arns` と `parameter_path_prefixes` を Vercel に設定する（[ルートの README](../../README.md#3-vercel-の設定) の手順 3） |

| 変数 | 例 | 内容 |
| --- | --- | --- |
| `aws_region` | `ap-northeast-1` | parameter を置く region |
| `name_prefix` | `acme-shop` | IAM policy・role の名前の接頭辞 |
| `app_name` | `shop` | parameter のパス `/<app_name>/<environment>/<KEY>` の先頭 |
| `vercel_team_slug` | `your-vercel-team-slug` | Vercel team の slug |
| `vercel_project_name` | `your-vercel-project` | Vercel project の名前 |

同じ team の OIDC provider がアカウントにすでにある場合は、`main.tf` の `module "oidc_provider"` を消し、その ARN を `oidc_provider_arn` に直接渡します。
